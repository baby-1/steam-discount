<#
==========================================================================
  Steam Deals HTML v8.1
  Fetches ALL discounted games -> generates interactive HTML
  NOTE: Make sure Steam store is accessible before running!
==========================================================================
#>
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 }
catch { [Net.ServicePointManager]::SecurityProtocol = 3072 }

Write-Host ""
Write-Host "   Steam Deals HTML v8.1" -ForegroundColor Cyan
Write-Host "   Loading all discounted games from Steam..." -ForegroundColor Gray
Write-Host ""

# ---- Connectivity check (non-blocking) ----
Write-Host "[Check] Testing Steam API..." -ForegroundColor Yellow
$apiReachable = $false
try {
    $test = Invoke-WebRequest -Uri "https://store.steampowered.com/api/featuredcategories?cc=cn&l=schinese" -UserAgent "Mozilla/5.0" -TimeoutSec 10 -UseBasicParsing
    if ($test.StatusCode -eq 200) { $apiReachable = $true; Write-Host "  [OK] Steam API accessible!" -ForegroundColor Green }
} catch { Write-Host "  [WARN] Steam API timeout, will retry..." -ForegroundColor Yellow }

# Retry helper
function Invoke-WithRetry {
    param($Uri, $TimeoutSec=30, $MaxRetries=3)
    for ($r=0; $r -lt $MaxRetries; $r++) {
        try { return Invoke-RestMethod -Uri $Uri -UserAgent "Mozilla/5.0" -TimeoutSec $TimeoutSec }
        catch {
            if ($r -lt $MaxRetries-1) {
                Write-Host "    Retry $($r+1)/$MaxRetries..." -ForegroundColor Yellow
                Start-Sleep -Seconds 2
            } else { throw }
        }
    }
}

$gameData = @{}

# ---- Phase 1: Featured categories (fast batch) ----
Write-Host "[1/5] Fetching featured deals..." -ForegroundColor Yellow
try {
    $resp = Invoke-WithRetry -Uri "https://store.steampowered.com/api/featuredcategories?cc=cn&l=schinese" -TimeoutSec 30
    $resp.PSObject.Properties | ForEach-Object { $d = $_.Value
        if ($d.items) { foreach ($item in $d.items) {
            if ($item.original_price -gt 0 -and $item.discount_percent -gt 0) {
                $aid="$($item.id)"; if (-not $gameData.ContainsKey($aid)) {
                    $gameData[$aid] = @{id=$aid; n=$item.name; o=[int]$item.original_price/100; f=[int]$item.final_price/100; d=[int]$item.discount_percent}
                }
            }
        }}
    }
    Write-Host "  Found $($gameData.Count) games" -ForegroundColor Green
} catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }

# ---- Phase 2: Search page pagination (get ALL specials) ----
Write-Host "[2/5] Searching all discounted games..." -ForegroundColor Yellow

# Multiple sort strategies to capture maximum games
$sortPasses = @(
    @{label="Default"}
    @{label="Low Price";   s="Price_ASC"}
    @{label="Big Discount"; s="Discount_DESC"}
    @{label="Name Z-A";    s="Name_DESC"}
    @{label="Newest";      s="Released_DESC"}
)

$totalSearched = 0
$beforePass = 0

foreach ($pass in $sortPasses) {
    $searchPage = 1
    $passAdded = 0
    $beforePass = $gameData.Count

    while ($true) {
        try {
            if ($pass.s) { $url = "https://store.steampowered.com/search/results/?query&specials=1&cc=cn&l=schinese&sort=$($pass.s)&page=$searchPage" }
            else { $url = "https://store.steampowered.com/search/results/?query&specials=1&cc=cn&l=schinese&page=$searchPage" }
            $resp = Invoke-WebRequest -Uri $url -UserAgent "Mozilla/5.0" -TimeoutSec 30 -UseBasicParsing
            $m = [regex]::Matches($resp.Content, 'href="https://store\.steampowered\.com/app/(\d+)/[^"]*"')

            if ($m.Count -eq 0) { break }  # No more results

            $added = 0
            foreach ($x in $m) { $aid = $x.Groups[1].Value
                if (-not $gameData.ContainsKey($aid)) {
                    $gameData[$aid] = $null
                    $added++
                }
            }
            $totalSearched += $m.Count
            $passAdded += $added
            Write-Host "  [$($pass.label)] Page $searchPage : +$added new ($($gameData.Count) total unique)" -ForegroundColor Gray

            # Less than a full page (25) = last page
            if ($m.Count -lt 25) { break }

            $searchPage++
            Start-Sleep -Milliseconds 300
        } catch {
            Write-Host "  [$($pass.label)] Page $searchPage error: $($_.Exception.Message)" -ForegroundColor DarkRed
            break
        }
    }

    if ($passAdded -eq 0) {
        Write-Host "  [$($pass.label)] No new games found, skipping remaining passes" -ForegroundColor Green
        break
    }
}

Write-Host "  Total unique games found: $($gameData.Count)" -ForegroundColor Green

# ---- Phase 3: Verify unknown games ----
$unchecked = @($gameData.Keys | Where-Object { $null -eq $gameData[$_] })
if ($unchecked.Count -gt 0) {
    Write-Host "[3/5] Verifying $($unchecked.Count) games via API..." -ForegroundColor Yellow
    $ci = 0; $ok = 0; $fail = 0
    foreach ($aid in $unchecked) {
        $ci++
        try {
            $r = Invoke-WithRetry -Uri "https://store.steampowered.com/api/appdetails?appids=$aid&cc=cn&l=schinese" -TimeoutSec 20 -MaxRetries 2
            if ($r.$aid.success -and $r.$aid.data.price_overview) {
                $po = $r.$aid.data.price_overview
                if ($po.initial -gt 0 -and $po.discount_percent -gt 0) {
                    $gameData[$aid] = @{id=$aid; n=$r.$aid.data.name; o=[int]$po.initial/100; f=[int]$po.final/100; d=[int]$po.discount_percent}
                    $ok++
                } else { $gameData.Remove($aid); $fail++ }
            } else { $gameData.Remove($aid); $fail++ }
        } catch { $gameData.Remove($aid); $fail++ }
        if ($ci % 10 -eq 0) { Write-Host "    $ci/$($unchecked.Count) | OK:$ok Fail:$fail" -ForegroundColor Gray }
        Start-Sleep -Milliseconds 200
    }
    Write-Host "  Verified: $ok OK, $fail removed" -ForegroundColor Green
}

$games = @($gameData.Values | Where-Object { $_ -ne $null } | Sort-Object f)
Write-Host ""
Write-Host "  Total: $($games.Count) discounted games" -ForegroundColor Green
if ($games.Count -eq 0) { Write-Host "No games found."; Read-Host; exit }

# ---- Phase 4: Cache game logos locally ----
Write-Host "[4/5] Caching game logos locally..." -ForegroundColor Yellow
$picDir = Join-Path (Join-Path $PSScriptRoot "picture") "Steam picture"
if (-not (Test-Path $picDir)) { New-Item -ItemType Directory -Path $picDir -Force | Out-Null; Write-Host "  Created: $picDir" -ForegroundColor Gray }

# Generate default.jpg placeholder if not exists
$defaultJpg = Join-Path $PSScriptRoot "default.jpg"
if (-not (Test-Path $defaultJpg)) {
    try {
        Add-Type -AssemblyName System.Drawing
        $bmp = New-Object System.Drawing.Bitmap 460, 215
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.Clear([System.Drawing.Color]::FromArgb(26, 26, 46))
        $brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(79, 70, 229))
        $font = New-Object System.Drawing.Font("Segoe UI", 20, [System.Drawing.FontStyle]::Bold)
        $fmt = New-Object System.Drawing.StringFormat
        $fmt.Alignment = [System.Drawing.StringAlignment]::Center
        $fmt.LineAlignment = [System.Drawing.StringAlignment]::Center
        $g.DrawString("No Image", $font, $brush, [System.Drawing.RectangleF]::new(0, 0, 460, 215), $fmt)
        $bmp.Save($defaultJpg, [System.Drawing.Imaging.ImageFormat]::Jpeg)
        $g.Dispose(); $bmp.Dispose()
        Write-Host "  Created default.jpg placeholder" -ForegroundColor Gray
    } catch {
        Write-Host "  [WARN] System.Drawing not available, creating minimal placeholder..." -ForegroundColor Yellow
        # Fallback: create a minimal valid JPEG from raw bytes (dark 1x1 pixel, browsers will scale it)
        try {
            $jpgBytes = [System.Convert]::FromBase64String("/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAEAAQADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYI4Q/SFhSRFJiMkVic4EzQjR0RSlFNkVUcCZS/9oADAMBAAIRAxEAPwD6pooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiigAooooAKKKKACiiogAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAP/2Q==")
            [System.IO.File]::WriteAllBytes($defaultJpg, $jpgBytes)
            Write-Host "  Created default.jpg placeholder (minimal)" -ForegroundColor Gray
        } catch { Write-Host "  [WARN] Could not create default.jpg: $_" -ForegroundColor DarkRed }
    }
}

# Error log path
$errorLog = Join-Path $PSScriptRoot "download_error_log.txt"

$logosOk = 0; $logosSkip = 0; $logosFail = 0; $li = 0
$cdnSources = @(
    "https://shared.steamstatic.com/store_item_assets/steam/apps/",
    "https://steamcdn-a.akamaihd.net/steam/apps/",
    "https://cdn.cloudflare.steamstatic.com/steam/apps/"
)
$totalGames = $games.Count
foreach ($g in $games) {
    $li++
    $logoPath = Join-Path $picDir "$($g.id).jpg"
    $failMarker = Join-Path $picDir "fail_$($g.id).txt"

    # Skip if permanent fail marker exists
    if (Test-Path $failMarker) { $logosSkip++; continue }
    # Skip if already cached
    if (Test-Path $logoPath) { $logosSkip++; continue }

    # Download with retry (3 attempts total)
    $ok = $false
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        foreach ($cdn in $cdnSources) {
            try {
                $url = "$cdn$($g.id)/header.jpg"
                Invoke-WebRequest -Uri $url -UserAgent "Mozilla/5.0" -TimeoutSec 15 -OutFile $logoPath -UseBasicParsing
                # Validate file is not empty/corrupt
                if ((Get-Item $logoPath -ErrorAction SilentlyContinue).Length -gt 1000) { $ok = $true; break }
                else { Remove-Item $logoPath -Force -ErrorAction SilentlyContinue }
            } catch { Start-Sleep -Milliseconds 50 }
        }
        if ($ok) { break }
        if ($attempt -lt 3) { Start-Sleep -Seconds 1 }
    }

    if ($ok) { $logosOk++ }
    else {
        $logosFail++
        # Create permanent fail marker to avoid re-requesting next time
        try { [System.IO.File]::WriteAllText($failMarker, "Failed after 3 attempts on $((Get-Date -Format 'yyyy-MM-dd HH:mm'))") } catch {}
        # Append to error log
        try { [System.IO.File]::AppendAllText($errorLog, "$($g.id)|$($g.n)|FAILED|$((Get-Date -Format 'yyyy-MM-dd HH:mm'))`r`n") } catch {}
    }

    if ($li % 10 -eq 0 -or $li -eq $totalGames) {
        Write-Host "    $li/$totalGames | Downloaded:$logosOk Cached:$logosSkip Failed:$logosFail" -ForegroundColor Gray
    }
}
Write-Host "  Logos: $logosOk new, $logosSkip cached, $logosFail failed" -ForegroundColor Green
if ($logosFail -gt 0) { Write-Host "  [WARN] $logosFail failed - check download_error_log.txt" -ForegroundColor DarkRed }

# ---- Phase 5: Build HTML ----
Write-Host "[5/5] Generating HTML..." -ForegroundColor Yellow

$jsonArray = @()
foreach ($g in $games) {
    $jsonArray += [PSCustomObject]@{i=[int]$g.id; n=$g.n; o=[int]$g.o; f=[int]$g.f; d=[int]$g.d}
}
$jsonStr = $jsonArray | ConvertTo-Json -Compress
$freeCount = @($games | Where-Object { $_.f -eq 0 }).Count
$dateStr = Get-Date -Format "yyyy-MM-dd HH:mm"

$html = @"
<!DOCTYPE html>
<html lang=zh-CN>
<head>
<meta charset=UTF-8>
<meta name=viewport content="width=device-width,initial-scale=1.0">
<title>Steam Discount Central</title>
<style>
*{margin:0;padding:0;box-sizing:border-box}
@import url('https://fonts.googleapis.com/css2?family=Orbitron:wght@400;700;900&display=swap');
body{background:#0a0a1a;font-family:'Segoe UI','PingFang SC',system-ui,sans-serif;padding:20px;color:#e0e0f0;min-height:100vh;overflow-x:hidden}

/* === Liquid BG === */
.lq{position:fixed;top:0;left:0;width:100%;height:100%;z-index:-1;overflow:hidden;background:#0a0a1a}
.lq .b{position:absolute;border-radius:50%;filter:blur(100px);opacity:0.10;animation:bm 25s ease-in-out infinite alternate}
.lq .b:nth-child(1){width:600px;height:600px;background:#4f46e5;top:-200px;left:-200px;animation-duration:20s}
.lq .b:nth-child(2){width:500px;height:500px;background:#06b6d4;top:60%;left:70%;animation-duration:25s;animation-delay:-5s}
.lq .b:nth-child(3){width:400px;height:400px;background:#8b5cf6;top:20%;left:50%;animation-duration:30s;animation-delay:-10s}
.lq .b:nth-child(4){width:350px;height:350px;background:#f59e0b;top:80%;left:10%;animation-duration:22s;animation-delay:-15s}
.lq .b:nth-child(5){width:300px;height:300px;background:#ec4899;top:40%;left:80%;animation-duration:28s;animation-delay:-8s}
@keyframes bm{0%{transform:translate(0,0) scale(1)}25%{transform:translate(40px,-50px) scale(1.1)}50%{transform:translate(-50px,30px) scale(0.9)}75%{transform:translate(30px,40px) scale(1.05)}100%{transform:translate(-30px,-20px) scale(0.95)}}
.lq::after{content:'';position:absolute;inset:0;background-image:linear-gradient(rgba(79,70,229,0.05) 1px,transparent 1px),linear-gradient(90deg,rgba(79,70,229,0.05) 1px,transparent 1px);background-size:50px 50px}
.sc{position:fixed;top:0;left:0;width:100%;height:100%;z-index:-1;pointer-events:none;background:repeating-linear-gradient(0deg,transparent,transparent 2px,rgba(0,0,0,0.04) 2px,rgba(0,0,0,0.04) 4px)}

/* === Header === */
.hd{text-align:center;padding:20px 0 10px;position:relative}
.hd h1{font-family:'Orbitron','Segoe UI',sans-serif;font-weight:900;font-size:28px;letter-spacing:6px;background:linear-gradient(135deg,#4f46e5,#06b6d4,#8b5cf6);-webkit-background-clip:text;-webkit-text-fill-color:transparent;text-shadow:none;display:inline-block}
.hd .sub{color:#6666aa;font-size:12px;letter-spacing:2px;margin-top:6px;text-transform:uppercase}
.hd .ts{color:#444477;font-size:11px;margin-top:3px}
.hd .badge{display:inline-block;background:rgba(79,70,229,0.2);border:1px solid rgba(79,70,229,0.3);border-radius:20px;padding:2px 12px;font-size:10px;color:#8888dd;margin-top:6px;letter-spacing:1px}

/* === Toolbar === */
.tb{display:flex;gap:8px;max-width:900px;margin:16px auto;flex-wrap:wrap;align-items:center}
.tb .tab{padding:7px 18px;border-radius:8px;font-size:12px;font-weight:600;cursor:pointer;background:rgba(255,255,255,0.03);border:1px solid rgba(255,255,255,0.06);color:#6666aa;transition:all 0.2s}
.tb .tab:hover{background:rgba(79,70,229,0.1);border-color:rgba(79,70,229,0.3);color:#aaaaff}
.tb .tab.on{background:rgba(79,70,229,0.2);border-color:#4f46e5;color:#c8c8ff;box-shadow:0 0 20px rgba(79,70,229,0.1)}
.tb .tab .bc{background:rgba(255,255,255,0.1);border-radius:20px;padding:0 7px;font-size:10px;margin-left:4px}
.tb .tab.on .bc{background:rgba(79,70,229,0.3)}
.sbox{flex:1;min-width:140px}
.sbox input{width:100%;background:rgba(255,255,255,0.04);border:1px solid rgba(255,255,255,0.08);color:#e0e0f0;padding:8px 14px;border-radius:8px;font-size:12px;outline:none;transition:border 0.2s}
.sbox input:focus{border-color:#4f46e5;box-shadow:0 0 15px rgba(79,70,229,0.1)}
.sbox input::placeholder{color:#444477}
.st{display:flex;gap:4px}
.st button{padding:7px 12px;border-radius:6px;border:1px solid rgba(255,255,255,0.06);background:rgba(255,255,255,0.03);color:#6666aa;font-size:11px;cursor:pointer;font-weight:600;transition:all 0.15s}
.st button:hover{background:rgba(255,255,255,0.06)}
.st button.on{background:#1a1a3e;border-color:#4f46e5;color:#aaaaff}

/* === Game List === */
.l{max-width:900px;margin:0 auto}
.c{display:flex;align-items:center;gap:14px;background:rgba(255,255,255,0.02);border:1px solid rgba(255,255,255,0.04);border-radius:12px;padding:12px 16px;margin-bottom:8px;transition:all 0.2s;cursor:pointer;position:relative}
.c:hover{background:rgba(79,70,229,0.06);border-color:rgba(79,70,229,0.2);transform:translateY(-1px);box-shadow:0 4px 20px rgba(79,70,229,0.08)}
.c:active{transform:scale(0.995)}
.c.free{background:rgba(16,185,129,0.04);border-color:rgba(16,185,129,0.1)}
.c.free:hover{background:rgba(16,185,129,0.08);border-color:rgba(16,185,129,0.2)}

/* === Rank badge === */
.r{width:24px;height:24px;border-radius:6px;background:#1a1a3e;display:flex;align-items:center;justify-content:center;font-size:10px;font-weight:700;color:#4f46e5;flex-shrink:0;font-family:'Orbitron',sans-serif;border:1px solid rgba(79,70,229,0.15)}
.r.t1{background:#4f46e5;color:#fff;border-color:#4f46e5}
.r.t2{color:#06b6d4;border-color:rgba(6,182,212,0.2)}
.r.t3{color:#8b5cf6;border-color:rgba(139,92,246,0.2)}

/* === Thumbnail === */
.th{width:52px;height:52px;border-radius:8px;flex-shrink:0;object-fit:cover;background:#1a1a2e;display:block;border:1px solid rgba(255,255,255,0.04)}

/* === Info === */
.i{flex:1;min-width:0}
.i .nm{font-size:14px;font-weight:600;display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;color:#c8c8f0}
.i .pr{font-size:11px;margin-top:3px;display:flex;align-items:center;gap:6px;flex-wrap:wrap}
.i .pr .wo{color:#ff6b6b;text-decoration:line-through;font-size:10px}
.i .pr .nw{color:#7cfc00;font-weight:700;font-size:13px}
.i .pr .dc{background:rgba(255,170,0,0.15);color:#ffaa00;font-size:10px;font-weight:700;padding:1px 8px;border-radius:20px;border:1px solid rgba(255,170,0,0.2)}
.i .pr .fg{background:rgba(16,185,129,0.15);color:#10b981;font-size:9px;font-weight:700;padding:2px 10px;border-radius:20px;border:1px solid rgba(16,185,129,0.2);letter-spacing:0.5px}
.dbar{width:50px;flex-shrink:0}
.dbb{height:5px;border-radius:3px;overflow:hidden;background:rgba(255,255,255,0.05)}
.dbf{height:100%;border-radius:3px;background:linear-gradient(90deg,#4f46e5,#06b6d4);transition:width 0.3s}
.dbf.h{background:linear-gradient(90deg,#ff6b6b,#ff4444)}
.dbf.m{background:linear-gradient(90deg,#f59e0b,#ffcc00)}

/* === Open button === */
.ob{padding:8px 16px;border-radius:8px;font-size:11px;font-weight:600;white-space:nowrap;flex-shrink:0;border:none;cursor:pointer;background:linear-gradient(135deg,rgba(79,70,229,0.2),rgba(6,182,212,0.2));color:#aaaaff;transition:all 0.2s;text-decoration:none;border:1px solid rgba(79,70,229,0.15)}
.ob:hover{background:linear-gradient(135deg,rgba(79,70,229,0.4),rgba(6,182,212,0.3));color:#fff;box-shadow:0 0 20px rgba(79,70,229,0.15);transform:scale(1.02)}

/* === Footer === */
.ft{text-align:center;color:#333366;font-size:11px;margin-top:24px;padding:10px;border-top:1px solid rgba(255,255,255,0.03)}

/* === Responsive === */
@media(max-width:640px){
  body{padding:10px}
  .hd h1{font-size:20px;letter-spacing:3px}
  .tb{gap:6px}
  .tb .tab{padding:5px 10px;font-size:10px}
  .c{padding:10px 12px;gap:10px}
  .th{width:42px;height:42px}
  .i .nm{font-size:13px}
  .dbar{width:30px}
  .ob{padding:6px 12px;font-size:10px}
  .r{width:20px;height:20px;font-size:9px}
}
</style>
</head>
<body>

<div class=lq><div class=b></div><div class=b></div><div class=b></div><div class=b></div><div class=b></div></div>
<div class=sc></div>

<div class=hd>
  <h1>STEAM DISCOUNT CENTRAL</h1>
  <div class=sub>All Discounted Games &bull; Sorted by Price</div>
  <div class=ts id=updateInfo>Updated: $dateStr | $($games.Count) games loaded</div>
  <div class=badge id=badgeInfo>$($games.Count) GAMES ON SALE</div>
</div>

<div class=tb>
  <div class="tab on" data-t=a onclick=sw('a')>All <span class=bc id=bcAll>$($games.Count)</span></div>
  <div class=tab data-t=f onclick=sw('f')>Free <span class=bc id=bcFree>$freeCount</span></div>
  <div class=tab data-t=p onclick=sw('p')>Sale <span class=bc id=bcSale>$($games.Count-$freeCount)</span></div>
  <div class=sbox><input id=s placeholder="Search games..." oninput=r()></div>
  <div class=st>
    <button class=on data-s=p onclick=ss('p')>Price</button>
    <button data-s=d onclick=ss('d')>-%</button>
    <button data-s=n onclick=ss('n')>A-Z</button>
  </div>
</div>

<div class=l id=ll></div>
<div class=ft id=ff></div>

<script>
function _li(img,id){var _u=['picture/Steam%20picture/'+id+'.jpg','https://shared.steamstatic.com/store_item_assets/steam/apps/'+id+'/header.jpg','https://steamcdn-a.akamaihd.net/steam/apps/'+id+'/header.jpg','https://cdn.cloudflare.steamstatic.com/steam/apps/'+id+'/header.jpg','default.jpg'],_c=0;function _n(){if(_c>=_u.length){img.style.display='none';return}img.src=_u[_c++];img.onerror=_n}_n()}
var D = $jsonStr;
var T = 'a', ST = 'p', Q = '';

function F() {
  var g = T==='f'?D.filter(function(x){return x.f===0}):T==='p'?D.filter(function(x){return x.f>0}):D;
  if (Q) { var lq=Q.toLowerCase(); g=g.filter(function(x){return x.n.toLowerCase().indexOf(lq)!==-1}) }
  if (ST==='p') g.sort(function(a,b){return a.f-b.f});
  else if (ST==='d') g.sort(function(a,b){return b.d-a.d});
  else g.sort(function(a,b){return a.n.localeCompare(b.n)});
  return g;
}

function rc(n) {
  if (n<4) return 't'+n;
  return '';
}

function R() {
  var g=F(), h='';
  for (var i=0;i<g.length;i++) {
    var x=g[i], fr=x.f===0;
    var dc=fr?'<span class=wo>Was: &yen;'+x.o+'</span><span class=nw>FREE</span><span class=fg>FREE</span>':'<span class=wo>&yen;'+x.o+'</span><span class=nw>&yen;'+x.f+'</span><span class=dc> -'+x.d+'%</span>';
    var u='steam://store/'+x.i+'/';
    var bc=x.d>=80?'h':x.d>=50?'m':'';
    var bw=Math.min(100,x.d);
    var rk=(i<3)?'r t'+(i+1):'r';
    h += '<div class="c'+(fr?' free':'')+'" onclick="window.location.href=\''+u+'\'"><div class="'+rk+'">'+(i+1)+'</div><img class="th" id="gi'+x.i+'" loading="lazy"><div class=i><span class=nm>'+x.n+'</span><div class=pr>'+dc+'</div></div>'+(fr?'':'<div class=dbar><div class=dbb><div class="dbf '+bc+'" style=width:'+bw+'%></div></div></div>')+'<button class=ob onclick="event.stopPropagation();window.location.href=\''+u+'\'">Open</button></div>';
  }
  if (!g.length) h='<div style="text-align:center;color:#444477;margin-top:80px;font-size:14px;padding:40px"><div style="font-size:40px;margin-bottom:16px;opacity:0.3">&#x1F50D;</div>No games match your search</div>';
  document.getElementById('ll').innerHTML=h;
  document.getElementById('ff').innerHTML='Showing <b>'+g.length+'</b> of <b>'+D.length+'</b> games &bull; Click any card to open in Steam';
  for (var i=0;i<g.length;i++){var e=document.getElementById('gi'+g[i].i);if(e)_li(e,g[i].i);}
}

function r(){Q=document.getElementById('s').value.trim();R()}
function sw(t){T=t;document.querySelectorAll('.tab').forEach(function(e){e.classList.remove('on')});document.querySelector('.tab[data-t="'+t+'"]').classList.add('on');R()}
function ss(s){ST=s;document.querySelectorAll('.st button').forEach(function(e){e.classList.remove('on')});document.querySelector('.st button[data-s="'+s+'"]').classList.add('on');R()}
R();
</script>
</body>
</html>
"@

# Save HTML
$htmlPath = Join-Path $PSScriptRoot "Steam-Deals.html"
[System.IO.File]::WriteAllText($htmlPath, $html)
Write-Host "  HTML saved: $htmlPath" -ForegroundColor Green

# Desktop shortcut
$desktop = [Environment]::GetFolderPath("Desktop")
$s = Join-Path $desktop "Steam Deals.url"
[System.IO.File]::WriteAllText($s, "[InternetShortcut]`r`nURL=file:///$($htmlPath.Replace('\','/'))`r`nIconIndex=279`r`nIconFile=$env:SystemRoot\System32\imageres.dll`r`n")

Write-Host ""
Write-Host "  Done! $($games.Count) games saved." -ForegroundColor Green

# Open Chrome
$cp = $null; foreach ($p in @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe","${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe","$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")){if(Test-Path $p){$cp=$p;break}}
$ans = Read-Host "Open in browser? (Y/N, default=Y)"
if ($ans -eq "" -or $ans -eq "Y" -or $ans -eq "y") { if ($cp) { Start-Process $cp -ArgumentList "`"$htmlPath`"" } else { Start-Process $htmlPath } }
Read-Host "Done! Press Enter"
