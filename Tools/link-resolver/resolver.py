#!/usr/bin/env python3
"""Local link resolver for mimicam (dev only, not for release).

TikTok, Instagram and YouTube have no official download API, so the app cannot
fetch a video from a pasted link by itself. This small server runs on a Mac on
the same Wi-Fi as the iPhone, downloads the video with yt-dlp and serves the MP4
back to the app.

    pip3 install -U yt-dlp      # needs Python 3.10+ for current yt-dlp
    python3 Tools/link-resolver/resolver.py            # listens on 0.0.0.0:8787

Endpoints
    GET /health                 -> {"ok": true, "yt_dlp": "<version>"}
    POST /resolve {"url": ...}  -> {"id", "title", "duration", "thumbnail", "video"}
                                   "video" is a path on this server, e.g. /files/<id>.mp4
                                   error -> {"error": <code>, "message": <text>}
    GET /files/<name>.mp4       -> the downloaded video

Error codes: bad_request, unsupported_link, blocked (the site refused or changed),
too_large, internal. yt-dlp breaks when TikTok changes its site: `pip3 install -U yt-dlp`
is the first fix to try.

Only links on the hosts below are accepted, so the server is not an open downloader.
"""

import argparse
import json
import os
import re
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

try:
    import yt_dlp
    from yt_dlp.utils import DownloadError
except ImportError:
    sys.exit("yt-dlp is not installed. Run: pip3 install -U yt-dlp")

ALLOWED_HOSTS = ("tiktok.com", "instagram.com", "youtube.com", "youtu.be")
MAX_BYTES = 200 * 1024 * 1024
SAFE_NAME = re.compile(r"^[A-Za-z0-9_-]+\.mp4$")

# Fallback when the site lists no single-file MP4 (YouTube): may need ffmpeg to merge.
# Normally candidates() picks single H.264 MP4 files, which every iPhone plays.
FORMAT = "b[ext=mp4][vcodec^=h264]/b[ext=mp4][vcodec^=avc]/b[ext=mp4]/bv*[ext=mp4]+ba[ext=m4a]/b"

_lock = threading.Lock()


def allowed(url: str) -> bool:
    try:
        parsed = urlparse(url)
    except ValueError:
        return False
    host = (parsed.hostname or "").lower()
    return parsed.scheme in ("http", "https") and any(
        host == h or host.endswith("." + h) for h in ALLOWED_HOSTS
    )


def safe_id(raw: str) -> str:
    return re.sub(r"[^A-Za-z0-9_-]", "_", raw)[:80] or "video"


MIN_BYTES = 32 * 1024  # some TikTok CDN mirrors answer with a 20-byte placeholder


def looks_like_mp4(path: str) -> bool:
    """True for a real MP4: big enough, with an ftyp box at the start."""
    try:
        if os.path.getsize(path) < MIN_BYTES:
            return False
        with open(path, "rb") as f:
            return f.read(12)[4:8] == b"ftyp"
    except OSError:
        return False


def candidates(info: dict) -> list:
    """Single-file MP4 formats, best first: H.264 before HEVC, mirror -0 before -1,
    then larger. TikTok lists the same stream on several CDN mirrors and some of
    them return a placeholder, so each one is worth a try."""
    def is_single_mp4(f):
        return (f.get("ext") == "mp4" and f.get("vcodec") not in (None, "none")
                and f.get("acodec") != "none" and f.get("protocol", "https").startswith("http"))

    def rank(f):
        vcodec = (f.get("vcodec") or "").lower()
        h264 = vcodec.startswith(("h264", "avc"))
        mirror = re.search(r"-(\d+)$", f.get("format_id", ""))
        return (0 if h264 else 1,
                -(min(f.get("height") or 0, 1920)),
                -(f.get("tbr") or 0),
                int(mirror.group(1)) if mirror else 0)

    return sorted((f for f in info.get("formats") or [] if is_single_mp4(f)), key=rank)[:8]


def base_opts(folder: str) -> dict:
    return {
        "outtmpl": os.path.join(folder, "%(extractor)s_%(id)s.%(format_id)s.%(ext)s"),
        "merge_output_format": "mp4",
        "noplaylist": True,
        "max_filesize": MAX_BYTES,
        "quiet": True,
        "no_warnings": True,
        "socket_timeout": 20,
        "retries": 2,
        "overwrites": True,
    }


def download(ydl_opts: dict, url: str):
    """Downloads one format and returns (info, path or None)."""
    with yt_dlp.YoutubeDL(ydl_opts) as ydl:
        info = ydl.extract_info(url, download=True)
        path = ydl.prepare_filename(info)
    if not os.path.exists(path):
        root, _ = os.path.splitext(path)
        path = root + ".mp4" if os.path.exists(root + ".mp4") else None
    return info, path


def resolve(url: str, folder: str) -> dict:
    # One download at a time keeps TikTok from rate limiting this IP.
    with _lock:
        with yt_dlp.YoutubeDL(base_opts(folder)) as ydl:
            info = ydl.extract_info(url, download=False)
        if info is None:
            raise DownloadError("no video found")
        if "entries" in info:  # a playlist or slideshow: take the first video
            entries = [e for e in info["entries"] or [] if e]
            if not entries:
                raise DownloadError("no video found")
            info = entries[0]
        page = info.get("webpage_url") or url

        tries = [f["format_id"] for f in candidates(info)] or [FORMAT]
        path = None
        last_error = None
        for fmt in tries:
            try:
                _, got = download({**base_opts(folder), "format": fmt}, page)
            except DownloadError as e:
                last_error = str(e)
                sys.stderr.write(f"[resolver] format {fmt} failed: {e}\n")
                continue
            if got and got.endswith(".mp4") and looks_like_mp4(got):
                path = got
                break
            sys.stderr.write(f"[resolver] format {fmt} gave no valid MP4, trying the next one\n")
            if got and os.path.exists(got):
                os.remove(got)
        if path is None:
            if last_error and "ffmpeg" in last_error:
                raise RuntimeError("this site needs ffmpeg to merge audio and video: brew install ffmpeg")
            raise DownloadError("every format the site offered was empty or not an MP4")

    name = safe_id(f"{info.get('extractor', 'video')}_{info.get('id', '')}") + ".mp4"
    final = os.path.join(folder, name)
    os.replace(path, final)
    return {
        "id": info.get("id"),
        "title": info.get("title") or info.get("description") or "Video",
        "duration": info.get("duration"),
        "thumbnail": info.get("thumbnail"),
        "video": f"/files/{name}",
    }


class Handler(BaseHTTPRequestHandler):
    folder = tempfile.gettempdir()

    def log_message(self, fmt, *args):
        sys.stderr.write("[resolver] " + (fmt % args) + "\n")

    def send_json(self, status: int, body: dict):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path == "/health":
            return self.send_json(200, {"ok": True, "yt_dlp": yt_dlp.version.__version__})
        if self.path.startswith("/files/"):
            name = self.path[len("/files/"):]
            path = os.path.join(self.folder, name)
            if not SAFE_NAME.match(name) or not os.path.isfile(path):
                return self.send_json(404, {"error": "not_found", "message": "No such file."})
            size = os.path.getsize(path)
            self.send_response(200)
            self.send_header("Content-Type", "video/mp4")
            self.send_header("Content-Length", str(size))
            self.end_headers()
            with open(path, "rb") as f:
                while chunk := f.read(1 << 16):
                    self.wfile.write(chunk)
            return
        self.send_json(404, {"error": "not_found", "message": "Unknown path."})

    def do_POST(self):
        if self.path != "/resolve":
            return self.send_json(404, {"error": "not_found", "message": "Unknown path."})
        try:
            length = int(self.headers.get("Content-Length", "0"))
            url = str(json.loads(self.rfile.read(min(length, 8192)) or b"{}").get("url", "")).strip()
        except (ValueError, AttributeError):
            return self.send_json(400, {"error": "bad_request", "message": "Send JSON: {\"url\": ...}"})
        if not url.lower().startswith(("http://", "https://")):
            url = "https://" + url
        if not allowed(url):
            return self.send_json(400, {"error": "unsupported_link",
                                        "message": "Only TikTok, Instagram and YouTube links work."})
        try:
            body = resolve(url, self.folder)
        except DownloadError as e:
            msg = str(e).replace("ERROR: ", "")
            self.log_message("blocked: %s", msg)
            return self.send_json(502, {"error": "blocked", "message": msg[:300]})
        except FileNotFoundError as e:
            return self.send_json(413, {"error": "too_large", "message": str(e)})
        except Exception as e:  # keep the server alive whatever yt-dlp throws
            self.log_message("internal: %r", e)
            return self.send_json(500, {"error": "internal", "message": str(e)[:300]})
        self.log_message("resolved %s -> %s", url, body["video"])
        self.send_json(200, body)


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--host", default="0.0.0.0", help="0.0.0.0 lets an iPhone on the same Wi-Fi reach it")
    parser.add_argument("--port", type=int, default=8787)
    parser.add_argument("--dir", default=os.path.join(tempfile.gettempdir(), "mimicam-links"))
    args = parser.parse_args()
    os.makedirs(args.dir, exist_ok=True)
    Handler.folder = args.dir
    server = ThreadingHTTPServer((args.host, args.port), Handler)
    print(f"mimicam link resolver on http://{args.host}:{args.port}  (files in {args.dir})")
    print(f"yt-dlp {yt_dlp.version.__version__}. If TikTok links start failing: pip3 install -U yt-dlp")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
