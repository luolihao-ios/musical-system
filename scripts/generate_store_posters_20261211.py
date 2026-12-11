"""生成爱乐之城 0.2.4 版（2026-12-11）四语言 × 三设备共 48 张 App Store 宣传图（采用真实本地化热门歌曲与真实高清专辑封面）及订阅审核截图。"""
import base64
import hashlib
import json
import struct
import subprocess
import tempfile
import urllib.parse
import urllib.request
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "marketing" / "app-store-2026-12-11"
COVERS_DIR = OUT_DIR / "sources" / "covers"
ARTIFACT_DIR = Path(r"C:\Users\Administrator\.gemini\antigravity\brain\64bb20fc-c8ac-4310-b8f4-edbfe55dff0b")
EDGE = r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"

DEVICES = {
    "iphone-medium": {"vw": 402, "vh": 874, "scale": 3, "width": 1206, "height": 2622},
    "iphone-duo": {"vw": 466, "vh": 678, "scale": 3, "width": 1398, "height": 2034},
    "ipad-13": {"vw": 1032, "vh": 1376, "scale": 2, "width": 2064, "height": 2752},
}

POSTER_SPECS = [
    {"slug": "01-aiyue-20261211-vinyl", "theme": "peach"},
    {"slug": "02-aiyue-20261211-discovery", "theme": "teal"},
    {"slug": "03-aiyue-20261211-sources", "theme": "emerald"},
    {"slug": "04-aiyue-20261211-equalizer", "theme": "indigo"},
]

# 各语言真实热门歌曲查询清单（通过苹果官方 iTunes Search API 获取真实高清 600x600 封面与官方歌名/歌手名）
REAL_TRACK_QUERIES = {
    "zh-Hans": {
        "country": "HK",
        "tracks": [
            {"key": "vinyl", "term": "晴天 周杰伦", "fallback_title": "晴天", "fallback_artist": "周杰伦", "lyric": "从前从前 有个人爱你很久"},
            {"key": "hero", "term": "遇见 孙燕姿", "fallback_title": "遇见", "fallback_artist": "孙燕姿", "lyric": "听见冬天的离开 我在某年某月醒过来"},
            {"key": "r1", "term": "江南 林俊杰", "fallback_title": "江南", "fallback_artist": "林俊杰"},
            {"key": "r2", "term": "十年 陈奕迅", "fallback_title": "十年", "fallback_artist": "陈奕迅"},
            {"key": "r3", "term": "光年之外 邓紫棋", "fallback_title": "光年之外", "fallback_artist": "G.E.M. 邓紫棋"},
            {"key": "r4", "term": "消愁 毛不易", "fallback_title": "消愁", "fallback_artist": "毛不易"},
            {"key": "r5", "term": "突然好想你 五月天", "fallback_title": "突然好想你", "fallback_artist": "五月天"},
            {"key": "r6", "term": "勇气 梁静茹", "fallback_title": "勇气", "fallback_artist": "梁静茹"},
        ],
    },
    "zh-Hant": {
        "country": "TW",
        "tracks": [
            {"key": "vinyl", "term": "七里香 周杰倫", "fallback_title": "七里香", "fallback_artist": "周杰倫", "lyric": "窗外的麻雀 在電線桿上多嘴"},
            {"key": "hero", "term": "富士山下 陳奕迅", "fallback_title": "富士山下", "fallback_artist": "陳奕迅", "lyric": "誰能憑愛意要富士山私有"},
            {"key": "r1", "term": "天黑黑 孫燕姿", "fallback_title": "天黑黑", "fallback_artist": "孫燕姿"},
            {"key": "r2", "term": "修煉愛情 林俊傑", "fallback_title": "修煉愛情", "fallback_artist": "林俊傑"},
            {"key": "r3", "term": "倔強 五月天", "fallback_title": "倔強", "fallback_artist": "五月天"},
            {"key": "r4", "term": "泡沫 鄧紫棋", "fallback_title": "泡沫", "fallback_artist": "G.E.M. 鄧紫棋"},
            {"key": "r5", "term": "紅豆 王菲", "fallback_title": "紅豆", "fallback_artist": "王菲"},
            {"key": "r6", "term": "吻別 張學友", "fallback_title": "吻別", "fallback_artist": "張學友"},
        ],
    },
    "en-US": {
        "country": "US",
        "tracks": [
            {"key": "vinyl", "term": "Cruel Summer Taylor Swift", "fallback_title": "Cruel Summer", "fallback_artist": "Taylor Swift", "lyric": "Fever dream high in the quiet of the night"},
            {"key": "hero", "term": "Blinding Lights The Weeknd", "fallback_title": "Blinding Lights", "fallback_artist": "The Weeknd", "lyric": "I said, ooh, I'm blinded by the lights"},
            {"key": "r1", "term": "Viva La Vida Coldplay", "fallback_title": "Viva La Vida", "fallback_artist": "Coldplay"},
            {"key": "r2", "term": "Rolling in the Deep Adele", "fallback_title": "Rolling in the Deep", "fallback_artist": "Adele"},
            {"key": "r3", "term": "Shape of You Ed Sheeran", "fallback_title": "Shape of You", "fallback_artist": "Ed Sheeran"},
            {"key": "r4", "term": "BIRDS OF A FEATHER Billie Eilish", "fallback_title": "BIRDS OF A FEATHER", "fallback_artist": "Billie Eilish"},
            {"key": "r5", "term": "Levitating Dua Lipa", "fallback_title": "Levitating", "fallback_artist": "Dua Lipa"},
            {"key": "r6", "term": "Just the Way You Are Bruno Mars", "fallback_title": "Just the Way You Are", "fallback_artist": "Bruno Mars"},
        ],
    },
    "fr-FR": {
        "country": "FR",
        "tracks": [
            {"key": "vinyl", "term": "Derniere danse Indila", "fallback_title": "Dernière danse", "fallback_artist": "Indila", "lyric": "Je remue le ciel, le jour, la nuit"},
            {"key": "hero", "term": "Alors on danse Stromae", "fallback_title": "Alors on danse", "fallback_artist": "Stromae", "lyric": "Et là tu te dis que c'est fini car pire que ça ce serait la mort"},
            {"key": "r1", "term": "Bruxelles je t'aime Angele", "fallback_title": "Bruxelles je t'aime", "fallback_artist": "Angèle"},
            {"key": "r2", "term": "Je veux Zaz", "fallback_title": "Je veux", "fallback_artist": "Zaz"},
            {"key": "r3", "term": "Get Lucky Daft Punk", "fallback_title": "Get Lucky", "fallback_artist": "Daft Punk"},
            {"key": "r4", "term": "Avant toi Vitaa Slimane", "fallback_title": "Avant toi", "fallback_artist": "Vitaa & Slimane"},
            {"key": "r5", "term": "Avenir Louane", "fallback_title": "Avenir", "fallback_artist": "Louane"},
            {"key": "r6", "term": "Yellow Coldplay", "fallback_title": "Yellow", "fallback_artist": "Coldplay"},
        ],
    },
}

LOCALE_UI = {
    "zh-Hans": {
        "brand": "爱乐之城",
        "font": '"Microsoft YaHei UI", "PingFang SC", "Segoe UI", sans-serif',
        "tabs": ["首页", "音乐库", "搜索", "源", "我的"],
        "posters": [
            {"title": "封面取色彩胶，沉浸黑胶体验", "subhead": "动态渐变彩胶 · 拟物金属唱臂 · 切歌抬臂动效"},
            {"title": "焕新发现首页，好歌越听越懂你", "subhead": "热门榜单 · 曲风分类 · 全球实时电台"},
            {"title": "多源云曲库，NAS 网盘直连", "subhead": "Navidrome · 飞牛 · 群晖 · AList · 坚果云 · Apple Music"},
            {"title": "10 段均衡器，双语歌词随行", "subhead": "7 套震撼音效预设 · 0.5x–2.0x 变速 · 同步歌词"},
        ],
        "player": {"song": "歌曲", "lyrics": "歌词"},
        "home": {
            "greeting": "晚上好",
            "subtitle": "为你推荐好音乐",
            "pills": ["华语流行", "经典粤语", "独立民谣", "治愈轻音乐", "爵士微醺"],
            "featured": "今日推荐",
            "play": "播放",
            "shortcuts": ["热门榜单", "场景歌单", "曲风分类", "实时电台"],
            "discover": "继续发现",
            "play_all": "播放全部",
            "chart_title": "热门榜单",
            "chart_card": "华语热歌榜",
        },
        "sources": {
            "nav": "音乐源管理",
            "sec_nas": "NAS 与音乐服务器",
            "sec_cloud": "网盘与 WebDAV",
            "sec_stream": "官方流媒体曲库",
            "connected": "已连接",
            "idle": "未启用",
            "nas": [("Navidrome", True), ("Subsonic", False), ("Airsonic", False), ("Jellyfin", True), ("Emby", False), ("飞牛", True), ("群晖", False), ("极空间", False), ("绿联 NAS", False)],
            "cloud": [("AList", True), ("坚果云", True), ("123 云盘", False), ("PikPak", False), ("Nextcloud", False), ("通用 WebDAV", False)],
            "stream": [("Apple Music", True)],
        },
        "eq": {
            "nav": "均衡器与音效",
            "enable": "开启 10 段均衡器",
            "presets_title": "音效预设",
            "presets": ["原声", "流行", "摇滚", "人声", "重低音", "古典", "爵士"],
            "active_preset": "摇滚",
            "active_desc": "炸裂 V 型冲击 · 宽声场电吉他",
            "speed_title": "播放倍速（变速不变调）",
            "lyrics_title": "同步歌词",
        },
    },
    "zh-Hant": {
        "brand": "愛樂之城",
        "font": '"Microsoft JhengHei UI", "PingFang TC", "Microsoft YaHei UI", sans-serif',
        "tabs": ["首頁", "音樂庫", "搜尋", "來源", "我的"],
        "posters": [
            {"title": "封面取色彩膠，沉浸黑膠體驗", "subhead": "動態漸層彩膠 · 擬物金屬唱臂 · 切歌抬臂動效"},
            {"title": "煥新探索首頁，好歌越聽越懂你", "subhead": "熱門榜單 · 曲風分類 · 全球即時電台"},
            {"title": "多源雲端曲庫，NAS 網盤直連", "subhead": "Navidrome · 群暉 · 飛牛 · AList · 堅果雲 · Apple Music"},
            {"title": "10 段等化器，雙語歌詞隨行", "subhead": "7 套震撼音效預設 · 0.5x–2.0x 變速 · 同步歌詞"},
        ],
        "player": {"song": "歌曲", "lyrics": "歌詞"},
        "home": {
            "greeting": "晚上好",
            "subtitle": "為你推薦好音樂",
            "pills": ["華語流行", "經典粵語", "獨立民謠", "治癒輕音樂", "爵士微醺"],
            "featured": "今日推薦",
            "play": "播放",
            "shortcuts": ["熱門榜單", "場景歌單", "曲風分類", "即時電台"],
            "discover": "繼續探索",
            "play_all": "播放全部",
            "chart_title": "熱門榜單",
            "chart_card": "華語熱歌榜",
        },
        "sources": {
            "nav": "音樂源管理",
            "sec_nas": "NAS 與音樂伺服器",
            "sec_cloud": "雲端硬碟與 WebDAV",
            "sec_stream": "官方串流曲庫",
            "connected": "已連線",
            "idle": "未啟用",
            "nas": [("Navidrome", True), ("Subsonic", False), ("Airsonic", False), ("Jellyfin", True), ("Emby", False), ("飛牛", True), ("群暉", False), ("極空間", False), ("綠聯 NAS", False)],
            "cloud": [("AList", True), ("堅果雲", True), ("123 雲盤", False), ("PikPak", False), ("Nextcloud", False), ("通用 WebDAV", False)],
            "stream": [("Apple Music", True)],
        },
        "eq": {
            "nav": "等化器與音效",
            "enable": "開啟 10 段等化器",
            "presets_title": "音效預設",
            "presets": ["原聲", "流行", "搖滾", "人聲", "重低音", "古典", "爵士"],
            "active_preset": "搖滾",
            "active_desc": "爆發 V 型衝擊 · 寬聲場電吉他",
            "speed_title": "播放倍速（變速不變調）",
            "lyrics_title": "同步歌詞",
        },
    },
    "en-US": {
        "brand": "La La Land",
        "font": '"Segoe UI", -apple-system, BlinkMacSystemFont, sans-serif',
        "tabs": ["Home", "Library", "Search", "Sources", "Me"],
        "posters": [
            {"title": "Cover-Tinted Vinyl, Alive in Motion", "subhead": "Dynamic Translucent Disc · Curved Tonearm · Smooth Spin"},
            {"title": "Curated Discovery & Live Global Radio", "subhead": "Personalized Picks · Genre Shelves · Endless Playback"},
            {"title": "All Your NAS & Cloud Libraries Unified", "subhead": "Navidrome · Synology · AList · WebDAV · Apple Music"},
            {"title": "Pro 10-Band EQ & Synced Lyrics", "subhead": "7 Studio Presets · 0.5x–2.0x Speed · Bilingual Lyrics"},
        ],
        "player": {"song": "Song", "lyrics": "Lyrics"},
        "home": {
            "greeting": "Good Evening",
            "subtitle": "Recommended for You",
            "pills": ["Pop", "Indie Folk", "Acoustic", "Jazz", "Lo-Fi Chill"],
            "featured": "Today's Pick",
            "play": "Play",
            "shortcuts": ["Top Charts", "Mood Mixes", "Genres", "Live Radio"],
            "discover": "Keep Discovering",
            "play_all": "Play All",
            "chart_title": "Top Charts",
            "chart_card": "Global Hits",
        },
        "sources": {
            "nav": "Music Sources",
            "sec_nas": "NAS & Music Servers",
            "sec_cloud": "Cloud Drives & WebDAV",
            "sec_stream": "Official Streaming",
            "connected": "Connected",
            "idle": "Inactive",
            "nas": [("Navidrome", True), ("Subsonic", False), ("Airsonic", False), ("Jellyfin", True), ("Emby", False), ("fnOS", True), ("Synology", False), ("ZSpace", False), ("UGREEN", False)],
            "cloud": [("AList", True), ("Nutstore", True), ("123Pan", False), ("PikPak", False), ("Nextcloud", False), ("WebDAV", False)],
            "stream": [("Apple Music", True)],
        },
        "eq": {
            "nav": "Equalizer & Sound",
            "enable": "Enable 10-Band EQ",
            "presets_title": "Sound Presets",
            "presets": ["Flat", "Pop", "Rock", "Vocal", "Bass", "Classical", "Jazz"],
            "active_preset": "Rock",
            "active_desc": "Bold V-Curve Punch · Wide Stereo Stage",
            "speed_title": "Playback Speed (Pitch Preserved)",
            "lyrics_title": "Synced Lyrics",
        },
    },
    "fr-FR": {
        "brand": "La La Land",
        "font": '"Segoe UI", -apple-system, BlinkMacSystemFont, sans-serif',
        "tabs": ["Accueil", "Musique", "Recherche", "Sources", "Profil"],
        "posters": [
            {"title": "Vinyle Teinté par Vos Pochettes", "subhead": "Disque Translucide · Bras Métallique · Rotation Fluide"},
            {"title": "Découverte Sur Mesure & Radios Live", "subhead": "Sélection du Jour · Genres · Lecture Continue"},
            {"title": "Vos Serveurs NAS & Clouds Réunis", "subhead": "Navidrome · Synology · Jellyfin · Nextcloud · Apple Music"},
            {"title": "Égaliseur 10 Bandes & Paroles Live", "subhead": "7 Préréglages Studio · Vitesse 0.5x–2.0x · Paroles"},
        ],
        "player": {"song": "Titre", "lyrics": "Paroles"},
        "home": {
            "greeting": "Bonsoir",
            "subtitle": "Sélection pour vous",
            "pills": ["Pop", "Chanson", "Électro", "Jazz", "Détente"],
            "featured": "Sélection du jour",
            "play": "Lire",
            "shortcuts": ["Classements", "Ambiances", "Genres", "Radios Live"],
            "discover": "À découvrir",
            "play_all": "Tout lire",
            "chart_title": "Classements",
            "chart_card": "Top Francophone",
        },
        "sources": {
            "nav": "Sources musicales",
            "sec_nas": "Serveurs NAS et musique",
            "sec_cloud": "Cloud et WebDAV",
            "sec_stream": "Streaming officiel",
            "connected": "Connecté",
            "idle": "Inactif",
            "nas": [("Navidrome", True), ("Subsonic", False), ("Airsonic", False), ("Jellyfin", True), ("Emby", False), ("fnOS", True), ("Synology", False), ("ZSpace", False), ("UGREEN", False)],
            "cloud": [("AList", True), ("Nutstore", True), ("123Pan", False), ("PikPak", False), ("Nextcloud", False), ("WebDAV", False)],
            "stream": [("Apple Music", True)],
        },
        "eq": {
            "nav": "Égaliseur et son",
            "enable": "Activer l'égaliseur 10 bandes",
            "presets_title": "Préréglages audio",
            "presets": ["Neutre", "Pop", "Rock", "Voix", "Basses", "Classique", "Jazz"],
            "active_preset": "Rock",
            "active_desc": "Impact V-Curve · Scène Stéréo Large",
            "speed_title": "Vitesse de lecture",
            "lyrics_title": "Paroles synchronisées",
        },
    },
}


def fetch_itunes_track(term: str, country: str, cache_key: str, fallback_title: str, fallback_artist: str) -> dict:
    COVERS_DIR.mkdir(parents=True, exist_ok=True)
    meta_path = COVERS_DIR / f"{cache_key}.json"
    img_path = COVERS_DIR / f"{cache_key}.jpg"

    if meta_path.exists() and img_path.exists() and img_path.stat().st_size > 4000:
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        meta["img_path"] = img_path
        return meta

    params = urllib.parse.urlencode({
        "term": term,
        "country": country,
        "media": "music",
        "entity": "song",
        "limit": "5",
    })
    url = f"https://itunes.apple.com/search?{params}"
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 AiYueStoreAssets/1.0"})
    title, artist, art_url = fallback_title, fallback_artist, None
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
        for item in payload.get("results", []):
            if item.get("artworkUrl100"):
                title = item.get("trackName") or fallback_title
                artist = item.get("artistName") or fallback_artist
                art_url = item["artworkUrl100"].replace("100x100", "600x600")
                break
    except Exception as exc:
        print(f"iTunes lookup warning for {term}: {exc}", flush=True)

    if art_url:
        try:
            art_req = urllib.request.Request(art_url, headers={"User-Agent": "Mozilla/5.0"})
            with urllib.request.urlopen(art_req, timeout=15) as resp:
                img_path.write_bytes(resp.read())
        except Exception as exc:
            print(f"Cover download warning for {term}: {exc}", flush=True)

    if not img_path.exists() or img_path.stat().st_size < 1000:
        raise RuntimeError(f"无法获取真实专辑封面：{term} ({country})")

    meta = {"title": title, "artist": artist, "artworkUrl": art_url}
    meta_path.write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    meta["img_path"] = img_path
    return meta


def extract_vinyl_palette(img_path: Path) -> dict:
    """复刻 App 内 NowPlayingArtworkTheme 的封面主色量化逻辑，驱动透明彩胶渐变色。"""
    im = Image.open(img_path).convert("RGB").resize((48, 48), Image.Resampling.BILINEAR)
    pixels = list(im.getdata())
    chromatic = [p for p in pixels if (max(p) - min(p)) > 16]
    candidates = chromatic if len(chromatic) * 10 >= len(pixels) else pixels
    bins: dict[int, list] = {}
    for r, g, b in candidates:
        k = (r * 7 // 255) * 64 + (g * 7 // 255) * 8 + (b * 7 // 255)
        entry = bins.get(k)
        if entry is None:
            bins[k] = [r, g, b, 1]
        else:
            entry[0] += r
            entry[1] += g
            entry[2] += b
            entry[3] += 1
    winner = max(bins.values(), key=lambda x: x[3])
    dr, dg, db = winner[0] / winner[3] / 255.0, winner[1] / winner[3] / 255.0, winner[2] / winner[3] / 255.0
    mx, mn = max(dr, dg, db), min(dr, dg, db)
    if mx - mn < 0.04:
        vr, vg, vb = 0.88, 0.56, 0.34
    else:
        scale = 0.93 / max(mx, 0.001)
        vr, vg, vb = min(1.0, dr * scale), min(1.0, dg * scale), min(1.0, db * scale)

    def mix_white(amount: float) -> str:
        r = int(round((vr * (1 - amount) + amount) * 255))
        g = int(round((vg * (1 - amount) + amount) * 255))
        b = int(round((vb * (1 - amount) + amount) * 255))
        return f"rgb({r},{g},{b})"

    def mix_dark(amount: float) -> str:
        r = int(round(vr * (1 - amount) * 255))
        g = int(round(vg * (1 - amount) * 255))
        b = int(round(vb * (1 - amount) * 255))
        return f"rgb({r},{g},{b})"

    return {
        "core": mix_white(0.08),
        "mid": mix_white(0.34),
        "outer": mix_white(0.70),
        "rim": mix_white(0.88),
        "pearl": mix_white(0.85),
        "stub": mix_white(0.42),
        "bg_top": mix_white(0.92),
        "bg_bot": mix_white(0.97),
        "accent": mix_dark(0.08),
        "poster_a": mix_dark(0.62),
        "poster_b": mix_dark(0.38),
    }


def img_data_uri(path: Path) -> str:
    b64 = base64.b64encode(path.read_bytes()).decode("ascii")
    mime = "image/png" if path.suffix.lower() == ".png" else "image/jpeg"
    return f"data:{mime};base64,{b64}"


def load_locale_tracks(locale_code: str) -> dict:
    spec = REAL_TRACK_QUERIES[locale_code]
    out = {}
    for t in spec["tracks"]:
        key = f"{locale_code}-{t['key']}"
        info = fetch_itunes_track(t["term"], spec["country"], key, t["fallback_title"], t["fallback_artist"])
        # 简体/繁体优先保持地道中文歌名与歌手名，同时保留真实官方专辑封面
        title = info["title"]
        artist = info["artist"]
        if locale_code in ("zh-Hans", "zh-Hant"):
            title = t["fallback_title"]
            artist = t["fallback_artist"]
        out[t["key"]] = {
            "title": title,
            "artist": artist,
            "lyric": t.get("lyric", ""),
            "uri": img_data_uri(info["img_path"]),
            "palette": extract_vinyl_palette(info["img_path"]),
        }
    return out


def status_bar_html(dark: bool = False) -> str:
    color = "#111827" if not dark else "#ffffff"
    return f"""
    <div class="status-bar" style="color:{color}">
      <span>14:32</span>
      <div class="island"></div>
      <div class="status-icons">
        <span>5G</span>
        <span class="bat"><i style="background:{color}"></i></span>
      </div>
    </div>"""


def tab_bar_html(tabs: list[str], active: int) -> str:
    icons = [
        '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 3l9 8h-3v9h-5v-6h-2v6H6v-9H3l9-8z"/></svg>',
        '<svg viewBox="0 0 24 24" fill="currentColor"><path d="M12 3v10.55A4 4 0 1014 17V7h4V3h-6z"/></svg>',
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/></svg>',
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="4" width="18" height="6" rx="2"/><rect x="3" y="14" width="18" height="6" rx="2"/><circle cx="7" cy="7" r="1" fill="currentColor"/><circle cx="7" cy="17" r="1" fill="currentColor"/></svg>',
        '<svg viewBox="0 0 24 24" fill="currentColor"><circle cx="12" cy="8" r="4"/><path d="M4 20c0-4 3.6-7 8-7s8 3 8 7"/></svg>',
    ]
    items = []
    for idx, label in enumerate(tabs):
        cls = "tab-item active" if idx == active else "tab-item"
        items.append(f'<div class="{cls}">{icons[idx]}<span>{label}</span></div>')
    return f'<div class="tab-bar">{"".join(items)}</div>'


def screen_vinyl_html(loc: dict, tracks: dict, is_wide: bool) -> str:
    t = tracks["vinyl"]
    p = t["palette"]
    grooves = "".join(
        f'<circle cx="150" cy="150" r="{r:.1f}" fill="none" stroke="{"rgba(255,255,255,0.22)" if i % 2 == 0 else "rgba(0,0,0,0.06)"}" stroke-width="{"1.1" if i in (8,17) else "0.65"}"/>'
        for i, r in enumerate([84 + i * 2.55 for i in range(25)])
    )
    return f"""
    <div class="screen vinyl-screen" style="background:linear-gradient(180deg, {p['bg_top']} 0%, {p['bg_bot']} 55%, #fbfcfe 100%);">
      {status_bar_html()}
      <div class="np-header">
        <span class="chev">⌄</span>
        <div class="np-tabs"><b class="on">{loc['player']['song']}</b><i>|</i><span>{loc['player']['lyrics']}</span></div>
        <span class="disc-ic">◎</span>
      </div>
      <div class="vinyl-stage {'wide' if is_wide else ''}">
        <div class="vinyl-glow" style="background:{p['mid']};"></div>
        <div class="vinyl-disc" style="background:radial-gradient(circle at center, {p['core']} 0%, {p['core']} 52%, {p['mid']} 76%, {p['outer']} 91%, {p['rim']} 98%, rgba(255,255,255,0.25) 100%); box-shadow:0 16px 36px rgba(0,0,0,0.08), 0 8px 24px {p['outer']};">
          <svg class="grooves-svg" viewBox="0 0 300 300">{grooves}</svg>
          <div class="vinyl-sheen"></div>
          <div class="vinyl-cover"><img src="{t['uri']}" alt=""/></div>
        </div>
        <svg class="tonearm-svg" viewBox="0 0 320 305">
          <defs>
            <linearGradient id="rodGrad" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stop-color="#c4c8ce"/><stop offset="45%" stop-color="#eceef2"/><stop offset="100%" stop-color="#b8bcc4"/>
            </linearGradient>
            <radialGradient id="pivotGrad" cx="35%" cy="30%" r="70%">
              <stop offset="0%" stop-color="#ffffff"/><stop offset="70%" stop-color="{p['pearl']}"/><stop offset="100%" stop-color="{p['outer']}"/>
            </radialGradient>
            <filter id="armShadow" x="-20%" y="-20%" width="160%" height="160%">
              <feDropShadow dx="3" dy="7" stdDeviation="5" flood-color="#000000" flood-opacity="0.18"/>
            </filter>
          </defs>
          <g filter="url(#armShadow)">
            <rect x="275" y="14" width="8" height="28" rx="4" transform="rotate(17 279 28)" fill="{p['stub']}" stroke="rgba(255,255,255,0.7)" stroke-width="0.8"/>
            <path d="M 274 58 C 263 134, 245 204, 192 246" fill="none" stroke="url(#rodGrad)" stroke-width="5.6" stroke-linecap="round"/>
            <path d="M 273 58 C 262 134, 244 204, 191 245" fill="none" stroke="rgba(255,255,255,0.92)" stroke-width="1.6" stroke-linecap="round"/>
            <g transform="translate(188, 248) rotate(44)">
              <rect x="-4" y="14" width="8" height="7" rx="2.5" fill="{p['pearl']}"/>
              <rect x="-12" y="-17" width="24" height="36" rx="6" fill="url(#pivotGrad)" stroke="rgba(255,255,255,0.9)" stroke-width="1.1"/>
            </g>
            <circle cx="276" cy="46" r="19" fill="url(#pivotGrad)" stroke="rgba(255,255,255,0.9)" stroke-width="1.2"/>
          </g>
        </svg>
      </div>
      <div class="np-lyric" style="color:{p['accent']}">{t['lyric']}</div>
      <div class="np-info">
        <div>
          <div class="np-title">{t['title']}</div>
          <div class="np-artist">{t['artist']}</div>
        </div>
        <div class="np-actions"><span class="heart">♥</span><span>⋯</span></div>
      </div>
      <div class="np-progress">
        <div class="bar"><div class="fill" style="width:34%;background:{p['accent']}"></div><div class="knob" style="left:34%;background:{p['accent']}"></div></div>
        <div class="times"><span>01:28</span><span>04:29</span></div>
      </div>
      <div class="np-controls">
        <span>⇄</span><span>⏮</span>
        <div class="play-btn" style="background:{p['accent']}">⏸</div>
        <span>⏭</span><span>≡</span>
      </div>
    </div>"""


def screen_discovery_html(loc: dict, tracks: dict, is_wide: bool) -> str:
    h = loc["home"]
    hero = tracks["hero"]
    pills_html = "".join(f'<span class="pill">{x}</span>' for x in h["pills"])
    shortcuts_html = "".join(
        f'<div class="sc"><div class="sc-ic">{ic}</div><span>{lbl}</span></div>'
        for ic, lbl in zip(["🔥", "✨", "🎸", "📻"], h["shortcuts"])
    )
    rows = [tracks[k] for k in ("r1", "r2", "r3", "r4", "r5", "r6")]
    rows_html = "".join(
        f"""<div class="song-row">
          <img src="{r['uri']}" alt=""/>
          <div class="sr-txt"><div class="sr-t">{r['title']}</div><div class="sr-a">{r['artist']}</div></div>
          <span class="sr-p">▶</span>
        </div>"""
        for r in rows[:(6 if is_wide else 4)]
    )
    return f"""
    <div class="screen light-bg">
      {status_bar_html()}
      <div class="home-body">
        <div class="home-head">
          <div><div class="h-greet">{h['greeting']}</div><div class="h-sub">{h['subtitle']}</div></div>
          <div class="search-fab">🔍</div>
        </div>
        <div class="pills-row">{pills_html}</div>
        <div class="hero-card">
          <img src="{hero['uri']}" alt=""/>
          <div class="hero-grad"></div>
          <div class="hero-content">
            <div>
              <span class="hero-badge">{h['featured']}</span>
              <div class="hero-title">{hero['title']}</div>
              <div class="hero-artist">{hero['artist']}</div>
            </div>
            <div class="hero-play">▶ {h['play']}</div>
          </div>
        </div>
        <div class="shortcuts-row">{shortcuts_html}</div>
        <div class="sec-head"><b>{h['discover']}</b><span class="sec-pill">▶ {h['play_all']}</span></div>
        <div class="song-grid {'two-col' if is_wide else ''}">{rows_html}</div>
      </div>
      {tab_bar_html(loc['tabs'], 0)}
    </div>"""


def screen_sources_html(loc: dict, tracks: dict, is_wide: bool) -> str:
    s = loc["sources"]
    mini = tracks["r1"]

    def cards(items, icon_char):
        out = []
        for name, conn in items:
            cls = "src-card connected" if conn else "src-card"
            st = s["connected"] if conn else s["idle"]
            out.append(f"""<div class="{cls}">
              <div class="src-ic">{icon_char}</div>
              <div class="src-name">{name}</div>
              <div class="src-st">{st}</div>
            </div>""")
        return "".join(out)

    return f"""
    <div class="screen light-bg">
      {status_bar_html()}
      <div class="nav-title">{s['nav']}</div>
      <div class="src-body">
        <div class="src-sec-title">{s['sec_nas']}</div>
        <div class="src-grid">{cards(s['nas'][:(9 if is_wide else 6)], '⛁')}</div>
        <div class="src-sec-title">{s['sec_cloud']}</div>
        <div class="src-grid">{cards(s['cloud'], '☁')}</div>
        <div class="src-sec-title">{s['sec_stream']}</div>
        <div class="src-grid">{cards(s['stream'], '♫')}</div>
      </div>
      <div class="mini-bar">
        <img src="{mini['uri']}" alt=""/>
        <div class="mb-txt"><b>{mini['title']}</b><span>{mini['artist']}</span></div>
        <span class="mb-btn">⏸</span><span class="mb-btn">≡</span>
      </div>
      {tab_bar_html(loc['tabs'], 3)}
    </div>"""


def screen_equalizer_html(loc: dict, tracks: dict, is_wide: bool) -> str:
    eq = loc["eq"]
    t = tracks["hero"]
    bands = [
        ("32", 82), ("64", 74), ("125", 58), ("250", 36), ("500", 28),
        ("1k", 44), ("2k", 68), ("4k", 84), ("8k", 90), ("16k", 78),
    ]
    sliders_html = "".join(
        f"""<div class="eq-col">
          <div class="eq-track"><div class="eq-fill" style="height:{pct}%"></div><div class="eq-dot" style="bottom:calc({pct}% - 6px)"></div></div>
          <span class="eq-hz">{hz}</span>
        </div>"""
        for hz, pct in bands
    )
    presets_html = "".join(
        f'<span class="eq-pill {"on" if name == eq["active_preset"] else ""}">{name}</span>'
        for name in eq["presets"]
    )
    speeds_html = "".join(
        f'<span class="spd-pill {"on" if sp == "1.0x" else ""}">{sp}</span>'
        for sp in ["0.75x", "1.0x", "1.25x", "1.5x", "2.0x"]
    )
    return f"""
    <div class="screen light-bg">
      {status_bar_html()}
      <div class="nav-title">{eq['nav']}</div>
      <div class="eq-body">
        <div class="eq-now-card">
          <img src="{t['uri']}" alt=""/>
          <div class="eq-now-meta"><b>{t['title']}</b><span>{t['artist']}</span><i class="eq-lyric-preview">{t['lyric']}</i></div>
          <span class="eq-badge">PRO</span>
        </div>
        <div class="eq-card">
          <div class="eq-toggle-row"><b>{eq['enable']}</b><div class="ios-switch"><i></i></div></div>
        </div>
        <div class="eq-card">
          <div class="eq-subhead"><b>{eq['presets_title']}</b><span>{eq['active_desc']}</span></div>
          <div class="eq-pills">{presets_html}</div>
          <div class="eq-sliders">{sliders_html}</div>
        </div>
        <div class="eq-card">
          <div class="eq-subhead"><b>{eq['speed_title']}</b></div>
          <div class="spd-row">{speeds_html}</div>
        </div>
      </div>
      {tab_bar_html(loc['tabs'], 4)}
    </div>"""


def poster_html(locale_code: str, device: str, poster_idx: int, tracks: dict) -> str:
    loc = LOCALE_UI[locale_code]
    copy = loc["posters"][poster_idx]
    spec = DEVICES[device]
    is_ipad = device == "ipad-13"
    is_duo = device == "iphone-duo"

    theme_gradients = {
        "peach": f"linear-gradient(155deg, {tracks['vinyl']['palette']['poster_a']} 0%, {tracks['vinyl']['palette']['poster_b']} 55%, #161822 100%)",
        "teal": "linear-gradient(155deg, #0b3b42 0%, #0f6268 48%, #0c1f2c 100%)",
        "emerald": "linear-gradient(155deg, #0d3a2c 0%, #1d6b4b 48%, #101f24 100%)",
        "indigo": "linear-gradient(155deg, #1b2248 0%, #3b468f 48%, #14182b 100%)",
    }
    bg = theme_gradients[POSTER_SPECS[poster_idx]["theme"]]

    if poster_idx == 0:
        inner = screen_vinyl_html(loc, tracks, is_ipad)
    elif poster_idx == 1:
        inner = screen_discovery_html(loc, tracks, is_ipad)
    elif poster_idx == 2:
        inner = screen_sources_html(loc, tracks, is_ipad)
    else:
        inner = screen_equalizer_html(loc, tracks, is_ipad)

    if is_ipad:
        frame_w, frame_h, radius, head_fs, sub_fs, copy_pad = "810px", "1090px", "36px", "48px", "23px", "46px 56px 26px"
        scale_css = "transform:scale(1.62);transform-origin:top center;width:500px;height:673px;"
    elif is_duo:
        frame_w, frame_h, radius, head_fs, sub_fs, copy_pad = "332px", "540px", "34px", "25px", "13px", "20px 24px 12px"
        scale_css = "transform:scale(0.84);transform-origin:top center;width:380px;height:640px;"
    else:
        frame_w, frame_h, radius, head_fs, sub_fs, copy_pad = "334px", "696px", "42px", "25px", "13.2px", "34px 22px 16px"
        scale_css = "transform:scale(0.86);transform-origin:top center;width:374px;height:800px;"

    return f"""<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
*{{box-sizing:border-box;margin:0;padding:0;}}
html,body{{width:{spec['vw']}px;height:{spec['vh']}px;overflow:hidden;font-family:{loc['font']};}}
.canvas{{width:100%;height:100%;background:{bg};display:flex;flex-direction:column;align-items:center;position:relative;overflow:hidden;}}
.orb{{position:absolute;border-radius:50%;filter:blur(60px);opacity:0.35;pointer-events:none;}}
.o1{{width:340px;height:340px;background:#6ee7b7;top:-110px;left:-90px;}}
.o2{{width:360px;height:360px;background:#fcd34d;bottom:-120px;right:-90px;opacity:0.22;}}
.copy{{position:relative;z-index:5;text-align:center;padding:{copy_pad};width:100%;}}
.eyebrow{{font-size:{"18px" if is_ipad else "11px"};letter-spacing:2.4px;text-transform:uppercase;color:rgba(255,255,255,0.78);font-weight:700;margin-bottom:{"10px" if is_ipad else "6px"};}}
.headline{{font-size:{head_fs};font-weight:800;line-height:1.18;color:#fff;text-shadow:0 6px 20px rgba(0,0,0,0.3);margin-bottom:8px;}}
.subhead{{font-size:{sub_fs};font-weight:500;color:rgba(255,255,255,0.84);}}
.device-wrap{{position:relative;z-index:5;flex:1;display:flex;justify-content:center;align-items:flex-start;}}
.bezel{{width:{frame_w};height:{frame_h};border-radius:{radius};background:#12151c;padding:9px;box-shadow:0 28px 65px rgba(0,0,0,0.52), 0 0 0 1.5px rgba(255,255,255,0.22);overflow:hidden;display:flex;justify-content:center;}}
.viewport{{width:100%;height:100%;border-radius:calc({radius} - 8px);overflow:hidden;background:#f7f8fc;display:flex;justify-content:center;}}
.scale-box{{{scale_css}flex-shrink:0;}}
.screen{{width:100%;height:100%;display:flex;flex-direction:column;position:relative;overflow:hidden;color:#111827;}}
.light-bg{{background:linear-gradient(170deg,#edf6f9 0%,#f4eff9 52%,#f8f9fc 100%);}}
.status-bar{{display:flex;justify-content:space-between;align-items:center;padding:12px 20px 6px;font-size:12px;font-weight:700;}}
.island{{width:84px;height:22px;background:#111;border-radius:14px;}}
.status-icons{{display:flex;align-items:center;gap:6px;font-size:11px;}}
.bat{{width:20px;height:10px;border:1.5px solid currentColor;border-radius:3px;padding:1.5px;display:inline-flex;}}
.bat i{{display:block;width:82%;height:100%;border-radius:1px;}}

/* Vinyl screen */
.np-header{{display:flex;justify-content:space-between;align-items:center;padding:6px 20px;font-size:14px;color:#334155;}}
.chev{{font-size:20px;font-weight:700;}}
.np-tabs{{display:flex;gap:12px;align-items:center;font-size:13px;}}
.np-tabs b.on{{color:#111827;font-weight:800;}}
.np-tabs i{{font-style:normal;opacity:0.25;}}
.np-tabs span{{opacity:0.55;}}
.disc-ic{{font-size:18px;}}
.vinyl-stage{{position:relative;width:100%;height:335px;display:flex;align-items:center;justify-content:center;margin:6px 0 4px;}}
.vinyl-stage.wide{{height:290px;}}
.vinyl-glow{{position:absolute;width:270px;height:270px;border-radius:50%;filter:blur(26px);opacity:0.36;left:22px;}}
.vinyl-disc{{position:absolute;left:16px;width:288px;height:288px;border-radius:50%;display:flex;align-items:center;justify-content:center;border:1.2px solid rgba(255,255,255,0.65);}}
.vinyl-stage.wide .vinyl-disc{{left:66px;width:264px;height:264px;}}
.grooves-svg{{position:absolute;inset:0;width:100%;height:100%;}}
.vinyl-sheen{{position:absolute;inset:0;border-radius:50%;background:conic-gradient(from -55deg, rgba(255,255,255,0.02), rgba(255,255,255,0.38) 12%, rgba(255,255,255,0.04) 26%, transparent 44%, rgba(255,255,255,0.32) 62%, rgba(255,255,255,0.04) 76%, transparent);pointer-events:none;}}
.vinyl-cover{{width:53%;height:53%;border-radius:50%;overflow:hidden;position:relative;z-index:2;border:1.5px solid rgba(255,255,255,0.55);box-shadow:0 6px 18px rgba(0,0,0,0.18);}}
.vinyl-cover img{{width:100%;height:100%;object-fit:cover;}}
.tonearm-svg{{position:absolute;right:6px;top:4px;width:320px;height:305px;z-index:4;pointer-events:none;}}
.vinyl-stage.wide .tonearm-svg{{right:46px;width:296px;height:282px;}}
.np-lyric{{text-align:center;font-size:13.5px;font-weight:700;padding:2px 24px 10px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}}
.np-info{{display:flex;justify-content:space-between;align-items:center;padding:8px 24px 6px;}}
.np-title{{font-size:20px;font-weight:800;color:#111827;}}
.np-artist{{font-size:13px;color:#64748b;margin-top:2px;}}
.np-actions{{display:flex;gap:14px;font-size:20px;color:#475569;}}
.np-actions .heart{{color:#ec4899;}}
.np-progress{{padding:12px 24px 6px;}}
.np-progress .bar{{height:4px;background:rgba(15,23,42,0.14);border-radius:99px;position:relative;}}
.np-progress .fill{{height:100%;border-radius:99px;}}
.np-progress .knob{{position:absolute;top:-4px;width:12px;height:12px;border-radius:50%;box-shadow:0 2px 6px rgba(0,0,0,0.2);}}
.times{{display:flex;justify-content:space-between;font-size:11px;color:#64748b;margin-top:8px;font-variant-numeric:tabular-nums;}}
.np-controls{{display:flex;justify-content:space-between;align-items:center;padding:12px 28px 18px;font-size:20px;color:#1f2937;}}
.play-btn{{width:58px;height:58px;border-radius:50%;display:flex;align-items:center;justify-content:center;color:#fff;font-size:22px;box-shadow:0 10px 20px rgba(0,0,0,0.18);}}

/* Discovery screen */
.home-body{{flex:1;padding:6px 16px 12px;overflow:hidden;display:flex;flex-direction:column;gap:11px;}}
.home-head{{display:flex;justify-content:space-between;align-items:center;}}
.h-greet{{font-size:26px;font-weight:800;letter-spacing:-0.4px;}}
.h-sub{{font-size:12px;color:#64748b;margin-top:2px;}}
.search-fab{{width:36px;height:36px;border-radius:50%;background:rgba(255,255,255,0.86);display:flex;align-items:center;justify-content:center;font-size:15px;box-shadow:0 2px 8px rgba(0,0,0,0.06);}}
.pills-row{{display:flex;gap:7px;overflow:hidden;}}
.pill{{background:rgba(255,255,255,0.85);padding:6px 11px;border-radius:99px;font-size:11.5px;font-weight:700;white-space:nowrap;color:#1f2937;box-shadow:0 2px 6px rgba(0,0,0,0.04);}}
.hero-card{{position:relative;height:162px;border-radius:20px;overflow:hidden;box-shadow:0 12px 24px rgba(0,0,0,0.14);}}
.hero-card img{{width:100%;height:100%;object-fit:cover;}}
.hero-grad{{position:absolute;inset:0;background:linear-gradient(180deg,transparent 15%,rgba(0,0,0,0.3) 55%,rgba(0,0,0,0.82) 100%);}}
.hero-content{{position:absolute;left:14px;right:14px;bottom:14px;display:flex;justify-content:space-between;align-items:flex-end;color:#fff;}}
.hero-badge{{display:inline-block;font-size:10px;font-weight:700;padding:3px 8px;border-radius:99px;background:rgba(255,255,255,0.24);margin-bottom:5px;}}
.hero-title{{font-size:18px;font-weight:800;}}
.hero-artist{{font-size:12px;opacity:0.88;margin-top:2px;}}
.hero-play{{background:rgba(255,255,255,0.26);backdrop-filter:blur(8px);padding:7px 12px;border-radius:99px;font-size:11.5px;font-weight:700;}}
.shortcuts-row{{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;}}
.sc{{display:flex;flex-direction:column;align-items:center;gap:5px;font-size:10.5px;font-weight:700;color:#334155;}}
.sc-ic{{width:44px;height:44px;border-radius:14px;background:rgba(255,255,255,0.86);display:flex;align-items:center;justify-content:center;font-size:18px;box-shadow:0 3px 8px rgba(0,0,0,0.05);}}
.sec-head{{display:flex;justify-content:space-between;align-items:center;font-size:16px;}}
.sec-pill{{font-size:11px;font-weight:700;background:rgba(255,255,255,0.86);padding:5px 10px;border-radius:99px;color:#0f766e;}}
.song-grid{{display:flex;flex-direction:column;gap:8px;}}
.song-grid.two-col{{display:grid;grid-template-columns:1fr 1fr;gap:8px;}}
.song-row{{display:flex;align-items:center;gap:10px;background:rgba(255,255,255,0.84);padding:7px 10px;border-radius:13px;}}
.song-row img{{width:44px;height:44px;border-radius:9px;object-fit:cover;flex-shrink:0;}}
.sr-txt{{flex:1;min-width:0;}}
.sr-t{{font-size:13px;font-weight:700;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}}
.sr-a{{font-size:11px;color:#64748b;margin-top:2px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}}
.sr-p{{font-size:13px;color:#0f766e;}}

/* Sources screen */
.nav-title{{text-align:center;font-size:15.5px;font-weight:800;padding:4px 0 8px;}}
.src-body{{flex:1;padding:4px 16px 8px;display:flex;flex-direction:column;gap:10px;overflow:hidden;}}
.src-sec-title{{font-size:15px;font-weight:800;color:#111827;margin-top:2px;}}
.src-grid{{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;}}
.src-card{{background:rgba(255,255,255,0.86);border-radius:14px;padding:9px;display:flex;flex-direction:column;gap:5px;border:1px solid rgba(15,23,42,0.05);}}
.src-card.connected{{border:1.3px solid rgba(36,158,98,0.45);}}
.src-ic{{width:28px;height:28px;border-radius:8px;background:rgba(36,158,98,0.14);color:#249e62;display:flex;align-items:center;justify-content:center;font-size:14px;font-weight:700;}}
.src-name{{font-size:12px;font-weight:800;color:#111827;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}}
.src-st{{font-size:10px;color:#64748b;}}
.src-card.connected .src-st{{color:#249e62;font-weight:700;}}
.mini-bar{{margin:0 14px 8px;padding:7px 12px;background:rgba(255,255,255,0.92);border-radius:16px;display:flex;align-items:center;gap:10px;box-shadow:0 6px 18px rgba(0,0,0,0.08);}}
.mini-bar img{{width:36px;height:36px;border-radius:50%;object-fit:cover;}}
.mb-txt{{flex:1;min-width:0;display:flex;flex-direction:column;}}
.mb-txt b{{font-size:12.5px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}}
.mb-txt span{{font-size:10.5px;color:#64748b;}}
.mb-btn{{font-size:15px;color:#111827;margin-left:4px;}}

/* Equalizer screen */
.eq-body{{flex:1;padding:4px 16px 10px;display:flex;flex-direction:column;gap:10px;overflow:hidden;}}
.eq-now-card{{display:flex;align-items:center;gap:10px;background:rgba(255,255,255,0.88);padding:10px;border-radius:16px;box-shadow:0 4px 14px rgba(0,0,0,0.05);}}
.eq-now-card img{{width:52px;height:52px;border-radius:11px;object-fit:cover;}}
.eq-now-meta{{flex:1;min-width:0;display:flex;flex-direction:column;gap:2px;}}
.eq-now-meta b{{font-size:14px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}}
.eq-now-meta span{{font-size:11.5px;color:#64748b;}}
.eq-lyric-preview{{font-style:normal;font-size:11px;color:#0f766e;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;}}
.eq-badge{{background:#0f766e;color:#fff;font-size:10px;font-weight:800;padding:3px 7px;border-radius:99px;}}
.eq-card{{background:rgba(255,255,255,0.88);border-radius:16px;padding:12px 14px;display:flex;flex-direction:column;gap:10px;}}
.eq-toggle-row{{display:flex;justify-content:space-between;align-items:center;font-size:14px;}}
.ios-switch{{width:44px;height:26px;border-radius:99px;background:#0f766e;padding:2px;display:flex;justify-content:flex-end;}}
.ios-switch i{{width:22px;height:22px;border-radius:50%;background:#fff;box-shadow:0 2px 4px rgba(0,0,0,0.2);}}
.eq-subhead{{display:flex;flex-direction:column;gap:2px;font-size:13.5px;}}
.eq-subhead span{{font-size:11px;color:#0f766e;font-weight:600;}}
.eq-pills{{display:flex;flex-wrap:wrap;gap:6px;}}
.eq-pill{{font-size:11.5px;font-weight:700;padding:5px 11px;border-radius:99px;background:#eef2f6;color:#334155;}}
.eq-pill.on{{background:#0f766e;color:#fff;}}
.eq-sliders{{display:grid;grid-template-columns:repeat(10,1fr);gap:5px;height:142px;align-items:end;padding-top:8px;}}
.eq-col{{display:flex;flex-direction:column;align-items:center;gap:6px;height:100%;}}
.eq-track{{width:6px;flex:1;background:#e2e8f0;border-radius:99px;position:relative;display:flex;align-items:flex-end;}}
.eq-fill{{width:100%;background:linear-gradient(180deg,#14b8a6,#0f766e);border-radius:99px;}}
.eq-dot{{position:absolute;left:-4px;width:14px;height:14px;border-radius:50%;background:#fff;border:2.5px solid #0f766e;box-shadow:0 2px 5px rgba(0,0,0,0.18);}}
.eq-hz{{font-size:9px;color:#64748b;font-weight:600;}}
.spd-row{{display:flex;justify-content:space-between;gap:6px;}}
.spd-pill{{flex:1;text-align:center;font-size:11.5px;font-weight:700;padding:7px 0;border-radius:10px;background:#eef2f6;color:#334155;}}
.spd-pill.on{{background:#0f766e;color:#fff;}}

/* Bottom Tab Bar */
.tab-bar{{margin:0 12px 10px;padding:7px 8px;background:rgba(255,255,255,0.92);border-radius:26px;display:grid;grid-template-columns:repeat(5,1fr);box-shadow:0 8px 24px rgba(0,0,0,0.08);}}
.tab-item{{display:flex;flex-direction:column;align-items:center;gap:2px;font-size:10px;font-weight:600;color:#475569;padding:4px 0;border-radius:18px;}}
.tab-item svg{{width:18px;height:18px;}}
.tab-item.active{{color:#0f766e;background:rgba(15,118,110,0.10);font-weight:800;}}
</style></head><body>
<div class="canvas">
  <div class="orb o1"></div>
  <div class="orb o2"></div>
  <div class="copy">
    <div class="eyebrow">{loc['brand']}</div>
    <div class="headline">{copy['title']}</div>
    <div class="subhead">{copy['subhead']}</div>
  </div>
  <div class="device-wrap">
    <div class="bezel"><div class="viewport"><div class="scale-box">{inner}</div></div></div>
  </div>
</div>
</body></html>"""


def paywall_review_html() -> str:
    """生成完整清晰、符合苹果 3.1.2 订阅审核规范的 1206x2622 订阅付费页审核截图。"""
    features = [
        ("完整无损在线曲库与实时电台", "解锁完整全曲播放与全球实时电台"),
        ("网盘、NAS 云曲库与 Apple Music", "直连个人 NAS、多款主流网盘 WebDAV 与 Apple Music 曲库"),
        ("10 段均衡器与倍速", "内置流行/摇滚/人声等 7 套预设，支持 0.5x–2.0x 变速不变调"),
        ("复古磁带机与自定义主题色", "解锁拟物磁带机播放器皮肤与 5 套精选主题强调色"),
        ("双语歌词、字号与歌词卡片分享", "双语译文同屏、四档歌词字号切换与高清海报卡片分享"),
        ("无限歌单与自定义定时关闭", "突破 3 个自建歌单限制，支持 1–180 分钟任意定时"),
    ]
    rows = "".join(
        f'<div class="f-row"><div class="f-ic">✦</div><div><b>{t}</b><span>{d}</span></div></div>'
        for t, d in features
    )
    return f"""<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
*{{box-sizing:border-box;margin:0;padding:0;}}
html,body{{width:402px;height:874px;overflow:hidden;font-family:"Microsoft YaHei UI","PingFang SC",sans-serif;background:linear-gradient(170deg,#eaf3fb 0%,#f3edf9 52%,#f8f9fc 100%);color:#111827;}}
.sb{{display:flex;justify-content:space-between;align-items:center;padding:14px 24px 8px;font-size:13px;font-weight:700;}}
.nav{{display:flex;justify-content:center;align-items:center;position:relative;padding:8px 20px 10px;}}
.nav b{{font-size:16px;font-weight:800;}}
.nav span{{position:absolute;right:20px;background:rgba(255,255,255,0.85);padding:6px 14px;border-radius:99px;font-size:13px;font-weight:600;color:#0f766e;}}
.wrap{{padding:4px 18px 18px;display:flex;flex-direction:column;gap:10px;}}
.hero{{background:rgba(255,255,255,0.88);border-radius:20px;padding:14px 16px;display:flex;flex-direction:column;gap:6px;}}
.pill{{display:inline-flex;align-self:flex-start;background:#0f766e;color:#fff;font-size:11px;font-weight:700;padding:4px 10px;border-radius:99px;}}
.hero h1{{font-size:18px;font-weight:800;line-height:1.25;}}
.hero p{{font-size:12px;color:#64748b;line-height:1.4;}}
.list{{display:flex;flex-direction:column;gap:8px;}}
.f-row{{background:rgba(255,255,255,0.88);border-radius:14px;padding:10px 12px;display:flex;align-items:center;gap:10px;}}
.f-ic{{width:32px;height:32px;border-radius:9px;background:rgba(15,118,110,0.13);color:#0f766e;display:flex;align-items:center;justify-content:center;font-size:14px;flex-shrink:0;}}
.f-row b{{display:block;font-size:13.5px;margin-bottom:2px;}}
.f-row span{{display:block;font-size:11px;color:#64748b;}}
.cta{{background:#0f766e;color:#fff;text-align:center;font-size:15.5px;font-weight:800;padding:13px;border-radius:15px;margin-top:2px;}}
.restore{{text-align:center;color:#0f766e;font-size:13px;font-weight:700;padding:2px 0;}}
.disc{{font-size:10px;color:#64748b;text-align:center;line-height:1.45;padding:0 6px;}}
.links{{display:flex;justify-content:center;gap:18px;font-size:11px;color:#475569;font-weight:600;}}
</style></head><body>
  <div class="sb"><span>14:53</span><span>5G · 94%</span></div>
  <div class="nav"><b>爱乐之城 Pro</b><span>关闭</span></div>
  <div class="wrap">
    <div class="hero">
      <div class="pill">👑 月度订阅 · US$9.99/月</div>
      <h1>订阅 Pro，畅听完整无损曲库与云端音乐源</h1>
      <p>解锁全曲无损播放、全球实时电台、网盘与 NAS 云曲库、Apple Music、10 段均衡器与磁带机皮肤。</p>
    </div>
    <div class="list">{rows}</div>
    <div class="cta">立即订阅 Pro（US$9.99/月）</div>
    <div class="restore">恢复购买</div>
    <div class="disc">订阅方案：爱乐之城 Pro 月度会员（1 个月自动续费，US$9.99/月）。确认购买后将向 Apple ID 账户扣款；当前周期结束前 24 小时内自动续订，可随时在系统设置「Apple ID 订阅」中取消。</div>
    <div class="links"><span>隐私政策</span><span>使用条款</span><span>技术支持</span></div>
  </div>
</body></html>"""


def verify_png_rgb(path: Path, expected_w: int, expected_h: int):
    data = path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    w, h, depth, color = struct.unpack(">IIBB", data[16:26])
    assert (w, h, depth, color) == (expected_w, expected_h, 8, 2), f"{path.name}: {(w, h, depth, color)}"
    assert b"tRNS" not in data, f"{path.name} contains tRNS"


def render_html_to_png(html: str, out_png: Path, vw: int, vh: int, scale: int, width: int, height: int, work_dir: Path):
    out_png.parent.mkdir(parents=True, exist_ok=True)
    html_file = work_dir / f"{out_png.stem}-{width}x{height}.html"
    raw_png = work_dir / f"{out_png.stem}-{width}x{height}.raw.png"
    html_file.write_text(html, encoding="utf-8")
    with tempfile.TemporaryDirectory() as profile_dir:
        subprocess.run(
            [
                EDGE,
                "--headless=new",
                "--disable-gpu",
                "--hide-scrollbars",
                f"--user-data-dir={profile_dir}",
                f"--window-size={vw},{vh}",
                f"--force-device-scale-factor={scale}",
                f"--screenshot={raw_png}",
                html_file.as_uri(),
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
    im = Image.open(raw_png).convert("RGB")
    if im.size != (width, height):
        im = im.resize((width, height), Image.Resampling.LANCZOS)
    im.save(out_png, format="PNG", optimize=True, compress_level=9)
    verify_png_rgb(out_png, width, height)


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    manifest = []
    with tempfile.TemporaryDirectory() as tmp:
        work_dir = Path(tmp)

        # 1. 生成订阅审核附件截图（1206x2622 完整 Pro 付费页）
        review_shot = OUT_DIR / "subscription-review-paywall.png"
        render_html_to_png(paywall_review_html(), review_shot, 402, 874, 3, 1206, 2622, work_dir)
        print(f"Rendered subscription review screenshot: {review_shot.name}", flush=True)

        # 2. 按四语言拉取真实热门歌曲封面并渲染 48 张 App Store 宣传图
        for locale_code in ("zh-Hans", "zh-Hant", "en-US", "fr-FR"):
            tracks = load_locale_tracks(locale_code)
            loc = LOCALE_UI[locale_code]
            preview_paths = []
            for device in ("iphone-medium", "iphone-duo", "ipad-13"):
                spec = DEVICES[device]
                for idx, ps in enumerate(POSTER_SPECS):
                    out_png = OUT_DIR / locale_code / device / f"{ps['slug']}.png"
                    html = poster_html(locale_code, device, idx, tracks)
                    render_html_to_png(html, out_png, spec["vw"], spec["vh"], spec["scale"], spec["width"], spec["height"], work_dir)
                    sha = hashlib.sha256(out_png.read_bytes()).hexdigest()
                    manifest.append({
                        "locale": locale_code,
                        "file": f"{locale_code}/{device}/{ps['slug']}.png",
                        "width": spec["width"],
                        "height": spec["height"],
                        "title": loc["posters"][idx]["title"],
                        "sha256": sha,
                    })
                    if device == "iphone-medium":
                        preview_paths.append(out_png)
                    print(f"Rendered {locale_code}/{device}/{ps['slug']}.png ({spec['width']}x{spec['height']})", flush=True)

            # 生成预览拼图到 artifact 目录方便核验
            if ARTIFACT_DIR.exists() and preview_paths:
                pad = 16
                target_h = 620
                thumbs = []
                for p in preview_paths:
                    im = Image.open(p).convert("RGB")
                    thumbs.append(im.resize((int(im.width * (target_h / im.height)), target_h), Image.Resampling.LANCZOS))
                rw = sum(t.width for t in thumbs) + pad * (len(thumbs) + 1)
                grid = Image.new("RGB", (rw, target_h + pad * 2), (12, 16, 24))
                x = pad
                for t in thumbs:
                    grid.paste(t, (x, pad))
                    x += t.width + pad
                grid.save(ARTIFACT_DIR / f"preview-024-{locale_code}.png", format="PNG")

    (OUT_DIR / "文件验收清单.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Done! Generated {len(manifest)} posters + subscription review screenshot.", flush=True)


if __name__ == "__main__":
    main()
