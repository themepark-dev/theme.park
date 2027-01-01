"""Serve saved Unraid webGUI pages with this checkout's CSS. See README.md."""

import argparse
import ipaddress
import mimetypes
import subprocess
from http.cookies import SimpleCookie
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlsplit

REPO = Path(__file__).resolve().parents[2]
MIRROR = REPO / "dev/artifacts/unraid/mirror"
CUSTOM_CSS = "/plugins/unraid.themer/custom.css"


def inside(root, path):
    target = (root / path.lstrip("/")).resolve()
    return target if target.is_relative_to(root.resolve()) else None


def source_css(path, ref):
    """Read CSS from the checkout, or from a git ref for the before view."""
    if ref:
        result = subprocess.run(
            ["git", "-C", REPO, "show", f"{ref}:{path.lstrip('/')}"], capture_output=True
        )
        return result.stdout if result.returncode == 0 else None
    target = inside(REPO / "css", path.removeprefix("/css/"))
    return target.read_bytes() if target and target.is_file() else None


class Handler(BaseHTTPRequestHandler):
    unraid_origin = None
    host_names = {"localhost"}

    def from_unraid(self):
        return bool(self.unraid_origin) and self.headers.get("Origin") == self.unraid_origin

    def known_host(self):
        """Refuse unknown names. A hostile site can point its own name at this server."""
        try:
            name = urlsplit(f"//{self.headers.get('Host', '')}").hostname or ""
            if name in self.host_names:
                return True
            ipaddress.ip_address(name)
            return True
        except ValueError:
            return False

    def reply(self, body, kind="text/plain", status=200, cookies=()):
        self.send_response(status)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("Vary", "Origin")
        if self.from_unraid():
            self.send_header("Access-Control-Allow-Origin", self.unraid_origin)
        for cookie in cookies:
            self.send_header("Set-Cookie", f"{cookie}; Path=/; SameSite=Lax")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        # Only the Unraid page, open in a browser on this machine, may save pages.
        if self.client_address[0] != "127.0.0.1" or not self.known_host() or not self.from_unraid():
            return self.reply(b"forbidden", status=403)
        path = parse_qs(urlsplit(self.path).query)["path"][0]
        target = inside(MIRROR, unquote(path))
        if not target:
            return self.reply(b"bad path", status=400)
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(self.rfile.read(int(self.headers["Content-Length"])))
        self.reply(b"saved")

    def do_GET(self):
        if not self.known_host():
            return self.reply(b"unknown host, see --host", status=403)
        url = urlsplit(self.path)
        path = unquote(url.path)
        query = {key: values[0] for key, values in parse_qs(url.query).items()}
        jar = SimpleCookie(self.headers.get("Cookie", ""))
        theme = query.get("theme") or (jar["theme"].value if "theme" in jar else "nord")
        ref = query.get("ref", jar["ref"].value if "ref" in jar else "")
        ref = "" if ref == "local" else ref
        if not all(c.isalnum() or c in "-_./" for c in theme + ref) or ref.startswith("-"):
            return self.reply(b"bad option", status=400)

        if path == CUSTOM_CSS:
            folder = "theme-options"
            if not (REPO / "css" / folder / f"{theme}.css").is_file():
                folder = "community-theme-options"
            imports = (
                f'@import url("/css/base/unraid/unraid-base.css?ref={ref}");\n'
                f'@import url("/css/{folder}/{theme}.css?ref={ref}");\n'
            )
            if theme == "native":
                imports = ""
            return self.reply(imports.encode(), "text/css")
        if path.startswith("/css/"):
            body = source_css(path, ref)
            return self.reply(body, "text/css") if body is not None else self.reply(b"", status=404)
        if path == "/snapshot.js":
            return self.reply((Path(__file__).parent / "snapshot.js").read_bytes(), "text/javascript")

        if path == "/":
            pages = sorted(p.stem for p in (MIRROR / "pages").glob("*.html"))
            rows = "".join(
                f'<li>{p}: <a href="/{p}?ref=local">this checkout</a>, '
                f'<a href="/{p}?ref=origin/develop">origin/develop</a></li>'
                for p in pages
            )
            files = sorted((REPO / "css").glob("*theme-options/*.css"))
            themes = " ".join(f'<a href="/?theme={f.stem}">{f.stem}</a>' for f in files)
            body = f"<h1>Saved pages</h1><p>Theme: {theme}</p><p>{themes}</p><ul>{rows}</ul>"
            return self.reply(body.encode(), "text/html", cookies=[f"theme={theme}"])
        page = inside(MIRROR / "pages", path.strip("/") + ".html")
        if page and page.is_file():
            body = page.read_bytes().replace(
                CUSTOM_CSS.encode() + b'"', f'{CUSTOM_CSS}?theme={theme}&amp;ref={ref}"'.encode()
            )
            cookies = [f"theme={theme}", f"ref={ref or 'local'}"]
            return self.reply(body, "text/html; charset=utf-8", cookies=cookies)
        target = inside(MIRROR, path)
        if target and target.is_file():
            kind = mimetypes.guess_type(target.name)[0] or "application/octet-stream"
            return self.reply(target.read_bytes(), kind)
        self.reply(b"not found", status=404)

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8391)
    parser.add_argument("--unraid", help="Unraid address that may save pages, such as https://tower.local")
    parser.add_argument("--host", action="append", default=[], help="extra host name to answer to")
    options = parser.parse_args()
    if options.unraid:
        url = urlsplit(options.unraid)
        Handler.unraid_origin = f"{url.scheme}://{url.netloc}".lower()
    Handler.host_names = {"localhost", *(name.lower() for name in options.host)}
    ThreadingHTTPServer((options.bind, options.port), Handler).serve_forever()
