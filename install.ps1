<#
.SYNOPSIS
    Win11 托盘图标自动显示工具 - 一键安装 / 卸载。

.DESCRIPTION
    解决 Win11 每次装新软件都要手动去「其他系统托盘图标」开启的麻烦。
    安装后由计划任务每分钟用 pythonw.exe 静默调用 tray_autoshow.py：
    只对首次出现的托盘图标自动开启，已登记的图标（含你主动关掉的）一律不碰。
    用 pythonw 而非 powershell，从根本上避免每分钟弹黑色控制台窗口。

.PARAMETER Uninstall
    卸载：删除计划任务（脚本与状态文件保留）。

.PARAMETER IntervalMinutes
    检测间隔分钟数，默认 1。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\install.ps1 -Uninstall

.NOTES
    需要 Python 3（用 pythonw.exe）。只影响当前用户，不需要管理员权限。
#>
param(
    [switch]$Uninstall,
    [ValidateRange(1, 60)][int]$IntervalMinutes = 1
)

$ErrorActionPreference = 'Stop'

$TaskName = 'TrayIcons-AutoPromote'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$CoreScript = Join-Path $ScriptDir 'tray_autoshow.py'
$StateDir = Join-Path $env:LOCALAPPDATA 'TrayIconAutoShow'
$KnownFile = Join-Path $StateDir 'known.txt'

function Find-Pythonw {
    $cmd = Get-Command pythonw.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($candidate in @(
        'D:\Program Files\Python312\pythonw.exe',
        "$env:LOCALAPPDATA\Programs\Python\Python312\pythonw.exe",
        'C:\Program Files\Python312\pythonw.exe'
    )) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

if ($Uninstall) {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Host "已删除计划任务 $TaskName。"
    } else {
        Write-Host "计划任务 $TaskName 不存在。"
    }
    Write-Host "状态与日志保留在 $StateDir，可手动删除。"
    return
}

if (-not (Test-Path -LiteralPath $CoreScript)) {
    throw "找不到核心脚本 $CoreScript，请确保 tray_autoshow.py 与本文件在同一目录。"
}
$pyw = Find-Pythonw
if (-not $pyw) {
    throw "未找到 pythonw.exe。请先安装 Python 3 并确保 pythonw.exe 在 PATH 中。"
}
Write-Host "使用解释器: $pyw"

# 先建基线（把当前已有图标登记为已知，不改其状态），否则首次触发会把待开的新图标跳过
if (-not (Test-Path -LiteralPath $StateDir)) {
    New-Item -ItemType Directory -Path $StateDir -Force | Out-Null
}
if (-not (Test-Path -LiteralPath $KnownFile)) {
    & (Get-Command python.exe -ErrorAction SilentlyContinue).Source $CoreScript
    Write-Host "已登记现有图标为基线（未改动其状态）。"
}

$action = New-ScheduledTaskAction -Execute $pyw -Argument "`"$CoreScript`""
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddSeconds(20) -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes)
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -Hidden
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Description 'Win11 托盘图标自动显示：pythonw 静默执行，仅对新出现的图标开启' -Force | Out-Null

Write-Host "安装完成：计划任务 $TaskName，每 $IntervalMinutes 分钟检测一次（无窗口）。"
Write-Host "状态目录：$StateDir"
Write-Host "卸载：powershell -ExecutionPolicy Bypass -File `"$ScriptDir\install.ps1`" -Uninstall"
