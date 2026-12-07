"""Build the offline emoji bundle from the archived mobile source mapping."""
import hashlib
import json
import re
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from struct import unpack
from threading import Event
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, build_opener

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "docs/interfaces/emoji-static-mobile-2026-10-09.json"
MANIFEST = ROOT / "assets/weibo_emoji_baseline.json"
ASSETS = ROOT / "assets/weibo_emoji"
PNG = b"\x89PNG\r\n\x1a\n"
MAX_BYTES = 128 * 1024
stop = Event()


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def bundle(entry, existing):
    url = entry["source"]
    if url.startswith("//"):
        url = "https:" + url
    result = {
        "token": entry["token"],
        "url": url,
        "visible": entry["listed_in_current_mobile_picker_source"],
    }
    uri = urlsplit(url)
    if (
        uri.scheme != "https"
        or uri.netloc != "h5.sinaimg.cn"
        or not uri.path.startswith("/m/emoticon/icon/")
        or not uri.path.endswith(".png")
        or uri.query
        or uri.fragment
    ):
        raise ValueError("Unexpected CDN URL in archived baseline")
    previous = existing.get(result["token"], {})
    asset = previous.get("asset")
    if previous.get("url") == url and isinstance(asset, str) and re.fullmatch(
        r"assets/weibo_emoji/[a-f0-9]{64}\.png", asset
    ):
        try:
            cached = ROOT / asset
            if cached.stat().st_size <= MAX_BYTES:
                body = cached.read_bytes()
                if hashlib.sha256(body).hexdigest() == cached.stem:
                    result["asset"] = asset
                    return result
        except OSError:
            pass
    if stop.is_set():
        return result
    try:
        with build_opener(NoRedirect()).open(url, timeout=12) as response:
            body = response.read(MAX_BYTES + 1)
    except HTTPError as error:
        if error.code == 429:
            stop.set()
        return result
    except (URLError, TimeoutError, OSError):
        return result
    if not (
        24 <= len(body) <= MAX_BYTES
        and body.startswith(PNG)
        and body[12:16] == b"IHDR"
    ):
        return result
    width, height = unpack(">II", body[16:24])
    if not (1 <= width <= 512 and 1 <= height <= 512):
        return result
    return result, body


def main():
    source = json.loads(SOURCE.read_text(encoding="utf-8"))["entries"]
    try:
        previous = json.loads(MANIFEST.read_text(encoding="utf-8"))["entries"]
        existing = {entry["token"]: entry for entry in previous}
    except (OSError, ValueError, KeyError, TypeError):
        existing = {}
    ASSETS.mkdir(parents=True, exist_ok=True)
    entries = []
    with ThreadPoolExecutor(max_workers=4) as pool:
        for result in pool.map(lambda entry: bundle(entry, existing), source):
            if isinstance(result, tuple):
                entry, body = result
                name = hashlib.sha256(body).hexdigest() + ".png"
                (ASSETS / name).write_bytes(body)
                entry["asset"] = f"assets/weibo_emoji/{name}"
            else:
                entry = result
            entries.append(entry)
    temporary = MANIFEST.with_suffix(".json.tmp")
    temporary.write_text(
        json.dumps({"version": 1, "entries": entries}, ensure_ascii=False,
                   separators=(",", ":")) + "\n",
        encoding="utf-8",
    )
    temporary.replace(MANIFEST)
    print(json.dumps({
        "mapped": len(entries),
        "bundled": sum("asset" in entry for entry in entries),
        "unique_images": len({entry["asset"] for entry in entries if "asset" in entry}),
        "rate_limited": stop.is_set(),
    }))


if __name__ == "__main__":
    main()
