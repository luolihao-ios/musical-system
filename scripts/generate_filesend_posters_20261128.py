"""生成 iYue File Transfer 1.0.3 版（2026-11-28）三语言 × 三设备共 36 张 App Store 宣传图与验收清单。"""
import hashlib
import json
import os
import struct
import subprocess
import tempfile
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "marketing" / "file-send-2026-11-28"
ARTIFACT_DIR = Path(r"C:\Users\Administrator\.gemini\antigravity\brain\64bb20fc-c8ac-4310-b8f4-edbfe55dff0b")


def find_browser() -> str:
    for candidate in (
        r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
        r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    ):
        if Path(candidate).exists():
            return candidate
    raise FileNotFoundError("Headless Edge/Chrome not found")


DEVICES = {
    "iphone-medium": {"vw": 402, "vh": 874, "scale": 3, "width": 1206, "height": 2622},
    "iphone-duo": {"vw": 466, "vh": 678, "scale": 3, "width": 1398, "height": 2034},
    "ipad-13": {"vw": 1032, "vh": 1376, "scale": 2, "width": 2064, "height": 2752},
}

POSTER_SPECS = [
    {"slug": "01-filesend-20261128-connect", "theme": "indigo", "mode": "connect"},
    {"slug": "02-filesend-20261128-receive", "theme": "violet", "mode": "receive"},
    {"slug": "03-filesend-20261128-send", "theme": "cobalt", "mode": "send"},
    {"slug": "04-filesend-20261128-web", "theme": "royal", "mode": "web"},
]

LOCALE_CONTENT = {
    "zh-Hans": {
        "brand": "iOS文件传输助手 · file send",
        "nav_title": "浏览器传文件",
        "font_stack": '"Microsoft YaHei UI", "PingFang SC", "Segoe UI", sans-serif',
        "status_brand": "file send",
        "posters": [
            {"title": "扫码开网页，一点即连", "subhead": "6 位访问码 · 一键复制 · 端口占用秒切换"},
            {"title": "多文件直传，一键入曲库", "subhead": "实时进度分类图标 · 音频直接导入播放器"},
            {"title": "三宫格直选，极速发电脑", "subhead": "文件 / 媒体 / 音乐 · 图标操作零门槛"},
            {"title": "电脑免装端，拖入就传", "subhead": "任意浏览器输入地址即传 · 局域网高速直连"},
        ],
        "ui": {
            "online": "在线",
            "copy": "复制",
            "port": "换端口",
            "qr": "扫码",
            "awake": "保持亮屏",
            "folder_tag": "file send",
            "receive": "接收",
            "send": "发送",
            "waiting": "等待文件",
            "step_wifi": "同网络",
            "step_pin": "输入码",
            "step_drop": "拖入",
            "receive_batch": "接收文件",
            "completed": "接收完成",
            "import_music": "导入爱乐之城",
            "tile_file": "文件",
            "tile_media": "媒体",
            "tile_music": "音乐",
            "queue": "待发送",
            "edit": "编辑",
            "send_cta": "发送给电脑",
            "web_send": "发送",
            "web_receive": "接收",
            "web_settings": "设置",
            "web_folder": "文件夹",
            "web_summary": "文件：3 · 大小：57.0 MB",
            "web_drop": "文件或文件夹拖到这里",
            "web_cta": "发送到手机",
            "files": [
                ("旅行照片.zip", "48.2 MB", "2026-11-28/旅行照片.zip", "zip", False),
                ("会议记录.pdf", "2.4 MB", "2026-11-28/会议记录.pdf", "pdf", False),
                ("我的音乐.mp3", "7.8 MB", "2026-11-28/我的音乐.mp3", "music", True),
            ],
        },
    },
    "zh-Hant": {
        "brand": "iOS 文件傳輸助手 · file send",
        "nav_title": "瀏覽器傳檔案",
        "font_stack": '"Microsoft JhengHei UI", "PingFang TC", "Segoe UI", sans-serif',
        "status_brand": "file send",
        "posters": [
            {"title": "掃碼開網頁，一點即連", "subhead": "6 位存取碼 · 一鍵複製 · 連接埠衝突秒切換"},
            {"title": "多檔高速傳，一鍵入樂庫", "subhead": "即時進度分類圖示 · 音訊直接匯入播放器"},
            {"title": "三格直覺選，秒傳給電腦", "subhead": "檔案 / 媒體 / 音樂 · 圖示操作零負擔"},
            {"title": "電腦免安裝，拖入即傳", "subhead": "任意瀏覽器輸入位址即連 · 區網高速直傳"},
        ],
        "ui": {
            "online": "線上",
            "copy": "複製",
            "port": "換連接埠",
            "qr": "掃碼",
            "awake": "保持螢幕開啟",
            "folder_tag": "file send",
            "receive": "接收",
            "send": "傳送",
            "waiting": "等待檔案",
            "step_wifi": "同網路",
            "step_pin": "輸入碼",
            "step_drop": "拖入",
            "receive_batch": "接收檔案",
            "completed": "接收完成",
            "import_music": "匯入愛樂之城",
            "tile_file": "檔案",
            "tile_media": "媒體",
            "tile_music": "音樂",
            "queue": "待傳送",
            "edit": "編輯",
            "send_cta": "傳送給電腦",
            "web_send": "傳送",
            "web_receive": "接收",
            "web_settings": "設定",
            "web_folder": "資料夾",
            "web_summary": "檔案：3 · 大小：57.0 MB",
            "web_drop": "檔案或資料夾拖曳至此",
            "web_cta": "傳送到手機",
            "files": [
                ("旅行照片.zip", "48.2 MB", "2026-11-28/旅行照片.zip", "zip", False),
                ("會議記錄.pdf", "2.4 MB", "2026-11-28/會議記錄.pdf", "pdf", False),
                ("我的音樂.mp3", "7.8 MB", "2026-11-28/我的音樂.mp3", "music", True),
            ],
        },
    },
    "en-US": {
        "brand": "iYue File Transfer",
        "nav_title": "Browser Transfer",
        "font_stack": '"SF Pro Display", "Segoe UI", system-ui, sans-serif',
        "status_brand": "file send",
        "posters": [
            {"title": "Scan or Tap. Instant Link.", "subhead": "6-Digit PIN · 1-Tap Copy · Auto Port Switch"},
            {"title": "Batch Receive & Music Sync", "subhead": "Live Progress · Smart File Icons · 1-Tap Import"},
            {"title": "Icon Grid. Zero Clutter.", "subhead": "Files, Media & Music · Send to PC in Seconds"},
            {"title": "Any Browser. No PC App.", "subhead": "Drop Files or Folders · Full-Speed LAN Transfer"},
        ],
        "ui": {
            "online": "Online",
            "copy": "Copy",
            "port": "Switch Port",
            "qr": "QR",
            "awake": "Keep awake",
            "folder_tag": "file send",
            "receive": "Receive",
            "send": "Send",
            "waiting": "Waiting",
            "step_wifi": "Same Wi-Fi",
            "step_pin": "PIN",
            "step_drop": "Drop",
            "receive_batch": "Receive files",
            "completed": "Complete",
            "import_music": "Import to AiYue",
            "tile_file": "Files",
            "tile_media": "Media",
            "tile_music": "Music",
            "queue": "Queue",
            "edit": "Edit",
            "send_cta": "Send to computer",
            "web_send": "Send",
            "web_receive": "Receive",
            "web_settings": "Settings",
            "web_folder": "Folder",
            "web_summary": "Files: 3 · Size: 57.0 MB",
            "web_drop": "Drop files or folders here",
            "web_cta": "Send to phone",
            "files": [
                ("Travel_Photos.zip", "48.2 MB", "2026-11-28/Travel_Photos.zip", "zip", False),
                ("Meeting_Notes.pdf", "2.4 MB", "2026-11-28/Meeting_Notes.pdf", "pdf", False),
                ("Favorite_Track.mp3", "7.8 MB", "2026-11-28/Favorite_Track.mp3", "music", True),
            ],
        },
    },
}


def canvas_backdrop_css(theme: str) -> str:
    palettes = {
        "indigo": ("#15103a", "#2b2170", "#5545d4", "rgba(124,110,240,0.34)"),
        "violet": ("#18113f", "#34227a", "#6346d9", "rgba(139,92,246,0.34)"),
        "cobalt": ("#101944", "#21327c", "#4b5ae4", "rgba(99,102,241,0.34)"),
        "royal": ("#14123b", "#2a236b", "#5b4cd6", "rgba(129,140,248,0.34)"),
    }
    c0, c1, c2, glow = palettes[theme]
    return f"""
    .canvas {{ background: linear-gradient(155deg, {c0} 0%, {c1} 44%, {c2} 100%); }}
    .glow-arc.a1 {{ background: radial-gradient(circle, {glow} 0%, rgba(0,0,0,0) 68%); }}
    .glow-arc.a2 {{ background: radial-gradient(circle, rgba(255,255,255,0.16) 0%, rgba(0,0,0,0) 70%); }}
    """


def status_icons_svg(color: str) -> str:
    return f'''<div style="display:flex;align-items:center;gap:5px;">
      <svg width="13" height="10" viewBox="0 0 14 10" fill="{color}"><rect x="0.5" y="6.5" width="2.2" height="3" rx="0.6"/><rect x="3.8" y="4.8" width="2.2" height="4.7" rx="0.6"/><rect x="7.1" y="2.8" width="2.2" height="6.7" rx="0.6"/><rect x="10.4" y="0.8" width="2.2" height="8.7" rx="0.6"/></svg>
      <svg width="13" height="10" viewBox="0 0 14 10" fill="none" stroke="{color}" stroke-width="1.4" stroke-linecap="round"><path d="M1.5 3.5a7.5 7.5 0 0 1 11 0"/><path d="M3.8 6a4.5 4.5 0 0 1 6.4 0"/><circle cx="7" cy="8.6" r="1" fill="{color}" stroke="none"/></svg>
      <div style="display:flex;align-items:center;gap:1px;"><div style="width:18px;height:9px;border:1.2px solid {color};border-radius:2.8px;padding:1.2px;"><div style="width:100%;height:100%;background:{color};border-radius:1.4px;"></div></div><div style="width:1.6px;height:4px;background:{color};border-radius:0 1px 1px 0;"></div></div>
    </div>'''


def qr_svg(size: int = 56) -> str:
    pattern = [
        "111111101010101111111",
        "100000100110001000001",
        "101110101011001011101",
        "101110100101101011101",
        "101110101100101011101",
        "100000101010101000001",
        "111111101010101111111",
        "000000001101000000000",
        "101101110010111010101",
        "010010001101000101010",
        "110110111011101100111",
        "001001001100010011001",
        "101110110110101011010",
        "000000001011010010101",
        "111111100100111011001",
        "100000101110100010110",
        "101110101001101110101",
        "101110100110010001010",
        "101110101101101110011",
        "100000101010010001100",
        "111111101101101011101",
    ]
    rects = []
    for y, row in enumerate(pattern):
        for x, ch in enumerate(row):
            if ch == "1":
                rects.append(f'<rect x="{x}" y="{y}" width="1" height="1" fill="#1e1b4b"/>')
    return f'<svg width="{size}" height="{size}" viewBox="0 0 21 21" style="display:block;">{"".join(rects)}</svg>'


def file_icon_badge(kind: str, wide: bool) -> str:
    box = "40px" if wide else "30px"
    rad = "11px" if wide else "9px"
    fs = "17px" if wide else "13px"
    if kind == "music":
        sym = "♫"
        bg = "rgba(99,102,241,0.14)"
        col = "#4f46e5"
    elif kind == "pdf":
        sym = "📄"
        bg = "rgba(239,68,68,0.12)"
        col = "#dc2626"
    else:
        sym = "🗂"
        bg = "rgba(99,102,241,0.14)"
        col = "#4f46e5"
    return f'<div style="width:{box};height:{box};border-radius:{rad};background:{bg};color:{col};display:flex;align-items:center;justify-content:center;font-size:{fs};font-weight:700;flex-shrink:0;">{sym}</div>'


def connection_card_html(ui: dict, wide: bool) -> str:
    pad = "20px" if wide else "13px"
    rad = "22px" if wide else "18px"
    return f'''
    <div style="background:#ffffff;border-radius:{rad};padding:{pad};border:1px solid rgba(99,102,241,0.13);box-shadow:0 8px 22px rgba(48,42,85,0.06);display:flex;flex-direction:column;gap:{"14px" if wide else "10px"};">
      <div style="display:flex;align-items:center;gap:{"12px" if wide else "10px"};">
        <div style="position:relative;width:{"56px" if wide else "44px"};height:{"56px" if wide else "44px"};display:flex;align-items:center;justify-content:center;flex-shrink:0;">
          <div style="position:absolute;inset:0;border-radius:50%;background:rgba(99,102,241,0.10);"></div>
          <div style="position:relative;width:{"40px" if wide else "32px"};height:{"40px" if wide else "32px"};border-radius:50%;background:rgba(99,102,241,0.16);display:flex;align-items:center;justify-content:center;color:#4f46e5;font-size:{"18px" if wide else "14px"};">📡</div>
        </div>
        <div style="display:flex;flex-direction:column;gap:4px;">
          <div style="display:flex;align-items:center;gap:6px;font-size:{"14px" if wide else "11px"};font-weight:700;color:#1e1b4b;">
            <span style="width:7px;height:7px;border-radius:50%;background:#16a34a;display:inline-block;"></span>
            <span>{ui["online"]}</span>
          </div>
          <div style="display:inline-flex;align-items:center;gap:6px;padding:{"4px 12px" if wide else "3px 10px"};border-radius:99px;background:rgba(99,102,241,0.09);width:fit-content;">
            <span style="font-size:{"12px" if wide else "10px"};color:#4f46e5;">🔑</span>
            <span style="font-size:{"22px" if wide else "16px"};font-weight:800;font-family:ui-monospace,Consolas,monospace;color:#1e1b4b;letter-spacing:0.5px;">826 451</span>
          </div>
        </div>
      </div>

      <div style="background:rgba(99,102,241,0.06);border-radius:11px;padding:{"10px 12px" if wide else "7px 10px"};text-align:center;font-family:ui-monospace,Consolas,monospace;font-size:{"15px" if wide else "11.5px"};font-weight:700;color:#1e1b4b;">
        http://192.168.1.23:8080
      </div>

      <div style="display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:{"9px" if wide else "6px"};">
        <div style="display:flex;align-items:center;justify-content:center;white-space:nowrap;padding:{"9px 4px" if wide else "7px 2px"};border-radius:11px;background:rgba(99,102,241,0.11);color:#4f46e5;font-size:{"11.5px" if wide else "9.2px"};font-weight:700;text-align:center;">📋 {ui["copy"]}</div>
        <div style="display:flex;align-items:center;justify-content:center;white-space:nowrap;padding:{"9px 4px" if wide else "7px 2px"};border-radius:11px;background:rgba(99,102,241,0.11);color:#4f46e5;font-size:{"11.5px" if wide else "9.2px"};font-weight:700;text-align:center;">↻ {ui["port"]}</div>
        <div style="display:flex;align-items:center;justify-content:center;white-space:nowrap;padding:{"9px 4px" if wide else "7px 2px"};border-radius:11px;background:rgba(99,102,241,0.11);color:#4f46e5;font-size:{"11.5px" if wide else "9.2px"};font-weight:700;text-align:center;">▦ {ui["qr"]}</div>
      </div>

      <div style="display:flex;gap:6px;flex-wrap:wrap;">
        <span style="font-size:{"11.5px" if wide else "9px"};color:#5c5878;background:rgba(99,102,241,0.07);padding:4px 9px;border-radius:99px;">☀ {ui["awake"]}</span>
        <span style="font-size:{"11.5px" if wide else "9px"};color:#5c5878;background:rgba(99,102,241,0.07);padding:4px 9px;border-radius:99px;">📁 {ui["folder_tag"]}</span>
      </div>
    </div>'''


def mode_switcher_html(ui: dict, active: str, wide: bool) -> str:
    tabs = [("receive", "↓", ui["receive"]), ("send", "✈", ui["send"])]
    items = []
    for key, ico, label in tabs:
        on = key == active
        bg = "#4f46e5" if on else "#ffffff"
        fg = "#ffffff" if on else "#1e1b4b"
        bdr = "none" if on else "1px solid rgba(99,102,241,0.13)"
        items.append(
            f'<div style="padding:{"11px 0" if wide else "8px 0"};border-radius:13px;background:{bg};color:{fg};border:{bdr};display:flex;align-items:center;justify-content:center;gap:6px;font-size:{"14px" if wide else "11px"};font-weight:700;"><span>{ico}</span><span>{label}</span></div>'
        )
    return f'<div style="display:grid;grid-template-columns:1fr 1fr;gap:8px;">{"".join(items)}</div>'


def workspace_html(mode: str, ui: dict, wide: bool) -> str:
    rad = "22px" if wide else "18px"
    pad = "18px" if wide else "12px"
    if mode == "connect":
        return f'''
        <div style="display:flex;flex-direction:column;gap:{"14px" if wide else "10px"};">
          {mode_switcher_html(ui, "receive", wide)}
          <div style="background:#ffffff;border-radius:{rad};padding:{"34px 20px" if wide else "20px 12px"};border:1px solid rgba(99,102,241,0.13);box-shadow:0 8px 22px rgba(48,42,85,0.05);display:flex;flex-direction:column;align-items:center;gap:{"14px" if wide else "10px"};">
            <div style="width:{"64px" if wide else "48px"};height:{"64px" if wide else "48px"};border-radius:50%;background:rgba(99,102,241,0.10);display:flex;align-items:center;justify-content:center;font-size:{"26px" if wide else "20px"};color:#4f46e5;">📥</div>
            <div style="font-size:{"17px" if wide else "13px"};font-weight:700;color:#1e1b4b;">{ui["waiting"]}</div>
            <div style="display:flex;gap:{"8px" if wide else "5px"};flex-wrap:wrap;justify-content:center;">
              <span style="font-size:{"12px" if wide else "9.2px"};color:#5c5878;background:rgba(99,102,241,0.07);padding:4px 9px;border-radius:99px;">📶 {ui["step_wifi"]}</span>
              <span style="font-size:{"12px" if wide else "9.2px"};color:#5c5878;background:rgba(99,102,241,0.07);padding:4px 9px;border-radius:99px;">🔑 {ui["step_pin"]}</span>
              <span style="font-size:{"12px" if wide else "9.2px"};color:#5c5878;background:rgba(99,102,241,0.07);padding:4px 9px;border-radius:99px;">⬆ {ui["step_drop"]}</span>
            </div>
          </div>
        </div>'''

    if mode == "receive":
        rows = []
        for name, sz, saved_path, kind, is_music in ui["files"]:
            imp = (
                f'<div style="display:inline-flex;align-items:center;gap:4px;margin-top:4px;padding:3px 9px;border-radius:99px;background:rgba(79,70,229,0.12);color:#4f46e5;font-size:{"11.5px" if wide else "8.8px"};font-weight:700;">♫ {ui["import_music"]}</div>'
                if is_music else ""
            )
            rows.append(f'''
            <div style="background:rgba(99,102,241,0.05);border-radius:13px;padding:{"11px" if wide else "8px"};display:flex;align-items:flex-start;gap:9px;">
              {file_icon_badge(kind, wide)}
              <div style="flex:1;min-width:0;">
                <div style="font-size:{"13.5px" if wide else "10.2px"};font-weight:700;color:#1e1b4b;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">{name}</div>
                <div style="display:flex;justify-content:space-between;font-size:{"11px" if wide else "8.5px"};color:#6f6a86;margin-top:2px;"><span>{sz}</span><span>100%</span></div>
                <div style="font-size:{"11px" if wide else "8.2px"};color:#16a34a;margin-top:2px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">✓ {saved_path}</div>
                {imp}
                <div style="height:4px;border-radius:99px;background:#16a34a;margin-top:5px;"></div>
              </div>
            </div>''')
        return f'''
        <div style="display:flex;flex-direction:column;gap:{"14px" if wide else "10px"};">
          {mode_switcher_html(ui, "receive", wide)}
          <div style="background:#ffffff;border-radius:{rad};padding:{pad};border:1px solid rgba(99,102,241,0.13);box-shadow:0 8px 22px rgba(48,42,85,0.05);display:flex;flex-direction:column;gap:{"10px" if wide else "7px"};">
            <div style="display:flex;align-items:center;justify-content:space-between;">
              <div style="font-size:{"16px" if wide else "12px"};font-weight:700;color:#1e1b4b;">📥 {ui["receive_batch"]}</div>
              <span style="font-size:{"11.5px" if wide else "9px"};font-weight:700;color:#16a34a;background:rgba(22,163,74,0.12);padding:3px 9px;border-radius:99px;">{ui["completed"]}</span>
            </div>
            {"".join(rows)}
          </div>
        </div>'''

    # mode == "send"
    tiles = "".join(
        f'<div style="background:#ffffff;border-radius:{"16px" if wide else "13px"};padding:{"16px 8px" if wide else "10px 4px"};border:1px solid rgba(99,102,241,0.14);display:flex;flex-direction:column;align-items:center;gap:5px;"><div style="font-size:{"22px" if wide else "16px"};">{ico}</div><div style="font-size:{"13.5px" if wide else "10px"};font-weight:700;color:#1e1b4b;">{lbl}</div></div>'
        for ico, lbl in [("📄", ui["tile_file"]), ("🖼", ui["tile_media"]), ("♫", ui["tile_music"])]
    )
    qrows = []
    for name, sz, _, kind, _ in ui["files"]:
        qrows.append(f'''
        <div style="background:rgba(99,102,241,0.05);border-radius:11px;padding:{"9px" if wide else "6px 8px"};display:flex;align-items:center;gap:8px;">
          {file_icon_badge(kind, wide)}
          <div style="flex:1;min-width:0;">
            <div style="font-size:{"13px" if wide else "9.8px"};font-weight:600;color:#1e1b4b;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">{name}</div>
            <div style="display:flex;justify-content:space-between;font-size:{"10.5px" if wide else "8px"};color:#6f6a86;margin-top:2px;"><span>{sz}</span><span>0%</span></div>
            <div style="height:3.5px;border-radius:99px;background:rgba(99,102,241,0.16);margin-top:3px;"></div>
          </div>
        </div>''')
    return f'''
    <div style="display:flex;flex-direction:column;gap:{"12px" if wide else "8px"};">
      {mode_switcher_html(ui, "send", wide)}
      <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:{"10px" if wide else "7px"};">{tiles}</div>
      <div style="background:#ffffff;border-radius:{rad};padding:{pad};border:1px solid rgba(99,102,241,0.13);box-shadow:0 8px 22px rgba(48,42,85,0.05);display:flex;flex-direction:column;gap:{"9px" if wide else "6px"};">
        <div style="display:flex;align-items:center;justify-content:space-between;">
          <div style="display:flex;align-items:center;gap:6px;"><span style="font-size:{"15px" if wide else "11.5px"};font-weight:700;color:#1e1b4b;">{ui["queue"]}</span><span style="font-size:{"11px" if wide else "8.5px"};font-weight:700;color:#4f46e5;background:rgba(99,102,241,0.12);padding:2px 7px;border-radius:99px;">3</span></div>
          <span style="font-size:{"13px" if wide else "10px"};font-weight:700;color:#4f46e5;">{ui["edit"]}</span>
        </div>
        {"".join(qrows)}
        <div style="margin-top:2px;padding:{"12px" if wide else "8px"};border-radius:12px;background:#4f46e5;color:#ffffff;font-size:{"14.5px" if wide else "11px"};font-weight:700;text-align:center;">✈ {ui["send_cta"]}</div>
      </div>
    </div>'''


def web_browser_screen_html(device: str, loc: dict) -> str:
    ui = loc["ui"]
    wide = device == "ipad-13"
    compact = device == "iphone-medium"
    cards = "".join(
        f'''<div style="min-width:0;overflow:hidden;padding:{"12px 10px" if wide else "8px 5px"};background:#F5F2FF;border-radius:12px;border:1px solid rgba(102,87,217,0.10);text-align:center;">
          <div style="width:{"40px" if wide else "26px"};height:{"40px" if wide else "26px"};border-radius:9px;background:#E8E4FF;color:#5E4FD4;display:flex;align-items:center;justify-content:center;font-size:{"19px" if wide else "13px"};margin:0 auto 5px;">{"📦" if kind=="zip" else ("📕" if kind=="pdf" else "♫")}</div>
          <div style="font-size:{"11.5px" if wide else "8.2px"};font-weight:600;color:#302A55;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">{name}</div>
          <div style="font-size:{"10px" if wide else "7.5px"};color:#6F6A86;margin-top:2px;">{sz}</div>
        </div>'''
        for name, sz, _, kind, _ in ui["files"]
    )
    sidebar_w = "172px" if wide else "96px"
    body_grid = "grid-template-columns:1fr;" if compact else f"grid-template-columns:{sidebar_w} 1fr;"
    sidebar_pad = "16px" if wide else "10px"
    sidebar_nav = f'''
      <div style="display:flex;flex-direction:{"row" if compact else "column"};gap:{"8px" if compact else "7px"};{"margin-bottom:10px;" if compact else ""}">
        {"<div style='display:flex;align-items:center;gap:6px;margin-right:auto;'><span style='width:22px;height:22px;border-radius:7px;background:linear-gradient(135deg,#7c6ef0,#5445cc);color:#fff;display:inline-flex;align-items:center;justify-content:center;font-size:11px;font-weight:800;'>⇄</span><span style='font-size:12px;font-weight:800;color:#302A55;'>file send</span></div>" if compact else "<div style='display:flex;align-items:center;gap:8px;margin-bottom:14px;'><span style='width:28px;height:28px;border-radius:8px;background:linear-gradient(135deg,#7c6ef0,#5445cc);color:#fff;display:inline-flex;align-items:center;justify-content:center;font-size:14px;font-weight:800;'>⇄</span><span style='font-size:" + ("18px" if wide else "12.5px") + ";font-weight:800;color:#302A55;'>file send</span></div>"}
        <div style="padding:{"10px 14px" if wide else "6px 9px"};border-radius:10px;background:#6657D9;color:#fff;font-size:{"13.5px" if wide else "9.5px"};font-weight:700;">↗ {ui["web_send"]}</div>
        <div style="padding:{"10px 14px" if wide else "6px 9px"};border-radius:10px;color:#4a436e;font-size:{"13.5px" if wide else "9.5px"};font-weight:600;">↙ {ui["web_receive"]}</div>
        <div style="padding:{"10px 14px" if wide else "6px 9px"};border-radius:10px;color:#4a436e;font-size:{"13.5px" if wide else "9.5px"};font-weight:600;{"display:none;" if compact else ""}">⚙ {ui["web_settings"]}</div>
      </div>'''

    return f'''
    <div style="flex:1;padding:{"18px 26px" if wide else ("10px 12px" if device=="iphone-duo" else "12px")};display:flex;flex-direction:column;gap:{"14px" if wide else "10px"};background:#F6F4FF;">
      <div style="background:#e9e4fa;border-radius:12px;padding:{"8px 14px" if wide else "6px 10px"};display:flex;align-items:center;gap:8px;flex-shrink:0;">
        <span style="width:9px;height:9px;border-radius:50%;background:#f87171;"></span>
        <span style="width:9px;height:9px;border-radius:50%;background:#fbbf24;"></span>
        <span style="width:9px;height:9px;border-radius:50%;background:#34d399;"></span>
        <div style="flex:1;background:#ffffff;border-radius:8px;padding:4px 10px;font-family:ui-monospace,Consolas,monospace;font-size:{"12px" if wide else "9.5px"};font-weight:700;color:#4a436e;text-align:center;">http://192.168.1.23:8080</div>
      </div>

      <div style="flex:1;background:transparent;display:grid;{body_grid}gap:{"22px" if wide else "10px"};align-items:start;">
        <div style="padding:{sidebar_pad};">{sidebar_nav}</div>
        <div style="display:flex;flex-direction:column;gap:{"14px" if wide else "9px"};min-width:0;">
          <div style="display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:{"12px" if wide else "8px"};max-width:{"320px" if wide else "100%"};">
            <div style="min-width:0;background:#ffffff;border-radius:14px;padding:{"16px 10px" if wide else "10px 6px"};border:1px solid rgba(102,87,217,0.14);text-align:center;">
              <div style="font-size:{"22px" if wide else "15px"};">📄</div>
              <div style="font-size:{"13px" if wide else "10px"};font-weight:700;color:#302A55;margin-top:4px;">{ui["tile_file"]}</div>
            </div>
            <div style="min-width:0;background:#ffffff;border-radius:14px;padding:{"16px 10px" if wide else "10px 6px"};border:1px solid rgba(102,87,217,0.14);text-align:center;">
              <div style="font-size:{"22px" if wide else "15px"};">📁</div>
              <div style="font-size:{"13px" if wide else "10px"};font-weight:700;color:#302A55;margin-top:4px;">{ui["web_folder"]}</div>
            </div>
          </div>

          <div style="min-width:0;overflow:hidden;background:#FBFAFF;border:2px dashed #c7bef4;border-radius:16px;padding:{"18px" if wide else "11px"};display:flex;flex-direction:column;gap:{"10px" if wide else "7px"};">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <span style="font-size:{"13px" if wide else "9.8px"};font-weight:700;color:#302A55;">{ui["web_summary"]}</span>
              <span style="font-size:{"12px" if wide else "9px"};font-weight:700;color:#5E4FD4;background:#EEEAFE;padding:4px 10px;border-radius:8px;">{ui["edit"]}</span>
            </div>
            <div style="font-size:{"12px" if wide else "9px"};color:#6F6A86;">☁ {ui["web_drop"]}</div>
            <div style="display:grid;grid-template-columns:repeat(3,minmax(0,1fr));gap:{"10px" if wide else "6px"};">{cards}</div>
          </div>

          <div style="padding:{"13px 22px" if wide else "9px 14px"};border-radius:12px;background:#6657D9;color:#ffffff;font-size:{"14px" if wide else "10.5px"};font-weight:700;width:{"fit-content" if wide else "100%"};text-align:center;box-shadow:0 8px 18px rgba(102,87,217,0.25);">
            ✈ {ui["web_cta"]}
          </div>
        </div>
      </div>
    </div>'''


def build_inner_html(device: str, mode: str, loc: dict) -> str:
    if mode == "web":
        return web_browser_screen_html(device, loc)
    ui = loc["ui"]
    wide = device == "ipad-13"
    nav = f'''
    <div style="padding:{"6px 26px 4px" if wide else "4px 16px 2px"};display:flex;align-items:center;justify-content:space-between;flex-shrink:0;">
      <div style="font-size:{"17px" if wide else "13px"};font-weight:800;color:#1e1b4b;">{loc["nav_title"]}</div>
      <div style="width:26px;height:26px;border-radius:50%;background:rgba(99,102,241,0.10);color:#4f46e5;display:flex;align-items:center;justify-content:center;font-size:13px;font-weight:700;">•••</div>
    </div>'''

    if wide:
        body = f'''
        <div style="flex:1;padding:14px 26px 24px;display:grid;grid-template-columns:335px 1fr;gap:22px;align-items:start;">
          {connection_card_html(ui, wide=True)}
          {workspace_html(mode, ui, wide=True)}
        </div>'''
    elif mode in ("receive", "send"):
        # Focus straight on the task card + switcher while keeping compact connection header strip
        compact_conn = f'''
        <div style="background:#ffffff;border-radius:14px;padding:8px 11px;border:1px solid rgba(99,102,241,0.13);display:flex;align-items:center;gap:8px;">
          <span style="font-size:15px;">📡</span>
          <div style="flex:1;min-width:0;font-family:ui-monospace,Consolas,monospace;font-size:10px;font-weight:700;color:#1e1b4b;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">http://192.168.1.23:8080</div>
          <span style="font-size:10.5px;font-weight:800;font-family:ui-monospace,Consolas,monospace;color:#4f46e5;background:rgba(99,102,241,0.10);padding:2px 7px;border-radius:99px;">826 451</span>
        </div>'''
        body = f'''
        <div style="flex:1;padding:8px 13px 14px;display:flex;flex-direction:column;gap:9px;overflow:hidden;">
          {compact_conn}
          {workspace_html(mode, ui, wide=False)}
        </div>'''
    else:
        body = f'''
        <div style="flex:1;padding:8px 13px 14px;display:flex;flex-direction:column;gap:10px;overflow:hidden;">
          {connection_card_html(ui, wide=False)}
          {workspace_html(mode, ui, wide=False)}
        </div>'''

    return f'<div style="flex:1;display:flex;flex-direction:column;overflow:hidden;">{nav}{body}</div>'


def build_device_shell(device: str, mode: str, inner_html: str, loc: dict) -> str:
    screen_bg = "#F6F4FF"
    status_color = "#1e1b4b"
    indicator_bg = "rgba(30,27,75,0.28)"

    if device == "iphone-medium":
        return f'''
        <div style="width:318px;height:680px;border-radius:46px;padding:8px;background:linear-gradient(145deg,#3c424d 0%,#1d2026 48%,#2e333c 100%);box-shadow:0 24px 54px rgba(0,0,0,0.62),0 0 0 1px rgba(255,255,255,0.16) inset;">
          <div style="position:relative;width:100%;height:100%;border-radius:38px;overflow:hidden;display:flex;flex-direction:column;background:{screen_bg};color:{status_color};">
            <div style="position:absolute;top:9px;left:50%;transform:translateX(-50%);width:82px;height:22px;border-radius:11px;background:#060709;z-index:30;"></div>
            <div style="height:34px;padding:9px 20px 0;display:flex;align-items:center;justify-content:space-between;font-size:10.5px;font-weight:700;color:{status_color};flex-shrink:0;">
              <span>9:41</span>{status_icons_svg(status_color)}
            </div>
            {inner_html}
            <div style="position:absolute;bottom:5px;left:50%;transform:translateX(-50%);width:96px;height:3.2px;border-radius:2px;background:{indicator_bg};"></div>
          </div>
        </div>'''

    if device == "iphone-duo":
        right_rail = f'''
        <div style="width:52px;height:100%;display:flex;flex-direction:column;align-items:center;justify-content:space-between;padding:16px 6px 14px 2px;flex-shrink:0;">
          <div style="display:flex;flex-direction:column;align-items:center;gap:9px;">
            <span style="font-size:10px;font-weight:700;color:#1e1b4b;">9:41</span>
            <svg width="24" height="24" viewBox="0 0 28 28">
              <circle cx="14" cy="14" r="10.5" fill="none" stroke="rgba(30,27,75,0.15)" stroke-width="2.4"/>
              <path d="M5.5 14a8.5 8.5 0 0 1 17 0" fill="none" stroke="#16a34a" stroke-width="2.4" stroke-linecap="round"/>
              <circle cx="14" cy="15" r="2.2" fill="#1e1b4b"/>
            </svg>
          </div>
          <div style="width:32px;height:32px;border-radius:50%;background:rgba(255,255,255,0.85);border:0.5px solid rgba(99,102,241,0.18);display:flex;align-items:center;justify-content:center;font-size:12px;color:#4f46e5;">•••</div>
        </div>'''
        return f'''
        <div style="width:396px;height:512px;border-radius:30px;padding:7px;background:linear-gradient(145deg,#3c424d 0%,#1a1d22 48%,#2b3038 100%);box-shadow:0 22px 48px rgba(0,0,0,0.62),0 0 0 1px rgba(255,255,255,0.16) inset;">
          <div style="position:relative;width:100%;height:100%;border-radius:24px;overflow:hidden;display:flex;flex-direction:row;background:{screen_bg};color:{status_color};">
            <div style="position:relative;flex:1;height:100%;display:flex;flex-direction:column;overflow:hidden;">
              <div style="height:8px;flex-shrink:0;"></div>
              {inner_html}
            </div>
            {right_rail}
          </div>
        </div>'''

    return f'''
    <div style="width:868px;height:1098px;border-radius:36px;padding:12px;background:linear-gradient(145deg,#3e4450 0%,#1a1d24 48%,#2b303a 100%);box-shadow:0 32px 72px rgba(0,0,0,0.65),0 0 0 1.5px rgba(255,255,255,0.18) inset;">
      <div style="position:relative;width:100%;height:100%;border-radius:26px;overflow:hidden;display:flex;flex-direction:column;background:{screen_bg};color:{status_color};">
        <div style="height:34px;padding:10px 24px 0;display:flex;align-items:center;justify-content:space-between;font-size:12px;font-weight:700;color:{status_color};flex-shrink:0;">
          <span>9:41  {loc["status_brand"]}</span>{status_icons_svg(status_color)}
        </div>
        {inner_html}
        <div style="position:absolute;bottom:7px;left:50%;transform:translateX(-50%);width:220px;height:4.5px;border-radius:3px;background:{indicator_bg};"></div>
      </div>
    </div>'''


def poster_html(locale_code: str, device: str, poster_idx: int) -> str:
    spec = DEVICES[device]
    vw, vh = spec["vw"], spec["vh"]
    ps = POSTER_SPECS[poster_idx]
    loc = LOCALE_CONTENT[locale_code]
    copy_info = loc["posters"][poster_idx]
    inner = build_inner_html(device, ps["mode"], loc)
    bezel = build_device_shell(device, ps["mode"], inner, loc)
    is_latin = locale_code == "en-US"

    if device == "ipad-13":
        copy_pad = "44px 42px 24px"
        eyebrow_fs = "21px"
        head_fs = "52px" if is_latin else "58px"
        sub_fs = "22px" if is_latin else "24px"
        arc_size = 900
    elif device == "iphone-duo":
        copy_pad = "18px 18px 8px"
        eyebrow_fs = "10.5px"
        head_fs = "24px" if is_latin else "27px"
        sub_fs = "10.5px" if is_latin else "11.5px"
        arc_size = 480
    else:
        copy_pad = "24px 16px 12px"
        eyebrow_fs = "10.5px"
        head_fs = "23px" if is_latin else "27px"
        sub_fs = "10.5px" if is_latin else "11.5px"
        arc_size = 500

    return f"""<!DOCTYPE html><html><head><meta charset="utf-8"><style>
    * {{ box-sizing: border-box; margin: 0; padding: 0; }}
    html, body {{
      width: {vw}px; height: {vh}px; overflow: hidden;
      font-family: {loc["font_stack"]};
      -webkit-font-smoothing: antialiased;
    }}
    .canvas {{
      position: relative; width: {vw}px; height: {vh}px;
      display: flex; flex-direction: column; align-items: center; overflow: hidden;
    }}
    .glow-arc {{ position: absolute; border-radius: 50%; pointer-events: none; }}
    .glow-arc.a1 {{ width: {arc_size}px; height: {arc_size}px; top: 18%; right: -{int(arc_size*0.36)}px; }}
    .glow-arc.a2 {{ width: {int(arc_size*0.88)}px; height: {int(arc_size*0.88)}px; bottom: -{int(arc_size*0.24)}px; left: -{int(arc_size*0.32)}px; }}
    {canvas_backdrop_css(ps["theme"])}
    .copy {{ position: relative; z-index: 5; width: 100%; padding: {copy_pad}; text-align: center; }}
    .eyebrow {{ display:inline-flex;align-items:center;gap:10px;font-size:{eyebrow_fs};font-weight:600;letter-spacing:1.8px;color:rgba(255,255,255,0.78);margin-bottom:7px; }}
    .eyebrow .line {{ display:inline-block;width:{"30px" if device=="ipad-13" else "16px"};height:1px;background:rgba(255,255,255,0.35); }}
    .headline {{ font-size:{head_fs};font-weight:800;letter-spacing:-0.4px;line-height:1.18;color:#fff;text-shadow:0 4px 16px rgba(0,0,0,0.35);margin-bottom:7px; }}
    .subhead {{ font-size:{sub_fs};font-weight:500;color:rgba(255,255,255,0.82);letter-spacing:0.3px; }}
    .device-wrap {{ position:relative;z-index:5;flex:1;width:100%;display:flex;justify-content:center;align-items:flex-start;padding-top:{"6px" if device!="iphone-duo" else "4px"}; }}
    </style></head><body>
    <div class="canvas">
      <div class="glow-arc a1"></div>
      <div class="glow-arc a2"></div>
      <div class="copy">
        <div class="eyebrow"><span class="line"></span>{loc["brand"]}<span class="line"></span></div>
        <div class="headline">{copy_info["title"]}</div>
        <div class="subhead">{copy_info["subhead"]}</div>
      </div>
      <div class="device-wrap">{bezel}</div>
    </div>
    </body></html>"""


def verify_png_rgb(path: Path, expected_w: int, expected_h: int):
    data = path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    w, h, depth, color = struct.unpack(">IIBB", data[16:26])
    assert (w, h, depth, color) == (expected_w, expected_h, 8, 2), f"{path.name}: {(w, h, depth, color)}"
    assert b"tRNS" not in data, f"{path.name} contains tRNS"


def render_one(browser: str, locale_code: str, device: str, poster_idx: int, work_dir: Path) -> Path:
    spec = DEVICES[device]
    slug = POSTER_SPECS[poster_idx]["slug"]
    out_dir = OUT_DIR / locale_code / device
    out_dir.mkdir(parents=True, exist_ok=True)
    html_file = work_dir / f"{locale_code}-{device}-{slug}.html"
    raw_png = work_dir / f"{locale_code}-{device}-{slug}.raw.png"
    out_png = out_dir / f"{slug}.png"

    html_file.write_text(poster_html(locale_code, device, poster_idx), encoding="utf-8")
    with tempfile.TemporaryDirectory() as profile_dir:
        subprocess.run(
            [
                browser,
                "--headless=new",
                "--disable-gpu",
                "--hide-scrollbars",
                f"--user-data-dir={profile_dir}",
                f"--window-size={spec['vw']},{spec['vh']}",
                f"--force-device-scale-factor={spec['scale']}",
                f"--screenshot={raw_png}",
                html_file.as_uri(),
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

    im = Image.open(raw_png).convert("RGB")
    if im.size != (spec["width"], spec["height"]):
        im = im.resize((spec["width"], spec["height"]), Image.Resampling.LANCZOS)
    im.save(out_png, format="PNG", optimize=True, compress_level=9)
    verify_png_rgb(out_png, spec["width"], spec["height"])
    return out_png


def main():
    browser = find_browser()
    manifest = []
    with tempfile.TemporaryDirectory() as tmp:
        work_dir = Path(tmp)
        for locale_code in ("zh-Hans", "zh-Hant", "en-US"):
            loc = LOCALE_CONTENT[locale_code]
            locale_rows = []
            for device in ("iphone-medium", "iphone-duo", "ipad-13"):
                spec = DEVICES[device]
                device_paths = []
                for idx, ps in enumerate(POSTER_SPECS):
                    out_png = render_one(browser, locale_code, device, idx, work_dir)
                    device_paths.append(out_png)
                    sha = hashlib.sha256(out_png.read_bytes()).hexdigest()
                    manifest.append({
                        "locale": locale_code,
                        "file": f"{locale_code}/{device}/{ps['slug']}.png",
                        "width": spec["width"],
                        "height": spec["height"],
                        "title": loc["posters"][idx]["title"],
                        "sha256": sha,
                    })
                    print(f"Rendered {locale_code}/{device}/{ps['slug']}.png ({spec['width']}x{spec['height']})")
                locale_rows.append(device_paths)

            if ARTIFACT_DIR.exists():
                pad = 16
                target_h = 540
                row_imgs = []
                for paths in locale_rows:
                    thumbs = []
                    for p in paths:
                        im = Image.open(p).convert("RGB")
                        thumbs.append(im.resize((int(im.width * (target_h / im.height)), target_h), Image.Resampling.LANCZOS))
                    rw = sum(t.width for t in thumbs) + pad * 5
                    row_img = Image.new("RGB", (rw, target_h + pad * 2), (10, 14, 20))
                    x = pad
                    for t in thumbs:
                        row_img.paste(t, (x, pad))
                        x += t.width + pad
                    row_imgs.append(row_img)
                max_w = max(r.width for r in row_imgs)
                total_h = sum(r.height for r in row_imgs)
                grid = Image.new("RGB", (max_w, total_h), (10, 14, 20))
                y = 0
                for r in row_imgs:
                    grid.paste(r, ((max_w - r.width) // 2, y))
                    y += r.height
                grid.save(ARTIFACT_DIR / f"preview-filesend-{locale_code}.png", format="PNG")

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    (OUT_DIR / "文件验收清单.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote manifest with {len(manifest)} entries.")


if __name__ == "__main__":
    main()
