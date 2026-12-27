"""Finite, dependency-free checks for the deployable webpage."""
from __future__ import annotations

import hashlib
import json
import re
import struct
import zipfile
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit


ROOT = Path(__file__).resolve().parent
DIST = ROOT / "dist"
LOCAL_BROWSER_LOCK = ".generated/.abrams-build.lock"
COLLECTION_ZIP = "assets/guides/collectors-edition.zip"


def candidate_evidence(browser: Path, revision: str) -> dict:
    """Identify the frozen checkout separately from its original export inputs."""
    inventory = (browser / "BUNDLE.json").read_bytes()
    bundle = json.loads(inventory)
    outputs = {name: bundle["files"][".generated/godot/" + name]["sha256"] for name in (
        "index.js", "index.wasm", "index.pck", "index.icon.png",
        "index.audio.worklet.js", "index.audio.position.worklet.js")}
    # Earlier frozen inventories retained only the six exported output hashes.
    recipe = bundle.get("export_recipe")
    if "export_recipe" in bundle and (
            not isinstance(recipe, dict) or recipe.get("schema") != 1 or recipe.get("outputs") != outputs
            or any(not re.fullmatch("[0-9a-f]{64}", recipe.get(key, ""))
                   for key in ("builder_sha256", "sources_sha256"))):
        raise ValueError("Invalid browser export recipe")
    with zipfile.ZipFile(browser / ".generated/python-source.zip") as archive:
        members = {item.filename: hashlib.sha256(archive.read(item)).hexdigest()
                   for item in archive.infolist()}
        if not members or len(members) != len(archive.infolist()):
            raise ValueError("Expected unique observer members")
    return {"schema": 1, "revision": revision, "observer_members": members,
            "export_recipe": recipe, "export_outputs": outputs,
            "bundle_sha256": hashlib.sha256(inventory).hexdigest(), "files": bundle["files"]}


def read_pck_member(pck_path: Path, member: str) -> bytes:
    """Read a single unencrypted file from a Godot GDPC v2/v3/v4 pack."""
    target = member[6:] if member.startswith("res://") else member
    target = target.lstrip("/")
    total_size = pck_path.stat().st_size
    with pck_path.open("rb") as fh:
        header = fh.read(24)
        if len(header) < 24:
            raise ValueError(f"Truncated Godot PCK header: {pck_path.name}")
        magic, fmt_ver, _maj, _min, _patch, flags = struct.unpack("<4s5I", header)
        if magic != b"GDPC":
            raise ValueError(f"Invalid Godot PCK magic: {pck_path.name}")
        if flags & 1:
            raise ValueError(f"Encrypted Godot PCK directory is not supported: {pck_path.name}")
        if fmt_ver == 2:
            raw_base = fh.read(8)
            if len(raw_base) < 8:
                raise ValueError(f"Truncated Godot PCK v2 header: {pck_path.name}")
            (file_base,) = struct.unpack("<Q", raw_base)
            dir_offset = 96
        elif fmt_ver in (3, 4):
            raw_offsets = fh.read(16)
            if len(raw_offsets) < 16:
                raise ValueError(f"Truncated Godot PCK v{fmt_ver} header: {pck_path.name}")
            file_base, dir_offset = struct.unpack("<QQ", raw_offsets)
        else:
            raise ValueError(f"Unsupported Godot PCK format version {fmt_ver}: {pck_path.name}")
        if dir_offset > total_size - 4:
            raise ValueError(f"Out-of-bounds Godot PCK directory offset: {pck_path.name}")
        fh.seek(dir_offset)
        raw_count = fh.read(4)
        if len(raw_count) < 4:
            raise ValueError(f"Truncated Godot PCK file count: {pck_path.name}")
        (file_count,) = struct.unpack("<I", raw_count)
        rel_base = bool(flags & 2)
        for _ in range(file_count):
            raw_len = fh.read(4)
            if len(raw_len) < 4:
                raise ValueError(f"Truncated Godot PCK entry path length: {pck_path.name}")
            (path_len,) = struct.unpack("<I", raw_len)
            raw_path = fh.read(path_len)
            if len(raw_path) < path_len:
                raise ValueError(f"Truncated Godot PCK entry path: {pck_path.name}")
            entry_meta = fh.read(36)
            if len(entry_meta) < 36:
                raise ValueError(f"Truncated Godot PCK entry metadata: {pck_path.name}")
            offset, size, _md5, entry_flags = struct.unpack("<QQ16sI", entry_meta)
            entry_path = raw_path.rstrip(b"\x00").decode("utf-8")
            if entry_path.startswith("res://"):
                entry_path = entry_path[6:]
            entry_path = entry_path.lstrip("/")
            if entry_path == target:
                if entry_flags & 1:
                    raise ValueError(f"Encrypted Godot PCK member: {target}")
                if entry_flags & 2:
                    raise ValueError(f"Deleted Godot PCK member: {target}")
                actual_offset = file_base + offset if rel_base else offset
                if actual_offset > total_size or size > total_size - actual_offset:
                    raise ValueError(f"Out-of-bounds Godot PCK member: {target}")
                fh.seek(actual_offset)
                payload = fh.read(size)
                if len(payload) != size:
                    raise ValueError(f"Truncated Godot PCK member: {target}")
                return payload
    raise KeyError(f"Missing Godot PCK member: {target}")


def verify_tactical_and_menu_provenance(provenance: dict, browser: Path, repo_root: Path) -> list[str]:
    """Verify tactical_hud, tactical_roster and animated_menu provenance entries."""
    errors: list[str] = []
    hud_files = provenance.get("tactical_hud", {}).get("files") if isinstance(provenance.get("tactical_hud"), dict) else None
    roster_files = provenance.get("tactical_roster", {}).get("files") if isinstance(provenance.get("tactical_roster"), dict) else None
    if not isinstance(hud_files, dict) or not hud_files:
        errors.append("Asset provenance must list non-empty tactical_hud files")
    if not isinstance(roster_files, dict) or not roster_files:
        errors.append("Asset provenance must list non-empty tactical_roster files")
    pub_path = repo_root / "tools/package/web-publication.json"
    if not pub_path.is_file():
        if "tactical_hud" in provenance or "tactical_roster" in provenance:
            errors.append("Missing tools/package/web-publication.json for tactical provenance verification")
    else:
        pub_files = json.loads(pub_path.read_text()).get("files", {})
        for section, section_files in (("tactical_hud", hud_files), ("tactical_roster", roster_files)):
            if not isinstance(section_files, dict):
                continue
            for rel_path, record in section_files.items():
                published = pub_files.get(rel_path)
                if (not isinstance(record, dict) or not isinstance(published, dict) or
                        not record.get("set") or not record.get("sha256") or
                        published.get("set") != record.get("set") or
                        published.get("sha256") != record.get("sha256")):
                    errors.append(f"Provenance {section} entry differs from web-publication.json: {rel_path}")
    menu_prov = provenance.get("animated_menu")
    expected_pack = "dist/play/.generated/godot/index.pck"
    if not isinstance(menu_prov, dict) or menu_prov.get("packaged_in") != expected_pack:
        errors.append(f"Asset provenance animated_menu must point at {expected_pack}")
    else:
        mesh_sha = menu_prov.get("mesh_sha256")
        if not isinstance(mesh_sha, str) or not re.fullmatch(r"[0-9a-f]{64}", mesh_sha):
            errors.append("Asset provenance animated_menu mesh_sha256 must be a 64-hex SHA-256")
        else:
            pck_path = browser / ".generated/godot/index.pck"
            if not pck_path.is_file():
                errors.append("Missing browser bundle Godot pack: .generated/godot/index.pck")
            else:
                try:
                    pck_mesh = read_pck_member(pck_path, "assets/cover_blender_v1.json")
                except (KeyError, ValueError, OSError) as error:
                    errors.append(f"Failed to read animated_menu mesh from index.pck: {error}")
                else:
                    if hashlib.sha256(pck_mesh).hexdigest() != mesh_sha:
                        errors.append("Animated menu mesh in index.pck differs from recorded mesh_sha256")
            source_mesh = repo_root / "godot/assets/cover_blender_v1.json"
            if source_mesh.is_file() and hashlib.sha256(source_mesh.read_bytes()).hexdigest() != mesh_sha:
                errors.append("Source godot/assets/cover_blender_v1.json differs from recorded mesh_sha256")
    return errors


def browser_publication_files(browser: Path) -> set[str]:
    """Inventory public files while preserving the exact local build sentinel."""
    actual = {p.relative_to(browser).as_posix() for p in browser.rglob("*") if p.is_file()}
    lock = browser / LOCAL_BROWSER_LOCK
    if lock.is_symlink() or (lock.exists() and not lock.is_file()):
        raise ValueError("Invalid local browser build lock")
    if lock.is_file():
        actual.discard(LOCAL_BROWSER_LOCK)
    return actual


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids = set()
        self.refs = []
        self.scenarios = []
        self.briefs = []
        self.videos = []
        self.tracks = []
        self.metas = {}
        self.canonical = None
        self.errors = []
        self.text = []
        self.downloads = []
        self.web_options = []
        self.scenario_links = {}
        self.scenario_names = {}
        self.brief_titles = {}
        self.brief = None
        self.capture = None
        self.skip = 0

    def handle_data(self, data):
        if not self.skip:
            self.text.append(data)
            if self.downloads and self.downloads[-1][2]:
                self.downloads[-1][1].append(data)
            if self.capture:
                self.capture[3].append(data)

    def handle_endtag(self, tag):
        if tag in ("script", "style"):
            self.skip -= 1
        elif tag == "a" and self.downloads:
            self.downloads[-1][2] = False
        if self.capture and tag == self.capture[0]:
            _, target, key, parts = self.capture
            target[key] = re.sub(r"\s+", " ", "".join(parts)).strip()
            self.capture = None
        if tag == "article":
            self.brief = None

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if tag in ("script", "style"):
            self.skip += 1
        if tag == "a" and "download-button" in attrs.get("class", "").split():
            self.downloads.append([attrs.get("href", ""), [], True])
        if "web-option" in attrs.get("class", "").split():
            self.web_options.append((tag, attrs))
        if "id" in attrs:
            if attrs["id"] in self.ids:
                self.errors.append(f"Duplicate id: {attrs['id']}")
            self.ids.add(attrs["id"])
        if tag == "img" and "alt" not in attrs:
            self.errors.append(f"Missing image alt: {attrs.get('src')}")
        if "data-brief" in attrs:
            self.briefs.append(attrs["data-brief"])
        if tag == "video": self.videos.append(attrs)
        if tag == "track": self.tracks.append(attrs)
        if tag == "meta": self.metas[attrs.get("name", attrs.get("property"))] = attrs.get("content")
        if tag == "link" and attrs.get("rel") == "canonical": self.canonical = attrs.get("href")
        for key in ("href", "src", "poster"):
            if key in attrs:
                self.refs.append(attrs[key])
        for candidate in attrs.get("srcset", "").split(","):
            if candidate.strip():
                self.refs.append(candidate.split()[0])
        if "data-scenario" in attrs:
            self.scenarios.append(attrs["data-scenario"])
            # The picker link is the only copy of each mission's name the script reads.
            self.scenario_links[attrs["data-scenario"]] = attrs.get("href", "")
            self.capture = [tag, self.scenario_names, attrs["data-scenario"], []]
        if "data-brief" in attrs:
            self.brief = attrs["data-brief"]
        elif tag == "h3" and self.brief:
            self.capture = [tag, self.brief_titles, self.brief, []]

    def visible_text(self):
        return re.sub(r"\s+", " ", " ".join(self.text))


def dist_file(url):
    """Map a site URL or root-relative path (query and fragment ignored) to its dist file."""
    path = unquote(urlsplit(url).path).lstrip("/")
    if not path or path.endswith("/"):
        path += "index.html"
    return (DIST / path).resolve()


def token_matches(url):
    """A ?v= cache token must be the first 12 hex digits of the referenced file's SHA-256."""
    parts = urlsplit(url)
    if parts.scheme or parts.netloc:
        if parts.scheme != "https" or parts.netloc != "abramsremastered.com":
            return False
    file = dist_file(parts.path)
    if not file.is_relative_to(DIST):
        return False
    token = dict(part.split("=", 1) for part in parts.query.split("&") if "=" in part).get("v")
    return file.is_file() and token == hashlib.sha256(file.read_bytes()).hexdigest()[:12]


def id_references(node):
    if isinstance(node, dict):
        if set(node) == {"@id"}:
            yield node["@id"]
        for value in node.values():
            yield from id_references(value)
    elif isinstance(node, list):
        for value in node:
            yield from id_references(value)


def main():
    page = Page()
    html = (DIST / "index.html").read_text()
    page.feed(html)
    errors = page.errors
    if len(page.web_options) != 1 or page.web_options[0][0] != "a" or page.web_options[0][1].get("href") != "play/remaster.html":
        errors.append("The Web edition must link once to the packaged remaster")
    if not re.search(r'<a class="web-option"[^>]*>.*?original PC game folder.*?</a>', html, re.S):
        errors.append("The Web option must state its original-game requirement")
    # WCAG 2.5.3: the accessible name is the visible text, so the original-game
    # requirement is never hidden from assistive technology by a shorter name.
    for _, attrs in page.web_options:
        if "aria-label" in attrs or "aria-labelledby" in attrs:
            errors.append("The Web option's accessible name must be its visible text, with no aria-label or aria-labelledby")
    for ref in page.refs:
        url = urlsplit(ref)
        if url.scheme or url.netloc:
            if url.scheme != "https":
                errors.append(f"Unexpected external scheme: {ref}")
            continue
        if url.path:
            path = dist_file(ref)
            if not path.is_relative_to(DIST) or not path.is_file():
                errors.append(f"Missing or out-of-bound asset: {ref}")
            elif path == (DIST / "index.html").resolve() and url.fragment and url.fragment not in page.ids:
                errors.append(f"Missing section: {ref}")
        elif url.fragment and url.fragment not in page.ids:
            errors.append(f"Missing section: {ref}")
    # The page holds the only copy of the mission content: app.js reads each name
    # from its picker link, so the link and its brief must agree.
    if len(page.scenarios) != 8 or len(set(page.scenarios)) != 8:
        errors.append("The scenario picker must list eight distinct missions")
    for slug in page.scenarios:
        if page.scenario_links[slug] != f"assets/maps/manual-map-{slug}.webp" or not dist_file(page.scenario_links[slug]).is_file():
            errors.append(f"Missing scenario map: {slug}")
        if not page.scenario_names.get(slug) or page.scenario_names.get(slug) != page.brief_titles.get(slug):
            errors.append(f"Mission picker name differs from its brief: {slug}")
    if sorted(page.briefs) != sorted(set(page.scenarios)) or len(page.briefs) != 8:
        errors.append("All eight mission briefs must be in the delivered HTML")
    if (DIST / "scenarios.json").exists():
        errors.append("Mission content must not be duplicated outside the page: scenarios.json")
    provenance = json.loads((ROOT / "asset-provenance.json").read_text())
    browser = DIST / "play"
    raster_files = {str(p.relative_to(ROOT)) for p in DIST.rglob("*") if p.suffix in {".webp", ".jpg", ".png"} and not p.is_relative_to(browser)}
    if raster_files != {r["file"] for r in provenance["rasters"]}:
        errors.append("Raster provenance does not cover the served inventory")
    for row in provenance["rasters"] + provenance["media"] + provenance["documents"]:
        asset = ROOT / row["file"]
        if hashlib.sha256(asset.read_bytes()).hexdigest() != row["output_sha256"]:
            errors.append(f"Asset differs from recorded provenance: {asset.name}")
        # A changed source must fail until the served copy and its record are refreshed.
        # Sources under the ignored artifacts/ directory exist only locally; skip absent ones.
        source = ROOT.parent / row["source"] if row.get("source") else None
        if source and source.is_file() and hashlib.sha256(source.read_bytes()).hexdigest() != row.get("source_sha256"):
            errors.append(f"Served asset is stale against its changed source: {asset.name} ({row['source']})")
        sidecar = asset.with_suffix(asset.suffix + ".json")
        if asset.suffix == ".webp" and not sidecar.is_file():
            errors.append(f"Missing origin sidecar: {asset.name}")
        elif sidecar.is_file():
            recorded = re.findall(r"Source SHA-256: ([0-9a-f]{64})", json.loads(sidecar.read_text()).get("prompt", ""))
            if recorded and recorded != [row.get("source_sha256")]:
                errors.append(f"Origin sidecar names a different source: {asset.name}")
    for row in provenance["documents"]:
        if row["source_sha256"] != row["output_sha256"]:
            errors.append(f"Published document must be a verbatim copy of its source: {row['file']}")
    permitted = {".html", ".css", ".js", ".json", ".webp", ".jpg", ".png", ".svg", ".ttf", ".woff2", ".txt", ".mp4", ".vtt", ".xml", ".pdf"}
    for path in DIST.rglob("*"):
        if path.is_relative_to(browser):
            continue
        if path.is_symlink():
            errors.append(f"Symbolic link in publication artifact: {path.name}")
        elif path.is_file() and path.suffix not in permitted and path.name != "CNAME" and path != DIST / COLLECTION_ZIP:
            errors.append(f"Unexpected publication file: {path.name}")
    for forbidden in ("<iframe", "<audio"):
        if forbidden in html.lower():
            errors.append(f"Unexpected embedded media: {forbidden}")
    for path in DIST.rglob("*"):
        if path.name.upper() in {"ABRAMS.COM", "SIM.EXE"}:
            errors.append(f"Original game must not be bundled: {path.relative_to(DIST).as_posix()}")
    web_modes = set()
    if browser.is_symlink():
        errors.append("Symbolic link in browser bundle")
    bundle_path = browser / "BUNDLE.json"
    if not bundle_path.is_file():
        errors.append("The linked Web remaster bundle is missing")
    else:
        bundle = json.loads(bundle_path.read_text())
        files = bundle.get("files", {})
        try:
            actual = browser_publication_files(browser)
        except ValueError as error:
            errors.append(str(error))
            actual = set()
        if bundle.get("schema") != 1 or bundle.get("original_pc_files_included") is not False or actual != set(files) | {"BUNDLE.json"}:
            errors.append("The browser bundle differs from its publication inventory")
        for name, record in files.items():
            rel = Path(name)
            candidate = browser / rel
            path = candidate.resolve()
            if rel.is_absolute() or ".." in rel.parts or candidate.is_symlink() or not path.is_relative_to(browser) or not path.is_file() or path.is_symlink() or path.stat().st_size >= 100_000_000:
                errors.append(f"Unsafe browser bundle file: {name}")
            elif record != {"bytes": path.stat().st_size, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}:
                errors.append(f"Browser bundle hash mismatch: {name}")
            if any(part.lower() in {"game", "genesis"} for part in rel.parts[:-1]) or rel.name.upper() in {"ABRAMS.COM", "SIM.EXE"}:
                errors.append(f"Original game file in browser bundle: {name}")
        if any(p.is_symlink() for p in browser.rglob("*")):
            errors.append("Symbolic link in browser bundle")
        # asset-provenance.json points here rather than listing each bundle file.
        pointer = provenance.get("browser_bundle", {})
        manifest_name = ".generated/remaster-assets.json"
        if (pointer.get("directory"), pointer.get("inventory"), pointer.get("asset_manifest")) != ("dist/play", "dist/play/BUNDLE.json", "dist/play/" + manifest_name):
            errors.append("Asset provenance must point at the browser bundle's own inventory")
        elif manifest_name not in files:
            errors.append("The browser bundle must list its remaster asset manifest")
        else:
            parts = json.loads((browser / manifest_name).read_text()).get("parts", [])
            if not parts or any(files.get(f".generated/{part.get('name')}") != {"bytes": part.get("bytes"), "sha256": part.get("sha256")} for part in parts):
                errors.append("Remaster asset parts differ from the browser bundle inventory")
        errors.extend(verify_tactical_and_menu_provenance(provenance, browser, ROOT.parent))
        remaster_page = (browser / "remaster.html").read_text()
        for name, anchor in [("restored-manual.pdf", "web-manual"), ("collectors-edition.pdf", "web-collection"),
                             ("collectors-edition.zip", "web-collection-zip")]:
            path = f"assets/guides/{name}"
            links = re.findall(r'<a\b[^>]*href="\.\./(' + re.escape(path) + r'[^"]*)"[^>]*>', remaster_page)
            if (len(links) != 2 or not all(map(token_matches, links))
                    or f'id="{anchor}" href="../{path}?' not in remaster_page):
                errors.append(f"Browser setup and play must link to the current {name}")
        if 'id="game-folder"' not in remaster_page or 'webkitdirectory' not in remaster_page:
            errors.append("Browser remaster must require a local PC game folder")
        source_name = ".generated/web-core-corresponding-source.tar.gz"
        if source_name not in files or f'href="{source_name}"' not in remaster_page:
            errors.append("Modified Web core must have linked corresponding source")
        if 'THIRD_PARTY.txt' not in files or 'href="THIRD_PARTY.txt"' not in remaster_page:
            errors.append("Browser engine and Python dependency notices must be linked")
        # The bridge worker spawns core_worker.mjs, and the reconstructed
        # lettering ships IBM Plex, whose OFL text must travel with it.
        for required in ("core_worker.mjs", "LICENSES/IBM-Plex-OFL.txt"):
            if required not in files:
                errors.append(f"The browser bundle must include {required}")
        # Homepage mode names come from the linked Web edition's Graphics menu,
        # without its parenthetical qualifiers ("EGA Upscaled (original colours)").
        menu = re.search(r'<select id="web-graphics">(.*?)</select>', remaster_page, re.S)
        web_modes = {re.sub(r"\s*\(.*\)$", "", label.strip()) for label in re.findall(r"<option[^>]*>([^<]*)</option>", menu[1])} if menu else set()
        listed = re.search(r'<span data-modes="web">([^<]*)</span>', html)
        if not web_modes or not listed or set(re.split(r",\s*|\s+and\s+", listed[1].strip())) != web_modes:
            errors.append("The homepage's Web edition mode list must match the Web edition's Graphics menu")
        for mode in re.findall(r'<label for="mode-\w+">([^<]+)</label>', html):
            if mode not in web_modes:
                errors.append(f"Comparison mode label is not a Web edition mode: {mode}")
        for mode, text in re.findall(r'<span data-mode="([^"]*)">([^<]*)</span>', html):
            if mode not in web_modes or mode not in text:
                errors.append(f"Gallery caption must name a Web edition mode: {text}")
        # Only Genesis mode needs the ROM; the FAQ names the ROM-free modes of each
        # edition so Web labels and the current native release are never mixed unqualified.
        faq = re.search(r"<summary>Do I need the Genesis ROM\?</summary><p>(.*?)</p>", html, re.S)
        native_alpha = re.search(r"^VERSION\s*=\s*['\"]0\.1\.0-alpha\.(\d+)['\"]", (ROOT.parent / "tools/standalone/build.py").read_text(), re.M)
        native_label = f"Alpha&nbsp;{native_alpha[1]}" if native_alpha else None
        if not faq or not native_label or "Web edition" not in faq[1] or native_label not in faq[1] or any(
                not re.search(rf"\b{re.escape(mode)}\b(?! Upscaled)", faq[1]) for mode in web_modes - {"Genesis"}):
            errors.append("The Genesis ROM FAQ must name each edition's ROM-free modes")
    for stale in ("Four graphics modes", "of the four graphics modes"):
        if stale in html:
            errors.append(f"Stale graphics-mode count: {stale}")
    if len(page.videos) != 1:
        errors.append("Expected one requested project trailer")
    else:
        video = page.videos[0]
        if any(key not in video for key in ("controls", "playsinline")) or "muted" in video or "autoplay" in video or video.get("preload") != "auto":
            errors.append("Trailer must use unmuted, user-controlled playback with automatic preload")
    if len(page.tracks) != 1 or page.tracks[0].get("kind") != "captions":
        errors.append("The trailer needs its English caption track")
    else:
        movie = next(r for r in provenance["media"] if r["file"].endswith(".mp4"))
        expected_default = not movie.get("captions_burned_in", False)
        if ("default" in page.tracks[0]) != expected_default:
            errors.append("Native caption default must avoid duplicating captions already in the movie")
    media_files = {str(p.relative_to(ROOT)) for p in DIST.rglob("*") if p.suffix in {".mp4", ".vtt"}}
    if media_files != {r["file"] for r in provenance["media"]}:
        errors.append("Unexpected media in static publication")
    if (DIST / "CNAME").read_text().strip() != "abramsremastered.com":
        errors.append("CNAME must match the requested domain")
    if "Starts muted" in html or "Download the trailer" in html or "nodownload" in html:
        errors.append("Trailer download controls must remain native to the player")
    documents = {str(p.relative_to(ROOT)) for p in DIST.rglob("*") if p.suffix in {".pdf", ".zip"}
                 and not p.is_relative_to(browser)}
    expected_documents = {"dist/assets/guides/field-guide.pdf", "dist/assets/guides/keyboard-controls.pdf",
                          "dist/assets/guides/restored-manual.pdf", "dist/assets/guides/collectors-edition.pdf",
                          "dist/" + COLLECTION_ZIP}
    if documents != {r["file"] for r in provenance["documents"]} or documents != expected_documents:
        errors.append("Expected the two guides, DOS manual, collector’s book and complete ZIP")
    reference_block = re.search(r'<div class="reference-downloads".*?</div>', html, re.S)
    if not reference_block:
        errors.append("Missing prominent player-reference download buttons")
    else:
        references = Page()
        references.feed(reference_block[0])
        expected_links = {name.removeprefix("dist/") for name in expected_documents}
        if (len(references.refs) != len(expected_links) or {urlsplit(r).path for r in references.refs} != expected_links
                or reference_block[0].count('download=') != len(expected_links)):
            errors.append("Reference buttons must download all five publications")
        for path, pages in [("assets/guides/restored-manual.pdf", 48), ("assets/guides/collectors-edition.pdf", 116),
                            (COLLECTION_ZIP, None)]:
            asset = DIST / path
            button = re.search(r'<a\b[^>]*href="' + re.escape(path) + r'[^"]*"[^>]*>.*?</a>', reference_block[0], re.S)
            if (not button or not asset.is_file() or f"{asset.stat().st_size / 1e6:.1f}&nbsp;MB" not in button[0]
                    or (pages and (len(re.findall(rb"/Type\s*/Page\b", asset.read_bytes())) != pages
                                   or f"{pages} pages" not in button[0]))):
                errors.append(f"Page count or size label is out of date for {path}")
    with zipfile.ZipFile(DIST / COLLECTION_ZIP) as archive:
        book = "Abrams Battle Tank/Abrams-Battle-Tank-Collectors-Edition.pdf"
        if archive.read(book) != (DIST / "assets/guides/collectors-edition.pdf").read_bytes():
            errors.append("The book inside the collection must match the standalone PDF")
    # Refreshed PDFs and trailer media need a new cache token, or browsers keep serving stale files.
    for ref in page.refs:
        parts = urlsplit(ref)
        is_local = (not parts.scheme and not parts.netloc) or (parts.scheme == "https" and parts.netloc == "abramsremastered.com")
        if is_local and parts.path.lower().endswith((".pdf", ".zip", ".vtt", ".mp4")) and not token_matches(ref):
            errors.append(f"Asset cache token must be the file's own hash: {ref}")
    # Stated field-guide size and page count must follow the published file.
    guide = (DIST / "assets/guides/field-guide.pdf").read_bytes()
    size_label = f"{len(guide) / 1e6:.1f}"
    guide_links = re.findall(r'<a\b[^>]*\bhref="assets/guides/field-guide\.pdf(?:\?[^"]*)?"[^>]*>.*?</a>', html, re.S)
    stated_sizes = [m for link in guide_links for m in re.findall(r"(\d+\.\d)(?:&nbsp;|\s)MB", link)]
    if not stated_sizes:
        errors.append("Missing field guide size label")
    for stated in stated_sizes:
        if stated != size_label:
            errors.append(f"Field guide size label {stated} MB must read {size_label} MB")
    pages = len(re.findall(rb"/Type\s*/Page[^s]", guide))
    stated_pages = re.findall(r"(\d+) illustrated pages", html)
    if not stated_pages:
        errors.append("Missing field guide page count")
    for stated in stated_pages:
        if int(stated) != pages:
            errors.append(f"Field guide page count {stated} must read {pages}")
    for favicon in ('href="favicon.svg"', 'href="favicon-32.png"', 'href="apple-touch-icon.png"'):
        if favicon not in html:
            errors.append("Missing star favicon format: " + favicon)
    star = ET.parse(DIST / "favicon.svg").getroot()
    if not star.findall("{http://www.w3.org/2000/svg}circle") or not star.findall("{http://www.w3.org/2000/svg}path"):
        errors.append("Favicon must retain the black disc and white star")
    canonical = "https://abramsremastered.com/"
    if page.canonical != canonical or page.metas.get("og:url") != canonical:
        errors.append("Canonical and sharing URLs must match the published project path")
    for key in ("description", "og:title", "og:description", "og:image", "og:image:alt", "twitter:card", "twitter:image"):
        if not page.metas.get(key): errors.append(f"Missing search/sharing metadata: {key}")
    blocks = re.findall(r'<script type="application/ld\+json">(.*?)</script>', html, re.S)
    if len(blocks) != 1: errors.append("Expected one structured metadata graph")
    else:
        graph = json.loads(blocks[0])["@graph"]
        video_schema = next(r for r in graph if r["@type"] == "VideoObject")
        movie = next(r for r in provenance["media"] if r["file"].endswith(".mp4"))
        expected_url = canonical + "assets/video/abrams-fan-remaster-trailer.mp4?v=" + movie["output_sha256"][:12]
        if video_schema["duration"] != f"PT{movie['duration_seconds']:g}S" or video_schema["contentUrl"] != expected_url or page.metas.get("og:video") != expected_url:
            errors.append("Trailer metadata does not match the accepted media")
        if "aggregateRating" in blocks[0] or "review" in blocks[0]: errors.append("Unsubstantiated ratings in metadata")
        node_ids = {node.get("@id") for node in graph}
        for reference in id_references(graph):
            if reference not in node_ids:
                errors.append(f"Structured metadata references a missing node: {reference}")
    sitemap = ET.parse(DIST / "sitemap.xml")
    sm, smv, smi = "{http://www.sitemaps.org/schemas/sitemap/0.9}", "{http://www.google.com/schemas/sitemap-video/1.1}", "{http://www.google.com/schemas/sitemap-image/1.1}"
    if sitemap.findtext(f".//{sm}loc") != canonical:
        errors.append("Sitemap URL mismatch")
    for loc in [e.text for e in sitemap.iter(f"{sm}loc")] + [e.text for e in sitemap.iter(f"{smi}loc")]:
        target = dist_file(loc)
        if urlsplit(loc).netloc == "abramsremastered.com" and (not target.is_relative_to(DIST) or not target.is_file()):
            errors.append(f"Sitemap lists a missing file: {loc}")
    if len(blocks) == 1:
        sitemap_video = {key: sitemap.findtext(f".//{smv}{key}") for key in ("thumbnail_loc", "content_loc", "publication_date", "description")}
        if sitemap_video != {"thumbnail_loc": video_schema["thumbnailUrl"][0], "content_loc": video_schema["contentUrl"],
                             "publication_date": video_schema["uploadDate"][:10], "description": video_schema["description"]}:
            errors.append("Sitemap video entry differs from the structured trailer metadata")
        posters = [page.videos[0].get("poster", "") if page.videos else "", page.metas.get("og:image", ""), page.metas.get("twitter:image", ""),
                   video_schema["thumbnailUrl"][0], sitemap_video["thumbnail_loc"] or ""]
        for poster in posters:
            if not token_matches(poster):
                errors.append(f"Poster cache token must be the poster file's own hash: {poster}")
    for name, text in (("index.html", html), ("PRODUCT.md", (ROOT / "PRODUCT.md").read_text())):
        if any(private in text for private in ("currently private", "Downloads require repository access", "requires repository access", "GitHub is private")):
            errors.append(f"Private-only copy in the authorized public site: {name}")
    visible = page.visible_text()
    preservation = "An independent, noncommercial fan preservation project."
    fan_notice = ("Not affiliated with, endorsed by or sponsored by Dynamix, "
                  "Electronic Arts or the original game’s rights holders.")
    if f'<p class="hero-requirement">{preservation}</p>' not in html:
        errors.append("The homepage hero must display the approved fan-preservation statement")
    if '<p class="hero-requirement">Requires your own copy of <em>Abrams Battle Tank</em> for PC.</p>' not in html:
        errors.append("The homepage hero must require the player's own Abrams Battle Tank PC copy")
    endcard = re.search(r'\[End card:([^\]]+)\]', html)
    for statement in (preservation, "Free of charge. Your own original PC game is required.", fan_notice):
        if not endcard or statement not in endcard[1]:
            errors.append(f"The descriptive trailer transcript must include: {statement}")
    # Keep the approved full notice identical on the public page and in the source notice.
    notice = (ROOT.parent / "NOTICE.md").read_text()
    approved_notice = (
        "Abrams Battle Tank Fan Remaster is an independent, noncommercial fan preservation project for experimentation, education and research. The remaster is provided free of charge. Playing requires your own supported copy of the original PC game. Neither the original game nor the optional Sega Genesis ROM is included.",
        "Abrams Battle Tank was developed by Dynamix and published by Electronic Arts. Original copyrights, trademarks and other rights remain with their respective holders. This project is unofficial and is not affiliated with, endorsed by or sponsored by Dynamix, Electronic Arts or the original game’s rights holders.",
        "Licences for the remaster’s own contributions do not grant rights in the original game or third-party material.",
    )
    footer = html.split('<footer class="site-footer section-shell">', 1)[-1]
    for paragraph in approved_notice:
        if f"<p>{paragraph}</p>" not in footer or paragraph not in notice:
            errors.append("The footer and NOTICE.md must retain the approved full project notice")
    for commitment in ("Original game by Dynamix", "Published by Electronic Arts", "Fan Remastered by Nell Watson", "Dedicated to the memory of",
                       "David “Ming” Kenny", "original PC game", "optional", "neither"):
        if commitment not in visible:
            errors.append(f"Brand commitment missing from visible text: {commitment}")
    if not re.search(r'<img[^>]*\ssrc="[^"]*abrams-cover-remastered', html):
        errors.append("The remastered box art must stay on the page")
    for href, text, _ in page.downloads:
        release = re.search(r"releases/download/v0\.1\.0-alpha\.(\d+)", href)
        if release and f"alpha {release[1]}" not in re.sub(r"\s+", " ", " ".join(text)):
            errors.append(f"Download label must name its alpha: {href}")
    if any("macOS" in href and "v0.1.0-alpha.2/" in href for href, _, _ in page.downloads):
        errors.append("The macOS download must be a notarized build (alpha.6), not alpha.2")
    # The notarized alpha.4, alpha.5 and alpha.6 Mac apps have Tab fast forward, in-app guides and Gatekeeper approval.
    for stale in ("the macOS alpha uses the Session menu", "Windows and Linux builds also open them in the app", "not yet notarized"):
        if stale in visible:
            errors.append(f"Stale alpha.2 macOS qualifier still shown: {stale}")
    robots = DIST / "robots.txt"
    if not robots.is_file() or "Sitemap: https://abramsremastered.com/sitemap.xml" not in robots.read_text():
        errors.append("robots.txt must point at the sitemap")
    missing = DIST / "404.html"
    if not missing.is_file():
        errors.append("Missing branded 404 page")
    else:
        not_found = Page()
        not_found.feed(missing.read_text())
        errors += [f"404.html: {error}" for error in not_found.errors]
        if "noindex" not in (not_found.metas.get("robots") or "") or not_found.canonical:
            errors.append("404.html must be noindex without a canonical URL")
        for ref in not_found.refs:
            url = urlsplit(ref)
            if url.scheme or url.netloc:
                if url.scheme != "https":
                    errors.append(f"404.html: unexpected external scheme: {ref}")
            elif not url.path.startswith("/"):
                errors.append(f"404.html must use root-absolute URLs: {ref}")
            elif not dist_file(ref).is_relative_to(DIST) or not dist_file(ref).is_file():
                errors.append(f"404.html: missing asset: {ref}")
            elif url.fragment and url.fragment not in page.ids:
                errors.append(f"404.html: missing section: {ref}")
    llms = DIST / "llms.txt"
    if not llms.is_file():
        errors.append("Missing llms.txt")
    else:
        facts = llms.read_text()
        for fact in ("Fan Remastered by Nell Watson", "Dynamix", "Electronic Arts", "Ming"):
            if fact not in facts:
                errors.append(f"llms.txt omits: {fact}")
        if "not included" not in facts and "neither" not in facts:
            errors.append("llms.txt must say the original games are not included")
        web_line = re.search(r"Graphics modes, Web edition: (.*)", facts)
        if not web_line or not web_modes or any(not re.search(rf"\b{re.escape(mode)}\b(?! Upscaled)", web_line[1]) for mode in web_modes):
            errors.append("llms.txt must list the Web edition's graphics modes")
        for fragment in re.findall(r"https://abramsremastered\.com/#([\w-]+)", facts):
            if fragment not in page.ids:
                errors.append(f"llms.txt links a missing section: #{fragment}")
    if errors:
        raise SystemExit("\n".join(errors))
    print(f"PASS: {len(page.refs)} links/assets incl. srcset variants, 8 scenarios, {len(provenance['rasters'])} image origins, captioned user-controlled trailer, search metadata, robots, branded 404, llms.txt and brand guard; isolated static artifact")


if __name__ == "__main__":
    main()
