<#
==========================================================================
  Steam Game Monitor
  Version : v4.0
  Author  : Claude
  What    : Mode 1: Find paid -> free (0) games
            Mode 2: Show all discounted games sorted by price low->high
==========================================================================
#>
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

# Find Google Chrome
$chromePath = $null
$paths = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
)
foreach ($p in $paths) { if (Test-Path $p) { $chromePath = $p; break } }

$version = "v4.0"
$cc = "cn"
$lang = "schinese"
$agent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36"

Write-Host "================================================" -ForegroundColor Cyan
Write-Host "   Steam Game Monitor $version" -ForegroundColor Green
Write-Host "   Region: $cc | Browser: $(if($chromePath){'Chrome'}else{'default'})" -ForegroundColor Gray
Write-Host "================================================" -ForegroundColor Cyan
Write-Host ""

# =============================================================
# Step 1: Get discounted games from Steam's specials API
# =============================================================
Write-Host "[1/3] Fetching discounted games from Steam API..." -ForegroundColor Yellow
$saleGames = @{}

try {
    $uri = "https://store.steampowered.com/api/featuredcategories?cc=$cc&l=$lang"
    $resp = Invoke-RestMethod -Uri $uri -UserAgent $agent -TimeoutSec 10

    # Check all categories for items with discounts
    $resp.PSObject.Properties | ForEach-Object {
        $cat = $_.Name
        $data = $_.Value
        if ($data.items) {
            foreach ($item in $data.items) {
                $orig = $item.original_price
                $final = $item.final_price
                $disc = $item.discount_percent
                if ($null -ne $orig -and $null -ne $final -and $orig -gt 0 -and $disc -gt 0) {
                    $aid = "$($item.id)"
                    if (-not $saleGames.ContainsKey($aid)) {
                        $saleGames[$aid] = [PSCustomObject]@{
                            AppId = $aid
                            Name  = $item.name
                            OriginalPrice = $orig / 100
                            FinalPrice = $final / 100
                            Discount = $disc
                            StoreUrl = "https://store.steampowered.com/app/$aid/"
                        }
                    }
                }
            }
        }
    }
    Write-Host "   Found $($saleGames.Count) discounted games from API" -ForegroundColor Gray
} catch {
    Write-Host "   API error: $($_.Exception.Message)" -ForegroundColor DarkRed
}

# =============================================================
# Step 2: Also search Steam for more discounted games
# =============================================================
Write-Host "[2/3] Searching Steam for more deals..." -ForegroundColor Yellow
try {
    $searchUrl = "https://store.steampowered.com/search/?specials=1&cc=$cc&l=$lang"
    $html = Invoke-WebRequest -Uri $searchUrl -UserAgent $agent -TimeoutSec 15 -UseBasicParsing

    $matches = [regex]::Matches($html.Content, 'href="https://store\.steampowered\.com/app/(\d+)/([^"]*)"')
    $count = 0
    foreach ($m in $matches) {
        $aid = $m.Groups[1].Value
        if (-not $saleGames.ContainsKey($aid) -and $count -lt 20) {
            # Add placeholder, we'll fill in details via API
            $saleGames[$aid] = $null
            $count++
        }
    }
    Write-Host "   Found $count more candidates from search" -ForegroundColor Gray
} catch {
    Write-Host "   Search page error: $($_.Exception.Message)" -ForegroundColor DarkRed
}

# =============================================================
# Step 3: Verify prices via API (fill in missing details)
# =============================================================
Write-Host "[3/3] Verifying prices via Steam API..." -ForegroundColor Yellow
$unchecked = @($saleGames.Keys | Where-Object { $null -eq $saleGames[$_] })
if ($unchecked.Count -gt 0) {
    $cid = 0
    foreach ($aid in $unchecked) {
        $cid++
        try {
            $apiUrl = "https://store.steampowered.com/api/appdetails?appids=$aid&cc=$cc&l=$lang"
            $resp = Invoke-RestMethod -Uri $apiUrl -UserAgent $agent -TimeoutSec 8
            if ($resp.$aid.success -and $resp.$aid.data.price_overview) {
                $po = $resp.$aid.data.price_overview
                $orig = $po.initial / 100
                $final = $po.final / 100
                $disc = $po.discount_percent
                if ($orig -gt 0 -and $disc -gt 0) {
                    $saleGames[$aid] = [PSCustomObject]@{
                        AppId = $aid
                        Name  = $resp.$aid.data.name
                        OriginalPrice = $orig
                        FinalPrice = $final
                        Discount = $disc
                        StoreUrl = "https://store.steampowered.com/app/$aid/"
                    }
                } else {
                    $saleGames.Remove($aid)
                }
            } else {
                $saleGames.Remove($aid)
            }
        } catch {
            $saleGames.Remove($aid)
        }
        if ($cid % 10 -eq 0) { Write-Host "   Checked $cid/$($unchecked.Count)..." -ForegroundColor Gray }
        Start-Sleep -Milliseconds 150
    }
}
Write-Host "   Total valid discounted games: $($saleGames.Count)" -ForegroundColor Green

# =============================================================
# Process & Display Results
# =============================================================
Write-Host ""
Write-Host "================================================" -ForegroundColor Cyan

$validGames = @($saleGames.Values | Where-Object { $_ -ne $null })
$freeGames = @($validGames | Where-Object { $_.FinalPrice -eq 0 })
$paidGames = @($validGames | Where-Object { $_.FinalPrice -gt 0 })

# -------------------------------------------------------------------
# Mode 1: Free games
# -------------------------------------------------------------------
if ($freeGames.Count -gt 0) {
    Write-Host "   FREE-TO-KEEP GAMES FOUND!" -ForegroundColor Green
    Write-Host "================================================" -ForegroundColor Green
    Write-Host ""

    $sortedFree = $freeGames | Sort-Object Name
    for ($i = 0; $i -lt $sortedFree.Count; $i++) {
        $g = $sortedFree[$i]
        Write-Host "   [$($i+1)] $($g.Name)" -ForegroundColor White
        Write-Host "       Was: ￥$($g.OriginalPrice) -> NOW: FREE!" -ForegroundColor Green
        Write-Host "       $($g.StoreUrl)" -ForegroundColor Cyan
        Write-Host ""
    }

    $claim = Read-Host "Open store pages to claim? (Y/N, default=Y)"
    if ($claim -eq "" -or $claim -eq "Y" -or $claim -eq "y") {
        foreach ($g in $sortedFree) {
            Write-Host "   Opening: $($g.Name)..." -ForegroundColor Yellow
            if ($chromePath) { Start-Process $chromePath -ArgumentList $g.StoreUrl }
            else { Start-Process $g.StoreUrl }
            Start-Sleep -Milliseconds 500
        }
    }

    # HTML report
    GenHtmlReport $sortedFree "steam-free-games.html" "FREE-TO-KEEP GAMES"
}
# -------------------------------------------------------------------
# Mode 2: Discounted games sorted by price low -> high
# -------------------------------------------------------------------
else {
    Write-Host "   No free games right now." -ForegroundColor Yellow
    Write-Host "   Showing discounted games sorted by price low->high:" -ForegroundColor Cyan
    Write-Host "================================================" -ForegroundColor Cyan
    Write-Host ""

    $sortedPaid = $paidGames | Sort-Object FinalPrice
    $maxShow = 40
    if ($sortedPaid.Count -gt $maxShow) { $sortedPaid = $sortedPaid[0..($maxShow-1)] }

    $total = $sortedPaid.Count
    for ($i = 0; $i -lt $total; $i++) {
        $g = $sortedPaid[$i]
        $bar = "#" * [Math]::Min([Math]::Max(1, [int]($g.Discount / 5)), 20)
        Write-Host "   [$($i+1)] $($g.Name)" -ForegroundColor White
        Write-Host "       ￥$($g.OriginalPrice) -> ￥$($g.FinalPrice)  (-$($g.Discount)%) $bar" -ForegroundColor Green
        Write-Host "       $($g.StoreUrl)" -ForegroundColor Cyan
        Write-Host ""
    }

    Write-Host "   Showing $total games with highest discounts" -ForegroundColor Gray
    Write-Host ""

    $open = Read-Host "Open store pages in browser? (Y/N, default=N)"
    if ($open -eq "Y" -or $open -eq "y") {
        $range = Read-Host "Enter range (e.g. 1-5, or 'all', default=1-5)"
        if ($range -eq "" -or $range -eq "all") { $range = "1-$total" }

        if ($range -match '^(\d+)-(\d+)$') {
            $startNum = [Math]::Max(1, [int]$Matches[1])
            $endNum = [Math]::Min($total, [int]$Matches[2])
            for ($j = $startNum - 1; $j -lt $endNum; $j++) {
                $g = $sortedPaid[$j]
                Write-Host "   Opening: $($g.Name) (￥$($g.FinalPrice))..." -ForegroundColor Yellow
                if ($chromePath) { Start-Process $chromePath -ArgumentList $g.StoreUrl }
                else { Start-Process $g.StoreUrl }
                Start-Sleep -Milliseconds 600
            }
            Write-Host "   Done!" -ForegroundColor Green
        } else {
            Write-Host "   Invalid range" -ForegroundColor Red
        }
    }

    # HTML report
    GenHtmlReport $sortedPaid "steam-deals.html" "Steam Deals (by price)"
}

Write-Host ""
Read-Host "Press Enter to exit"

# =============================================================
# Helper: Generate HTML report
# =============================================================
function GenHtmlReport($games, $filename, $title) {
    $path = Join-Path $PSScriptRoot $filename
    try {
        $items = ""
        for ($i = 0; $i -lt $games.Count; $i++) {
            $g = $games[$i]
            $num = $i + 1
            $isFree = $g.FinalPrice -eq 0
            $priceStr = if ($isFree) { "<span class='free'>FREE</span>" } else { " ￥$($g.FinalPrice)" }
            $oriStr = if ($isFree) { "Was: ￥$($g.OriginalPrice)" } else { "Was: ￥$($g.OriginalPrice) | -$($g.Discount)%" }
            $items += "<div class='card'><div class='n'>$num</div><div class='i'><b>$($g.Name)</b><div class='p'>$oriStr $priceStr</div></div><a class='btn' href='$($g.StoreUrl)'>Open</a></div>"
        }
        $html = "<!DOCTYPE html><html><head><meta charset=UTF-8><title>Steam $title</title><style>*{margin:0;padding:0;box-sizing:border-box}body{background:linear-gradient(135deg,#0b0b2b,#1a1a4e);min-height:100vh;font-family:sans-serif;padding:40px 20px;color:#fff}h1{text-align:center;font-weight:300;letter-spacing:4px;margin-bottom:8px}.sub{text-align:center;color:#666;font-size:13px;margin-bottom:32px}.list{max-width:640px;margin:0 auto}.card{display:flex;align-items:center;gap:14px;background:rgba(255,255,255,0.04);border:1px solid rgba(255,255,255,0.06);border-radius:14px;padding:16px 20px;margin-bottom:10px;transition:all 0.15s}.card:hover{background:rgba(255,255,255,0.07)}.n{width:26px;height:26px;border-radius:50%;background:#5c4cff;display:flex;align-items:center;justify-content:center;font-size:12px;font-weight:700;flex-shrink:0}.i{flex:1;min-width:0}.i b{font-size:15px;display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}.p{color:#aaa;font-size:13px;margin-top:3px}.free{background:#4caf50;color:#fff;font-size:10px;font-weight:700;padding:2px 8px;border-radius:20px;display:inline-block;vertical-align:middle}.btn{background:linear-gradient(135deg,#5c4cff,#7c4cff);color:#fff;text-decoration:none;padding:9px 16px;border-radius:50px;font-size:12px;font-weight:600;white-space:nowrap;flex-shrink:0}</style></head><body><h1>$title</h1><div class=sub>$($games.Count) games</div><div class=list>$items</div></body></html>"
        [System.IO.File]::WriteAllText($path, $html, [System.Text.Encoding]::UTF8)
        Write-Host "HTML report: $path" -ForegroundColor Gray
        if ($chromePath) {
            Start-Process $chromePath -ArgumentList "`"$path`""
        } else {
            Start-Process $path
        }
    } catch {
        Write-Host "HTML report error: $($_.Exception.Message)" -ForegroundColor DarkRed
    }
}
