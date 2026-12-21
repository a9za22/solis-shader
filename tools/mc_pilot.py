#!/usr/bin/env python3
"""
mc_pilot.py - Zero-dependency Win32 Minecraft Live Automation & Screenshot Tool
Uses hardware scan codes (SendInput) + EN-US layout switch + Unicode clipboard paste
so Chinese IMEs never intercept slash commands or Iris hotkeys (R / O / F2 / Esc).
"""

from __future__ import annotations

import argparse
import ctypes
import os
from ctypes import wintypes
import re
import struct
import sys
import time
import zlib
from pathlib import Path

user32 = ctypes.WinDLL("user32", use_last_error=True)
gdi32 = ctypes.WinDLL("gdi32", use_last_error=True)
kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)

LOG_PATH = Path(os.environ["SOLIS_MC_LOG"]) if os.environ.get("SOLIS_MC_LOG") else None

# --- Win32 constants ---
WM_INPUTLANGCHANGEREQUEST = 0x0050
SW_RESTORE = 9
SW_MAXIMIZE = 3
INPUT_KEYBOARD = 1
INPUT_MOUSE = 0
KEYEVENTF_SCANCODE = 0x0008
KEYEVENTF_KEYUP = 0x0002
MOUSEEVENTF_LEFTDOWN = 0x0002
MOUSEEVENTF_LEFTUP = 0x0004
CF_UNICODETEXT = 13
GMEM_MOVEABLE = 0x0002
PW_RENDERFULLCONTENT = 2

# Hardware scan codes (Set 1, layout-independent)
SCANCODES = {
    "esc": 0x01,
    "1": 0x02, "2": 0x03, "3": 0x04, "4": 0x05, "5": 0x06,
    "6": 0x07, "7": 0x08, "8": 0x09, "9": 0x0A, "0": 0x0B,
    "q": 0x10, "w": 0x11, "e": 0x12, "r": 0x13, "t": 0x14,
    "o": 0x18, "a": 0x1E, "s": 0x1F, "d": 0x20, "f": 0x21, "k": 0x25,
    "v": 0x2F, "c": 0x2E, "ctrl": 0x1D, "shift": 0x2A,
    "enter": 0x1C, "space": 0x39, "minus": 0x0C,
    "f1": 0x3B, "f2": 0x3C, "f3": 0x3D, "f5": 0x3F,
}

# --- Structures ---
class RECT(ctypes.Structure):
    _fields_ = [("left", ctypes.c_long), ("top", ctypes.c_long), ("right", ctypes.c_long), ("bottom", ctypes.c_long)]

class POINT(ctypes.Structure):
    _fields_ = [("x", ctypes.c_long), ("y", ctypes.c_long)]

class KEYBDINPUT(ctypes.Structure):
    _fields_ = [
        ("wVk", wintypes.WORD),
        ("wScan", wintypes.WORD),
        ("dwFlags", wintypes.DWORD),
        ("time", wintypes.DWORD),
        ("dwExtraInfo", ctypes.c_size_t),
    ]

class MOUSEINPUT(ctypes.Structure):
    _fields_ = [
        ("dx", ctypes.c_long),
        ("dy", ctypes.c_long),
        ("mouseData", wintypes.DWORD),
        ("dwFlags", wintypes.DWORD),
        ("time", wintypes.DWORD),
        ("dwExtraInfo", ctypes.c_size_t),
    ]

class HARDWAREINPUT(ctypes.Structure):
    _fields_ = [("uMsg", wintypes.DWORD), ("wParamL", wintypes.WORD), ("wParamH", wintypes.WORD)]

class _INPUTUNION(ctypes.Union):
    _fields_ = [("ki", KEYBDINPUT), ("mi", MOUSEINPUT), ("hi", HARDWAREINPUT)]

class INPUT(ctypes.Structure):
    _fields_ = [("type", wintypes.DWORD), ("union", _INPUTUNION)]

class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [
        ("biSize", wintypes.DWORD),
        ("biWidth", ctypes.c_long),
        ("biHeight", ctypes.c_long),
        ("biPlanes", wintypes.WORD),
        ("biBitCount", wintypes.WORD),
        ("biCompression", wintypes.DWORD),
        ("biSizeImage", wintypes.DWORD),
        ("biXPelsPerMeter", ctypes.c_long),
        ("biYPelsPerMeter", ctypes.c_long),
        ("biClrUsed", wintypes.DWORD),
        ("biClrImportant", wintypes.DWORD),
    ]

class BITMAPINFO(ctypes.Structure):
    _fields_ = [("bmiHeader", BITMAPINFOHEADER), ("bmiColors", wintypes.DWORD * 3)]

# Explicit 64-bit safe argtypes/restypes
WNDENUMPROC = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
user32.EnumWindows.argtypes = [WNDENUMPROC, wintypes.LPARAM]
user32.GetWindowTextW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
user32.IsWindowVisible.argtypes = [wintypes.HWND]
user32.GetWindowRect.argtypes = [wintypes.HWND, ctypes.POINTER(RECT)]
user32.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(RECT)]
user32.ClientToScreen.argtypes = [wintypes.HWND, ctypes.POINTER(POINT)]
user32.SetForegroundWindow.argtypes = [wintypes.HWND]
user32.ShowWindow.argtypes = [wintypes.HWND, ctypes.c_int]
user32.SetWindowPos.argtypes = [wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.UINT]
user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
user32.AttachThreadInput.argtypes = [wintypes.DWORD, wintypes.DWORD, wintypes.BOOL]
user32.GetForegroundWindow.restype = wintypes.HWND
user32.PostMessageW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
user32.SendInput.argtypes = [wintypes.UINT, ctypes.POINTER(INPUT), ctypes.c_int]
user32.SetCursorPos.argtypes = [ctypes.c_int, ctypes.c_int]
user32.OpenClipboard.argtypes = [wintypes.HWND]
user32.SetClipboardData.argtypes = [wintypes.UINT, wintypes.HANDLE]
user32.SetClipboardData.restype = wintypes.HANDLE
user32.GetDC.argtypes = [wintypes.HWND]
user32.GetDC.restype = wintypes.HDC
user32.ReleaseDC.argtypes = [wintypes.HWND, wintypes.HDC]
user32.PrintWindow.argtypes = [wintypes.HWND, wintypes.HDC, wintypes.UINT]
user32.SetProcessDPIAware.argtypes = []
user32.SetProcessDPIAware()

gdi32.CreateCompatibleDC.argtypes = [wintypes.HDC]
gdi32.CreateCompatibleDC.restype = wintypes.HDC
gdi32.CreateCompatibleBitmap.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int]
gdi32.CreateCompatibleBitmap.restype = wintypes.HBITMAP
gdi32.SelectObject.argtypes = [wintypes.HDC, wintypes.HGDIOBJ]
gdi32.SelectObject.restype = wintypes.HGDIOBJ
gdi32.DeleteObject.argtypes = [wintypes.HGDIOBJ]
gdi32.DeleteDC.argtypes = [wintypes.HDC]
gdi32.GetDIBits.argtypes = [wintypes.HDC, wintypes.HBITMAP, wintypes.UINT, wintypes.UINT, ctypes.c_void_p, ctypes.POINTER(BITMAPINFO), wintypes.UINT]
gdi32.BitBlt.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.HDC, ctypes.c_int, ctypes.c_int, wintypes.DWORD]

kernel32.GlobalAlloc.argtypes = [wintypes.UINT, ctypes.c_size_t]
kernel32.GlobalAlloc.restype = wintypes.HGLOBAL
kernel32.GlobalLock.argtypes = [wintypes.HGLOBAL]
kernel32.GlobalLock.restype = ctypes.c_void_p
kernel32.GlobalUnlock.argtypes = [wintypes.HGLOBAL]
kernel32.GetCurrentThreadId.restype = wintypes.DWORD


def find_mc_window() -> tuple[int, str]:
    found: list[tuple[int, str]] = []

    def cb(hwnd: int, _lparam: int) -> bool:
        if user32.IsWindowVisible(hwnd):
            buf = ctypes.create_unicode_buffer(512)
            user32.GetWindowTextW(hwnd, buf, 512)
            t = buf.value
            if re.search(r"Minecraft|Fabric Loader|NeoForge|Forge", t) and not re.search(r"Visual Studio Code|PowerShell|Terminal", t):
                found.append((hwnd, t))
                return False
        return True

    user32.EnumWindows(WNDENUMPROC(cb), 0)
    if not found:
        raise RuntimeError("Minecraft window not found")
    return found[0]


def focus_window(hwnd: int) -> None:
    fg = user32.GetForegroundWindow()
    if fg != hwnd:
        cur_tid = kernel32.GetCurrentThreadId()
        fg_tid = user32.GetWindowThreadProcessId(fg, None) if fg else 0
        tgt_tid = user32.GetWindowThreadProcessId(hwnd, None)
        if fg_tid and fg_tid != cur_tid:
            user32.AttachThreadInput(cur_tid, fg_tid, True)
        if tgt_tid and tgt_tid != cur_tid:
            user32.AttachThreadInput(cur_tid, tgt_tid, True)
        user32.ShowWindow(hwnd, SW_RESTORE if user32.IsIconic(hwnd) else 5)
        user32.SetForegroundWindow(hwnd)
        if fg_tid and fg_tid != cur_tid:
            user32.AttachThreadInput(cur_tid, fg_tid, False)
        if tgt_tid and tgt_tid != cur_tid:
            user32.AttachThreadInput(cur_tid, tgt_tid, False)
        time.sleep(0.12)
    # Switch thread keyboard layout to EN-US so IME does not hijack hotkeys
    user32.PostMessageW(hwnd, WM_INPUTLANGCHANGEREQUEST, 0, 0x04090409)
    time.sleep(0.05)


def send_scancode(sc: int, up: bool = False) -> None:
    inp = INPUT()
    inp.type = INPUT_KEYBOARD
    inp.union.ki = KEYBDINPUT(0, sc, KEYEVENTF_SCANCODE | (KEYEVENTF_KEYUP if up else 0), 0, 0)
    user32.SendInput(1, ctypes.byref(inp), ctypes.sizeof(INPUT))


def tap_key(name: str, hold: float = 0.05) -> None:
    sc = SCANCODES[name.lower()]
    send_scancode(sc, False)
    time.sleep(hold)
    send_scancode(sc, True)
    time.sleep(0.06)


def combo_ctrl(name: str) -> None:
    sc_ctrl = SCANCODES["ctrl"]
    sc_key = SCANCODES[name.lower()]
    send_scancode(sc_ctrl, False)
    time.sleep(0.03)
    send_scancode(sc_key, False)
    time.sleep(0.04)
    send_scancode(sc_key, True)
    time.sleep(0.03)
    send_scancode(sc_ctrl, True)
    time.sleep(0.06)


def set_clipboard_text(text: str) -> None:
    data = (text + "\0").encode("utf-16-le")
    for _ in range(10):
        if user32.OpenClipboard(None):
            break
        time.sleep(0.05)
    else:
        raise RuntimeError("Failed to open clipboard")
    try:
        user32.EmptyClipboard()
        hmem = kernel32.GlobalAlloc(GMEM_MOVEABLE, len(data))
        ptr = kernel32.GlobalLock(hmem)
        ctypes.memmove(ptr, data, len(data))
        kernel32.GlobalUnlock(hmem)
        user32.SetClipboardData(CF_UNICODETEXT, hmem)
    finally:
        user32.CloseClipboard()


def click_rel(hwnd: int, rx: float, ry: float) -> None:
    focus_window(hwnd)
    crect = RECT()
    user32.GetClientRect(hwnd, ctypes.byref(crect))
    pt = POINT(int(crect.right * rx), int(crect.bottom * ry))
    user32.ClientToScreen(hwnd, ctypes.byref(pt))
    user32.SetCursorPos(pt.x, pt.y)
    time.sleep(0.08)
    down = INPUT()
    down.type = INPUT_MOUSE
    down.union.mi = MOUSEINPUT(0, 0, 0, MOUSEEVENTF_LEFTDOWN, 0, 0)
    up = INPUT()
    up.type = INPUT_MOUSE
    up.union.mi = MOUSEINPUT(0, 0, 0, MOUSEEVENTF_LEFTUP, 0, 0)
    user32.SendInput(1, ctypes.byref(down), ctypes.sizeof(INPUT))
    time.sleep(0.05)
    user32.SendInput(1, ctypes.byref(up), ctypes.sizeof(INPUT))
    time.sleep(0.18)


def write_png(path: Path, w: int, h: int, bgra: bytes) -> None:
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    rows = []
    stride = w * 4
    for y in range(h):
        row = bgra[y * stride:(y + 1) * stride]
        rgb = bytearray(w * 3)
        rgb[0::3] = row[2::4]
        rgb[1::3] = row[1::4]
        rgb[2::3] = row[0::4]
        rows.append(b"\x00" + bytes(rgb))
    raw = b"".join(rows)
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 6))
    png += chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def snap_window(hwnd: int, out_path: Path, delay: float = 0.0) -> None:
    if delay > 0:
        time.sleep(delay)
    rect = RECT()
    user32.GetWindowRect(hwnd, ctypes.byref(rect))
    w = rect.right - rect.left
    h = rect.bottom - rect.top
    hdc_win = user32.GetDC(hwnd)
    hdc_mem = gdi32.CreateCompatibleDC(hdc_win)
    hbmp = gdi32.CreateCompatibleBitmap(hdc_win, w, h)
    old = gdi32.SelectObject(hdc_mem, hbmp)
    ok = user32.PrintWindow(hwnd, hdc_mem, PW_RENDERFULLCONTENT)
    if not ok:
        hdc_scr = user32.GetDC(None)
        gdi32.BitBlt(hdc_mem, 0, 0, w, h, hdc_scr, rect.left, rect.top, 0x00CC0020)
        user32.ReleaseDC(None, hdc_scr)

    bmi = BITMAPINFO()
    bmi.bmiHeader.biSize = ctypes.sizeof(BITMAPINFOHEADER)
    bmi.bmiHeader.biWidth = w
    bmi.bmiHeader.biHeight = -h  # top-down
    bmi.bmiHeader.biPlanes = 1
    bmi.bmiHeader.biBitCount = 32
    bmi.bmiHeader.biCompression = 0
    buf = (ctypes.c_ubyte * (w * h * 4))()
    gdi32.GetDIBits(hdc_mem, hbmp, 0, h, buf, ctypes.byref(bmi), 0)

    gdi32.SelectObject(hdc_mem, old)
    gdi32.DeleteObject(hbmp)
    gdi32.DeleteDC(hdc_mem)
    user32.ReleaseDC(hwnd, hdc_win)

    write_png(out_path, w, h, bytes(buf))
    print(f"SNAP {out_path} ({w}x{h})")


def send_cmd(hwnd: int, cmd: str, wait_after: float = 0.35) -> None:
    focus_window(hwnd)
    tap_key("t", 0.05)
    time.sleep(0.18)
    set_clipboard_text(cmd)
    combo_ctrl("a")
    combo_ctrl("v")
    time.sleep(0.08)
    tap_key("enter", 0.05)
    time.sleep(wait_after)
    print(f"CMD: {cmd}")


def print_recent_log(since_size: int) -> None:
    if not LOG_PATH or not LOG_PATH.is_file():
        print("[INFO] Log path not configured or not found (set SOLIS_MC_LOG to tail latest.log).")
        return
    data = LOG_PATH.read_bytes()
    chunk = data[since_size:] if since_size < len(data) else b""
    text = chunk.decode("utf-8", errors="replace")
    lines = [l for l in text.splitlines() if l.strip()]
    if not lines:
        print("[LOG] (no new lines)")
        return
    for l in lines[-35:]:
        print("  ", l)


def main() -> None:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="action", required=True)

    sub.add_parser("find")
    sub.add_parser("focus")
    p_res = sub.add_parser("resize")
    p_res.add_argument("w", type=int)
    p_res.add_argument("h", type=int)

    p_clk = sub.add_parser("click")
    p_clk.add_argument("rx", type=float)
    p_clk.add_argument("ry", type=float)

    p_key = sub.add_parser("key")
    p_key.add_argument("name")
    p_key.add_argument("--wait", type=float, default=0.2)

    p_cmd = sub.add_parser("cmd")
    p_cmd.add_argument("text")
    p_cmd.add_argument("--wait", type=float, default=0.35)

    p_rel = sub.add_parser("reload")
    p_rel.add_argument("--wait", type=float, default=3.2)

    p_snp = sub.add_parser("snap")
    p_snp.add_argument("out")
    p_snp.add_argument("--delay", type=float, default=0.6)

    args = ap.parse_args()
    hwnd, title = find_mc_window()

    if args.action == "find":
        r = RECT()
        user32.GetWindowRect(hwnd, ctypes.byref(r))
        print(f"HWND=0x{hwnd:X} TITLE={title} RECT=({r.left},{r.top})-({r.right},{r.bottom}) SIZE={r.right-r.left}x{r.bottom-r.top}")
    elif args.action == "focus":
        focus_window(hwnd)
        print("Focused:", title)
    elif args.action == "resize":
        user32.ShowWindow(hwnd, SW_RESTORE)
        user32.SetWindowPos(hwnd, None, 60, 40, args.w, args.h, 0x0004 | 0x0040)
        focus_window(hwnd)
        time.sleep(0.25)
        r = RECT()
        user32.GetWindowRect(hwnd, ctypes.byref(r))
        print(f"Resized to {r.right-r.left}x{r.bottom-r.top}")
    elif args.action == "click":
        click_rel(hwnd, args.rx, args.ry)
        print(f"Clicked rel ({args.rx:.2f}, {args.ry:.2f})")
    elif args.action == "key":
        focus_window(hwnd)
        tap_key(args.name)
        time.sleep(args.wait)
        print("Key:", args.name)
    elif args.action == "cmd":
        send_cmd(hwnd, args.text, args.wait)
    elif args.action == "reload":
        sz = LOG_PATH.stat().st_size if (LOG_PATH and LOG_PATH.is_file()) else 0
        focus_window(hwnd)
        tap_key("r", 0.08)
        time.sleep(args.wait)
        print("Reload triggered; new log lines:")
        print_recent_log(sz)
    elif args.action == "snap":
        snap_window(hwnd, Path(args.out), args.delay)


if __name__ == "__main__":
    main()
