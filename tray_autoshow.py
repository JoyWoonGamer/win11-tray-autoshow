#!/usr/bin/env python3
"""
Win11 托盘图标自动显示工具（核心检测逻辑）。

用 pythonw.exe 执行可完全避免控制台窗口弹出；由计划任务每分钟调用一次。
只对首次出现的托盘图标自动开启，已登记的图标（含用户主动关闭的）一律不碰。

状态目录：%LOCALAPPDATA%/TrayIconAutoShow
"""
import os
import sys
import winreg
from datetime import datetime
from pathlib import Path

STATE_DIR = Path(os.environ.get("LOCALAPPDATA", "")) / "TrayIconAutoShow"
KNOWN_FILE = STATE_DIR / "known.txt"
LOG_FILE = STATE_DIR / "activity.log"
KEY_PATH = r"Control Panel\NotifyIconSettings"


def log(msg: str) -> None:
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        with LOG_FILE.open("a", encoding="utf-8") as f:
            f.write(f"{datetime.now():%Y-%m-%d %H:%M:%S}  {msg}\n")
    except Exception:
        pass


def read_known() -> set:
    if not KNOWN_FILE.exists():
        return set()
    try:
        return {line.strip() for line in KNOWN_FILE.read_text(encoding="utf-8").splitlines() if line.strip()}
    except Exception:
        return set()


def list_tray_items():
    """返回 [(子项名, IsPromoted, ExecutablePath), ...]"""
    items = []
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, KEY_PATH) as key:
            i = 0
            while True:
                try:
                    sub = winreg.EnumKey(key, i)
                except OSError:
                    break
                i += 1
                try:
                    with winreg.OpenKey(key, sub) as sk:
                        try:
                            promoted, _ = winreg.QueryValueEx(sk, "IsPromoted")
                        except OSError:
                            promoted = None
                        try:
                            exe, _ = winreg.QueryValueEx(sk, "ExecutablePath")
                        except OSError:
                            exe = ""
                        items.append((sub, promoted, exe))
                except OSError:
                    items.append((sub, None, ""))
    except OSError:
        pass
    return items


def init_baseline(items) -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    KNOWN_FILE.write_text("\n".join(name for name, _, _ in items), encoding="utf-8")
    log(f"首次安装：登记 {len(items)} 个现有图标为基线，未改动其状态。")


def scan() -> None:
    items = list_tray_items()
    STATE_DIR.mkdir(parents=True, exist_ok=True)

    if not KNOWN_FILE.exists():
        init_baseline(items)
        return

    known = read_known()
    new_items = [(n, p, e) for n, p, e in items if n not in known]
    if not new_items:
        return

    lines = []
    for name, promoted, exe in new_items:
        try:
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, f"{KEY_PATH}\\{name}", 0, winreg.KEY_WRITE) as sk:
                winreg.SetValueEx(sk, "IsPromoted", 0, winreg.REG_DWORD, 1)
            old = "<none>" if promoted is None else str(promoted)
            lines.append(f"  {name}  IsPromoted {old}->1  {exe}")
        except OSError as exc:
            lines.append(f"  {name}  开启失败: {exc}")

    KNOWN_FILE.write_text("\n".join(n for n, _, _ in items), encoding="utf-8")
    log(f"检测到 {len(new_items)} 个新托盘图标，已自动开启：\n" + "\n".join(lines))


if __name__ == "__main__":
    scan()
