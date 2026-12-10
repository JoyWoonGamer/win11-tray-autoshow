<#
.SYNOPSIS
    Win11 托盘图标自动显示工具：新出现的托盘图标自动开启，不覆盖用户主动关闭的图标。

.DESCRIPTION
    Windows 11 把新装软件的托盘图标默认收进「^」折叠区，每个都要手动去
    「设置 > 个性化 > 任务栏 > 其他系统托盘图标」开通。本工具用计划任务每分钟
    检测一次，只对「首次出现」的托盘图标自动开启，已登记的图标（包括你主动
    关掉的）一律不碰。

    原理：每个托盘程序在 HKCU:\Control Panel\NotifyIconSettings 下有一个子项，
    其 IsPromoted=1 表示显示在任务栏。本工具维护一份「已见图标」基线，发现新
    子项就把它设为 1 并记入基线。

.PARAMETER Install
    安装：注册计划任务（每 1 分钟、静默），并把当前已有图标登记为基线（不改其状态）。

.PARAMETER Uninstall
    卸载：删除计划任务。脚本与状态文件保留，可手动清理。

.PARAMETER Run
    执行一次检测（供计划任务调用；一般不用手动跑）。

.PARAMETER IntervalMinutes
    检测间隔分钟数，默认 1。仅 Install 时有效。

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\tray-autoshow.ps1 -Install

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\tray-autoshow.ps1 -Uninstall

.NOTES
    只影响当前用户（HKCU），不需要管理员权限。
    已在本机 Win11 25H2 实测通过。
#>
param(
    [switch]$Install,
    [switch]$Uninstall,
    [switch]$Run,
    [ValidateRange(1, 60)][int]$IntervalMinutes = 1
)

$ErrorActionPreference = 'Stop'

# ---- 路径与常量（全部相对当前用户，不硬编码用户名）----
$TaskName   = 'TrayIcons-AutoPromote'
$ScriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$ScriptPath = $MyInvocation.MyCommand.Path
$StateDir   = Join-Path $env:LOCALAPPDATA 'TrayIconAutoShow'
$KnownFile  = Join-Path $StateDir 'known.txt'
$LogFile    = Join-Path $StateDir 'activity.log'
$KeyPath    = 'HKCU:\Control Panel\NotifyIconSettings'

function Write-Log([string]$Message) {
    $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "$ts  $Message"
    Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
}

function Get-TrayIds {
    @(Get-ChildItem -LiteralPath $KeyPath -ErrorAction SilentlyContinue | ForEach-Object { $_.PSChildName })
}

# ---- 执行一次检测 ----
function Invoke-Scan {
    if (-not (Test-Path -LiteralPath $StateDir)) {
        New-Item -ItemType Directory -Path $StateDir -Force | Out-Null
    }
    $items = @(Get-ChildItem -LiteralPath $KeyPath -ErrorAction SilentlyContinue)
    $allIds = @($items | ForEach-Object { $_.PSChildName })

    # 基线不存在：登记现状后退出，不改任何图标状态
    if (-not (Test-Path -LiteralPath $KnownFile)) {
        [IO.File]::WriteAllLines($KnownFile, $allIds, [Text.Encoding]::UTF8)
        Write-Log "首次安装：登记 $($allIds.Count) 个现有图标为基线，未改动其状态。"
        return
    }

    $known = @{}
    Get-Content -LiteralPath $KnownFile -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_) { $known[$_] = $true }
    }
    $newIds = @($allIds | Where-Object { -not $known.ContainsKey($_) })
    if ($newIds.Count -eq 0) { return }

    $lines = @()
    foreach ($item in $items) {
        if ($newIds -notcontains $item.PSChildName) { continue }
        $exe = [string]$item.GetValue('ExecutablePath', '')
        $old = $item.GetValue('IsPromoted', $null)
        Set-ItemProperty -LiteralPath $item.PSPath -Name 'IsPromoted' -Value 1 -Type DWord
        $oldText = if ($null -eq $old) { '<none>' } else { $old }
        $lines += ("  {0}  IsPromoted {1}->1  {2}" -f $item.PSChildName, $oldText, $exe)
    }
    [IO.File]::WriteAllLines($KnownFile, $allIds, [Text.Encoding]::UTF8)
    Write-Log ("检测到 {0} 个新托盘图标，已自动开启：`n{1}" -f $newIds.Count, ($lines -join "`n"))
}

# ---- 安装 ----
function Install-Tool {
    if (-not (Test-Path -LiteralPath $StateDir)) {
        New-Item -ItemType Directory -Path $StateDir -Force | Out-Null
    }
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Write-Host "计划任务 $TaskName 已存在，将覆盖更新。"
    }
    # -WindowStyle Hidden：避免每分钟弹黑色 PowerShell 窗口
    $arg = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{0}" -Run' -f $ScriptPath
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg
    $trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddSeconds(20) -RepetitionInterval (New-TimeSpan -Minutes $IntervalMinutes)
    $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 2) -Hidden
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -Description 'Win11 托盘图标自动显示：仅对新出现的图标开启' -Force | Out-Null

    # 基线不存在时先建基线，否则第一次触发会把待开的新图标当成已知项跳过
    if (-not (Test-Path -LiteralPath $KnownFile)) {
        $allIds = Get-TrayIds
        [IO.File]::WriteAllLines($KnownFile, $allIds, [Text.Encoding]::UTF8)
        Write-Host "已登记 $($allIds.Count) 个现有图标为基线（未改动其状态）。"
    }
    Write-Host "安装完成：计划任务 $TaskName，每 $IntervalMinutes 分钟检测一次（静默）。"
    Write-Host "状态目录：$StateDir"
    Write-Host "卸载：powershell -ExecutionPolicy Bypass -File `"$ScriptPath`" -Uninstall"
}

# ---- 卸载 ----
function Uninstall-Tool {
    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Host "已删除计划任务 $TaskName。"
    } else {
        Write-Host "计划任务 $TaskName 不存在，无需卸载。"
    }
    Write-Host "状态和日志文件保留在 $StateDir，可手动删除。"
}

# ---- 入口 ----
if ($Install)         { Install-Tool; return }
if ($Uninstall)       { Uninstall-Tool; return }
if ($Run)             { Invoke-Scan; return }
Write-Host "请指定操作参数：-Install / -Uninstall / -Run（-Run 由计划任务调用）"
Write-Host "示例：powershell -ExecutionPolicy Bypass -File `"$ScriptPath`" -Install"
