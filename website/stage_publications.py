"""Move the large collector downloads off Pages, retaining the verified local guide."""
import hashlib
import json
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1]
dist = root / "website/dist"
revision = sys.argv[1]
if not re.fullmatch("[0-9a-f]{40}", revision):
    raise ValueError("Expected the deployed Git commit")
for filename in ("collectors-edition.pdf", "collectors-edition.zip"):
    name = "assets/guides/" + filename
    source = "docs/player-reference/" + filename
    if (dist / name).read_bytes() != (root / source).read_bytes():
        raise ValueError(f"Download differs from {source}")
    url = f"https://raw.githubusercontent.com/NellInc/Abrams/{revision}/{source}"
    for file, prefix, count in [
        ("index.html", "", 1 if filename.endswith(".zip") else 2),
        ("llms.txt", "https://abramsremastered.com/", 1),
        ("play/remaster.html", "../", 2),
    ]:
        page = dist / file
        text = page.read_text(encoding="utf-8")
        if text.count(prefix + name) != count:
            raise ValueError(f"Unexpected links to {name} in {page}")
        text = text.replace(prefix + name, url)
        if file == "index.html":
            text = text.replace(f'href="{url}', f'target="_blank" rel="noopener" href="{url}')
        page.write_text(text, encoding="utf-8")
    (dist / name).unlink()

sitemap = dist / "sitemap.xml"
xml, count = re.subn(r"<url>\s*<loc>https://abramsremastered\.com/assets/guides/collectors-edition\.pdf</loc>\s*<lastmod>[^<]+</lastmod>\s*</url>", "", sitemap.read_text())
if count != 1:
    raise ValueError("Unexpected collector sitemap entry")
sitemap.write_text(xml)
manifest = dist / "play/BUNDLE.json"
bundle = json.loads(manifest.read_bytes())
html = (dist / "play/remaster.html").read_bytes()
bundle["files"]["remaster.html"] = {"bytes": len(html), "sha256": hashlib.sha256(html).hexdigest()}
manifest.write_text(json.dumps(bundle, indent=2, sort_keys=True) + "\n")
if sum(p.stat().st_size for p in dist.rglob("*") if p.is_file()) >= 1024**3:
    raise ValueError("Pages artifact exceeds 1 GiB")
