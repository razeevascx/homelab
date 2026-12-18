import hashlib
import json
import mimetypes
import re
import shutil
import subprocess
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit

root = Path("/images")
lock = threading.Lock()
status = ""
image = re.compile(r"[a-f0-9]{32}\.(?:jpg|jpeg|webp|gif|png|avif)", re.I)


def download(url):
    global status
    count = 0
    try:
        with TemporaryDirectory() as tmp:
            args = ["python", "-B", "fetch.py", "--config-ignore", "-D", tmp,
                    "--range", "1-50", "--filesize-max", "25M", "--retries", "1",
                    "--filter", "extension in ('jpg','jpeg','png','gif','webp','avif')"]
            subprocess.run(args + ["--", url], timeout=180, cwd="/app",
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            for path in Path(tmp).rglob("*"):
                if path.is_symlink() or not path.is_file():
                    continue
                name = hashlib.sha256(path.read_bytes()).hexdigest()[:32] + path.suffix.lower()
                if image.fullmatch(name):
                    dest = root / name
                    if not dest.exists():
                        shutil.move(path, dest)
                    count += 1
        status = f"Saved {count} image{'s' if count != 1 else ''}." if count else "No images found. Try a public image link or supported album."
    except (OSError, subprocess.TimeoutExpired):
        status = "Transfer interrupted. Try a smaller album."
    finally:
        lock.release()


class Gallery(BaseHTTPRequestHandler):
    def send(self, data, mime="application/json"):
        self.send_response(200)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        name = self.path[1:]
        if not name:
            self.send(Path("index.html").read_bytes(), "text/html; charset=utf-8")
        elif name == "list":
            files = sorted((p for p in root.iterdir() if image.fullmatch(p.name)),
                           key=lambda p: p.stat().st_mtime, reverse=True)
            self.send(json.dumps(dict(busy=lock.locked(), message=status,
                                      files=[p.name for p in files])).encode())
        elif image.fullmatch(name) and (root / name).is_file():
            self.send((root / name).read_bytes(), mimetypes.guess_type(name)[0])
        else:
            self.send_error(404)

    def do_POST(self):
        if self.path != "/save" or self.headers.get("X-Gallery") != "1":
            return self.send_error(403)
        try:
            length = int(self.headers.get("Content-Length", 0))
            if not 0 < length <= 4096:
                raise ValueError
            url = self.rfile.read(length).decode().strip()
            parts = urlsplit(url)
            if parts.scheme not in ("http", "https") or not parts.hostname or parts.username:
                raise ValueError
        except ValueError:
            return self.send_error(400)
        if not lock.acquire(False):
            return self.send_error(409)
        threading.Thread(target=download, args=(url,), daemon=True).start()
        self.send(b"{}")


ThreadingHTTPServer(("", 8080), Gallery).serve_forever()
