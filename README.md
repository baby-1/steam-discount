# Steam 折扣抓取工具

## 功能

1. 拉取 Steam 正在打折游戏，计算原价/现价/折扣
2. 本地缓存游戏封面，下载失败自动重试 + 标记跳过
3. HTML 页面展示，图片失效自动加载 default.jpg 占位图
4. 配套 ACEMonitor.ps1：限制腾讯 ACE 反作弊进程占用，提升游戏性能

## 运行要求

1. Windows PowerShell 5.1 / PowerShell 7
2. 网络可访问 Steam CDN
3. 运行脚本需要普通权限；ACE 监控脚本建议管理员运行

## 使用步骤

1. 克隆/下载项目到本地
2. 保证目录内存在 default.jpg 兜底图
3. 右键 PowerShell 运行 main.ps1
4. 游戏时管理员启动 ACEMonitor.ps1 降低 ACE 磁盘/CPU 占用

## 目录说明

- `SteamPic/`：自动缓存游戏封面，不会上传至仓库
- `download_error_log.txt`：记录下载失败的游戏 ID，方便排查
