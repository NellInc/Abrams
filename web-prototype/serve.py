#!/usr/bin/env python3
"""Serve only this local prototype with the isolation headers required by pthreads."""
from http import HTTPStatus
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


ROOT = Path(__file__).resolve().parent
INVALID_PATH = f"{ROOT / '__invalid__'}/"


class Handler(SimpleHTTPRequestHandler):
    extensions_map = {
        **SimpleHTTPRequestHandler.extensions_map,
        ".js": "text/javascript",
        ".mjs": "text/javascript",
        ".wasm": "application/wasm",
    }

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(ROOT), **kwargs)

    def translate_path(self, path):
        try:
            raw = super().translate_path(path)
            resolved = Path(raw).resolve(strict=True)
        except (ValueError, OSError, RuntimeError):
            return INVALID_PATH
        if not resolved.is_relative_to(ROOT):
            return INVALID_PATH
        if raw.endswith("/") and not resolved.is_dir():
            return f"{resolved}/"
        return str(resolved)

    def send_head(self):
        path = self.translate_path(self.path)
        if path == INVALID_PATH:
            self.send_error(HTTPStatus.NOT_FOUND, "File not found")
            return None
        try:
            resolved = Path(path).resolve(strict=True)
        except (ValueError, OSError, RuntimeError):
            self.send_error(HTTPStatus.NOT_FOUND, "File not found")
            return None
        if not resolved.is_relative_to(ROOT):
            self.send_error(HTTPStatus.NOT_FOUND, "File not found")
            return None
        if resolved.is_dir():
            for index in getattr(self, "index_pages", ("index.html", "index.htm")):
                cand = resolved / index
                try:
                    if cand.is_file() or cand.is_symlink():
                        if not cand.resolve(strict=True).is_relative_to(ROOT):
                            self.send_error(HTTPStatus.NOT_FOUND, "File not found")
                            return None
                except (ValueError, OSError, RuntimeError):
                    self.send_error(HTTPStatus.NOT_FOUND, "File not found")
                    return None
        return super().send_head()

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()


if __name__ == "__main__":
    print("Abrams local prototype: http://127.0.0.1:4174", flush=True)
    server = ThreadingHTTPServer(("127.0.0.1", 4174), Handler)
    server.daemon_threads = True
    server.serve_forever()
