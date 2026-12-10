# Win11 托盘图标自动显示

Windows 11 把新装软件的托盘图标默认收进任务栏右下角的 `^` 折叠区，每装一个软件都得手动去
「设置 → 个性化 → 任务栏 → 其他系统托盘图标」把开关打开。这个工具让**新出现的托盘图标自动显示**，
不用再逐个点。

## 它做什么

- 每 1 分钟检测一次系统托盘注册表，发现**首次出现**的图标就自动开启显示。
- **不会**重新打开你主动关掉的图标——已在册的图标（含你手动隐藏的）一律不碰。
- 用 `pythonw.exe` 运行，**完全无窗口**，不会每分钟弹黑色控制台。
- 只影响当前用户（HKCU），不需要管理员权限。

## 原理

Windows 给每个托盘程序在注册表 `HKCU:\Control Panel\NotifyIconSettings` 下建一个子项，
其中 `IsPromoted=1` 表示图标显示在任务栏。

工具维护一份「已见图标」基线（`%LOCALAPPDATA%\TrayIconAutoShow\known.txt`）：
扫描时只处理不在基线里的新子项，把它设为 `IsPromoted=1`，然后更新基线。

> 为什么不用 WMI 事件做「新增即触发」？微软的 `RegistryTreeChangeEvent` 明确不支持
> `HKEY_CURRENT_USER` 配置单元，托盘设置恰好在 HKCU 下，所以只能轮询。
> 实测每分钟一次的开销可忽略（遍历约 80 个注册表子项，几毫秒）。

## 安装

需要 Python 3（依赖 `pythonw.exe` 和内置 `winreg`，无需第三方包）。

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

安装器会：找到 pythonw.exe → 建立当前图标基线 → 注册计划任务 `TrayIcons-AutoPromote`（每 1 分钟，静默）。

自定义间隔（1–60 分钟）：

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -IntervalMinutes 5
```

## 卸载

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -Uninstall
```

只删计划任务；脚本和状态文件保留，想彻底清理可手动删除 `%LOCALAPPDATA%\TrayIconAutoShow\`。

## 文件说明

| 文件 | 用途 |
| --- | --- |
| `tray_autoshow.py` | 核心检测逻辑，由 pythonw 静默调用（**推荐**） |
| `install.ps1` | 一键安装 / 卸载计划任务 |
| `tray-autoshow.ps1` | PowerShell 版核心逻辑（备用；计划任务调它会闪窗口，故默认用 Python 版） |

## 验证与兼容

在本机 Windows 11 25H2 实测：

- 新图标 `IsPromoted 0 → 1` 自动开启 ✅
- 已在册图标手动关成 0 后不被改回 ✅
- 计划任务 `LastTaskResult=0`，无窗口弹出 ✅

卸载后如需重新启用，再跑一次安装器即可。

## License

MIT
