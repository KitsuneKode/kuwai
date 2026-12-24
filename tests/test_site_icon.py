"""A web app gets the site's own icon, and only a real picture from a safe place."""
import importlib.machinery
import importlib.util
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "lib"))
import kuwai_site_icon as icons

PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 20
ICO = b"\x00\x00\x01\x00" + b"0" * 20


def site(pages):
    asked = []

    def get(url, limit):
        asked.append(url)
        if url not in pages:
            raise OSError("404")
        return pages[url], url
    get.asked = asked
    return get


def test_the_size_nearest_to_the_launcher_wins():
    page = b"""<link rel="shortcut icon" href="/small.ico"><link rel="icon" sizes="16x16 32x32" href="/32.png">
    <link rel="apple-touch-icon" sizes="180x180" href="/180.png"><link rel="icon" sizes="1024x1024" href="/big.png">"""
    get = site({"https://a.example/x": page, "https://a.example/180.png": PNG})
    assert icons.find("https://a.example/x", get) == (PNG, ".png")
    assert get.asked[1] == "https://a.example/180.png"


def test_the_manifest_is_read_and_a_mask_is_left_out():
    manifest = json.dumps({"icons": [{"src": "mono.png", "sizes": "256x256", "purpose": "monochrome"},
                                     {"src": "app.png", "sizes": "512x512"}]}).encode()
    get = site({"https://a.example/": b'<link rel=manifest href="/m/app.json">',
                "https://a.example/m/app.json": manifest, "https://a.example/m/app.png": PNG})
    assert icons.find("https://a.example/", get) == (PNG, ".png")
    assert "https://a.example/m/mono.png" not in get.asked


def test_a_site_that_names_none_is_asked_at_the_usual_places():
    get = site({"https://a.example/deep/page": b"<p>hi", "https://a.example/favicon.ico": ICO})
    assert icons.find("https://a.example/deep/page", get) == (ICO, ".ico")


@pytest.mark.parametrize("href", ["file:///etc/passwd", "http://192.168.1.1/a.png", "https://me:pw@a.example/a.png", "data:image/png;base64,AA"])
def test_a_link_to_somewhere_else_is_never_opened(href):
    get = site({"https://a.example/": f'<link rel="icon" href="{href}">'.encode(), href: PNG})
    assert icons.find("https://a.example/", get) is None
    assert href not in get.asked


@pytest.mark.parametrize("body", [b"<html>not found", b"<svg xmlns='http://www.w3.org/2000/svg'><script/></svg>", b""])
def test_only_a_real_picture_is_kept(body):
    get = site({"https://a.example/": b'<link rel="icon" href="/a.png">', "https://a.example/a.png": body})
    assert icons.find("https://a.example/", get) is None


def webapp(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    monkeypatch.setenv("KUWAI_WEBAPP_BROWSER", "chromium")
    loader = importlib.machinery.SourceFileLoader("kuwai_webapp_bin", str(ROOT / "bin/kuwai-webapp"))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader(loader.name, loader))
    loader.exec_module(mod)
    return mod


def test_the_icon_is_saved_named_and_removed_with_the_app(monkeypatch, tmp_path):
    mod = webapp(monkeypatch, tmp_path)
    monkeypatch.setattr(mod.kuwai_site_icon, "find", lambda url: (PNG, ".png"))
    out = mod.cmd_install("My App", "https://a.example/")
    saved = tmp_path / "kuwai-data/webapp-icons/my-app.png"
    assert saved.read_bytes() == PNG
    assert f"Icon={saved}\n" in Path(out["desktop"]).read_text()
    mod.cmd_remove("My App")
    assert not saved.exists()


def test_without_an_icon_the_app_is_still_added(monkeypatch, tmp_path):
    mod = webapp(monkeypatch, tmp_path)
    monkeypatch.setattr(mod.kuwai_site_icon, "find", lambda url: None)
    assert "Icon=web-browser\n" in Path(mod.cmd_install("My App", "https://a.example/")["desktop"]).read_text()
