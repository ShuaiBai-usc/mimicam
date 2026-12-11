#!/usr/bin/env python3
"""Local link resolver for mimicam (dev only, not for release).

TikTok, Instagram and YouTube have no official download API, so the app cannot
fetch a video from a pasted link by itself. This small server runs on a Mac on
the same Wi-Fi as the iPhone, downloads the video with yt-dlp and serves the MP4
back to the app.

    pip3 install -U yt-dlp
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

# Prefer a single H.264 MP4 file (TikTok and Instagram serve those), so no ffmpeg
# merge is needed and every iPhone plays it. Falls back to anything MP4.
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


def resolve(url: str, folder: str) -> dict:
    opts = {
        "format": FORMAT,
        "outtmpl": os.path.join(folder, "%(extractor)s_%(id)s.%(ext)s"),
        "merge_output_format": "mp4",
        "noplaylist": True,
        "max_filesize": MAX_BYTES,
        "quiet": True,
        "no_warnings": True,
        "socket_timeout": 20,
        "retries": 2,
    }
    # One download at a time keeps TikTok from rate limiting this IP.
    with _lock, yt_dlp.YoutubeDL(opts) as ydl:
        info = ydl.extract_info(url, download=True)
        if info is None:
            raise DownloadError("no video found")
        if "entries" in info:  # a playlist or slideshow: take the first video
            entries = [e for e in info["entries"] or [] if e]
            if not entries:
                raise DownloadError("no video found")
            info = entries[0]
        path = ydl.prepare_filename(info)

    if not os.path.exists(path):
        root, _ = os.path.splitext(path)
        path = root + ".mp4"
    if not os.path.exists(path):
        raise FileNotFoundError("download finished without a file (too large?)")
    if not path.endswith(".mp4"):
        raise DownloadError("the site did not offer an MP4 for this video")

    name = safe_id(f"{info.get('extractor', 'video')}_{info.get('id', '')}") + ".mp4"
    final = os.path.join(folder, name)
    if os.path.abspath(path) != os.path.abspath(final):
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
