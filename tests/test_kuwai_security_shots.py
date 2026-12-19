"""Screenshot secret flags are real (Luhn + card networks), explain themselves, can be dismissed or
trashed safely, and kuwai-sec-info reports them with keys, shell files and the stack, never a value."""
import importlib.util
import json
import os
import random
import sqlite3
import subprocess
from importlib.machinery import SourceFileLoader
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SHOTS = ROOT / "bin/kuwai-shots-index"
SEC = ROOT / "bin/kuwai-sec-info"
_loader = SourceFileLoader("kuwai_shots_index", str(SHOTS))
shots = importlib.util.module_from_spec(importlib.util.spec_from_loader("kuwai_shots_index", _loader))
_loader.exec_module(shots)

REAL_CARDS = [
    "4111 1111 1111 1111",
    "4012888888881881",
    "5555-5555-5555-4444",
    "5105105105105100",
    "2223003122003222",
    "378282246310005",
    "3714 496353 98431",
    "6011111111111117",
    "6011 0009 9013 9424",
]
NOT_CARDS = [
    "1733650000000000",
    "Order 1733650012345678",
    "4111111111111112",
    "5555555555554445",
    "9999 8888 7777 6666",
    "0000 0000 0000 0000",
    "4444444444444444",
    "378282246310006",
    "1234-5678-9012-3456",
    "41111111111111111111",
]


@pytest.mark.parametrize("text", REAL_CARDS)
def test_luhn_valid_card_numbers_are_caught(text):
    assert shots.secret_reasons(f"Pay with {text} today") == ["Card number"]


@pytest.mark.parametrize("text", NOT_CARDS)
def test_ids_timestamps_and_bad_checksums_are_not_cards(text):
    assert shots.secret_reasons(text) == []


def test_random_sixteen_digit_ids_outside_card_networks_never_flag():
    rng = random.Random(20261208)
    for _ in range(2000):
        n = rng.choice("13789") + "".join(rng.choice("0123456789") for _ in range(15))
        assert not shots.is_card_number(n), n


def test_reasons_name_each_rule_once():
    text = "AKIA" + "ABCDEFGHIJKLMNOP" + " sk-" + "a" * 30 + " gsk_" + "b" * 24 + " -----BEGIN RSA " + "PRIVATE KEY----- ghp_" + "c" * 30
    assert shots.secret_reasons(text) == ["API key", "GitHub token", "AWS key", "Private key"]
    assert shots.secret_reasons("eyJ" + "hbGciOiJIUzI1.eyJzdWIiOiIxMjM0.SflKxwRJSMeKKF2QT4") == ["JWT token"]
    assert shots.detect_secret("nothing here") is False


@pytest.fixture
def world(tmp_path):
    home = tmp_path / "home"
    pics = home / "Pictures"
    shot_dir = pics / "Screenshots"
    shot_dir.mkdir(parents=True)
    tools = tmp_path / "tools"
    tools.mkdir()
    runtime = tmp_path / "run"
    runtime.mkdir(mode=0o700)

    def tool(name, body):
        p = tools / name
        p.write_text("#!/bin/sh\n" + body)
        p.chmod(0o755)

    tool("tesseract", 'cat "$1.txt" 2>/dev/null\n')
    tool("gio", "exit 1\n")
    env = {
        "HOME": str(home),
        "PATH": f"{tools}:/usr/bin:/bin",
        "LANG": "C.UTF-8",
        "XDG_CACHE_HOME": str(home / ".cache"),
        "XDG_DATA_HOME": str(home / ".local/share"),
        "XDG_STATE_HOME": str(home / ".local/state"),
        "XDG_PICTURES_DIR": str(pics),
        "XDG_RUNTIME_DIR": str(runtime),
    }

    def shot(name, text, mtime=None):
        p = shot_dir / name
        p.write_bytes(b"not really a png")
        Path(str(p) + ".txt").write_text(text)
        if mtime:
            os.utime(p, (mtime, mtime))
        return p

    def run(*args, check=True):
        r = subprocess.run([str(SHOTS), *args], env=env, capture_output=True, text=True, timeout=30)
        if check:
            assert r.returncode == 0, r.stderr
        return r

    def secrets():
        return json.loads(run("secrets").stdout)

    return type("World", (), {"home": home, "dir": shot_dir, "tools": tools, "env": env, "shot": staticmethod(shot),
                              "run": staticmethod(run), "secrets": staticmethod(secrets), "tool": staticmethod(tool),
                              "db": home / ".cache/kuwai/shots-index.db"})


def test_clipboard_can_request_complete_indexed_text_without_expanding_previews(world):
    text = "word " * shots.OCR_PREVIEW_CAP + "last line"
    world.shot("long.png", text)
    world.run("index")
    assert json.loads(world.run("list").stdout)[0]["ocr"] == text[:shots.OCR_PREVIEW_CAP]
    assert json.loads(world.run("list", "--limit", "60", "--full-ocr").stdout)[0]["ocr"] == text


def test_index_flags_real_secrets_with_their_reason(world):
    card = world.shot("card.png", "Checkout\n4111 1111 1111 1111\nexp 12/29", 1_700_000_300)
    world.shot("order.png", "Order 1733650012345678 shipped", 1_700_000_200)
    token = world.shot("token.png", "export GH=ghp_" + "x" * 36, 1_700_000_100)
    assert json.loads(world.run("index").stdout)["indexed"] == 3
    got = world.secrets()
    assert [(g["name"], g["reason"]) for g in got] == [("card.png", "Card number"), ("token.png", "GitHub token")]
    assert all(g["exists"] and g["mtime"] > 0 for g in got)
    assert {g["path"] for g in got} == {os.path.realpath(card), os.path.realpath(token)}
    flagged = json.loads(world.run("search", "has:secret").stdout)
    assert {f["name"] for f in flagged} == {"card.png", "token.png"}


def test_dismiss_persists_across_reindex_and_rescan_until_the_file_changes(world):
    card = world.shot("card.png", "4111 1111 1111 1111", 1_700_000_000)
    world.run("index")
    assert json.loads(world.run("dismiss", str(card)).stdout) == {"ok": True, "path": os.path.realpath(card)}
    assert world.secrets() == []
    world.run("index")
    world.run("rescan-secrets")
    assert world.secrets() == []
    conn = sqlite3.connect(world.db)
    assert conn.execute("SELECT has_secret, secret_dismissed, secret_reason FROM shots").fetchone() == (0, 1, "Card number")
    conn.close()
    os.utime(card, (1_700_000_500, 1_700_000_500))
    world.run("index")
    assert [g["name"] for g in world.secrets()] == ["card.png"]


def test_old_databases_migrate_and_stale_false_positives_clear(world):
    order = world.shot("order.png", "Order 1733650012345678", 1_700_000_000)
    world.db.parent.mkdir(parents=True)
    conn = sqlite3.connect(world.db)
    conn.execute("CREATE TABLE shots (path TEXT PRIMARY KEY, mtime REAL, size INTEGER, title TEXT, ocr TEXT, has_secret INTEGER DEFAULT 0)")
    conn.execute("INSERT INTO shots VALUES (?, ?, ?, ?, ?, 1)", (os.path.realpath(order), 1_700_000_000, 16, "Order", "Order 1733650012345678"))
    conn.commit()
    conn.close()
    assert world.secrets() == []
    conn = sqlite3.connect(world.db)
    cols = {r[1] for r in conn.execute("PRAGMA table_info(shots)")}
    assert {"secret_reason", "secret_dismissed"} <= cols
    assert conn.execute("SELECT has_secret FROM shots").fetchone() == (0,)
    conn.close()


def test_rescan_reports_and_clears(world):
    world.shot("a.png", "sk-" + "k" * 30, 1_700_000_000)
    world.run("index")
    conn = sqlite3.connect(world.db)
    conn.execute("UPDATE shots SET ocr = 'just a receipt 1733650012345678', has_secret = 1")
    conn.commit()
    conn.close()
    assert json.loads(world.run("rescan-secrets").stdout) == {"rescanned": 1, "flagged": 0}
    assert world.secrets() == []


def test_secrets_prunes_missing_files(world):
    gone = world.shot("gone.png", "4111111111111111", 1_700_000_000)
    world.shot("kept.png", "AKIA" + "ABCDEFGHIJKLMNOP", 1_700_000_100)
    world.run("index")
    gone.unlink()
    assert [g["name"] for g in world.secrets()] == ["kept.png"]
    conn = sqlite3.connect(world.db)
    assert conn.execute("SELECT COUNT(*) FROM shots").fetchone() == (1,)
    conn.close()


def test_trash_moves_an_indexed_shot_to_the_xdg_trash(world):
    card = world.shot("card.png", "4111111111111111", 1_700_000_000)
    world.run("index")
    out = json.loads(world.run("trash", str(card)).stdout)
    assert out["ok"] is True
    assert not card.exists()
    trash = world.home / ".local/share/Trash"
    assert (trash / "files/card.png").read_bytes() == b"not really a png"
    info = (trash / "info/card.png.trashinfo").read_text()
    assert info.startswith("[Trash Info]\nPath=") and "card.png" in info and "DeletionDate=" in info
    assert world.secrets() == []
    conn = sqlite3.connect(world.db)
    assert conn.execute("SELECT COUNT(*) FROM shots").fetchone() == (0,)
    conn.close()


def test_trash_keeps_both_when_the_name_is_taken(world):
    first = world.shot("card.png", "4111111111111111", 1_700_000_000)
    world.run("index")
    world.run("trash", str(first))
    second = world.shot("card.png", "5555555555554444", 1_700_000_900)
    world.run("index")
    world.run("trash", str(second))
    files = sorted(p.name for p in (world.home / ".local/share/Trash/files").iterdir())
    assert files == ["card.2.png", "card.png"]


def test_trash_uses_gio_when_it_works(world):
    bin_trash = world.home / "gio-trash"
    bin_trash.mkdir()
    world.tool("gio", f'[ "$1" = trash ] && [ "$2" = -- ] && mv -- "$3" "{bin_trash}/"\n')
    card = world.shot("card.png", "4111111111111111", 1_700_000_000)
    world.run("index")
    world.run("trash", str(card))
    assert (bin_trash / "card.png").exists()
    assert not (world.home / ".local/share/Trash").exists()


def test_trash_refuses_anything_but_an_indexed_shot_inside_the_shot_folder(world):
    outside = world.home / "id_ed25519.png"
    outside.write_bytes(b"precious")
    link = world.dir / "link.png"
    link.symlink_to(outside)
    Path(str(link) + ".txt").write_text("4111111111111111")
    unindexed = world.dir / "fresh.png"
    world.shot("card.png", "4111111111111111", 1_700_000_000)
    world.run("index")
    unindexed.write_bytes(b"new")
    for target in (outside, link, unindexed, world.dir / ".." / "id_ed25519.png", world.dir, Path("/etc/passwd")):
        r = world.run("trash", str(target), check=False)
        assert r.returncode == 1, target
        assert json.loads(r.stdout) == {"ok": False}
    r = world.run("dismiss", str(outside), check=False)
    assert r.returncode == 1
    assert outside.read_bytes() == b"precious"
    assert unindexed.exists()
    assert not (world.home / ".local/share/Trash").exists()


def test_sec_info_reports_rich_safe_metadata(world, tmp_path):
    world.shot("card.png", "4111 1111 1111 1111", 1_700_000_000)
    world.shot("order.png", "Order 1733650012345678", 1_700_000_100)
    world.run("index")
    world.tool("ssh-add", 'printf "256 SHA256:uqitExQk1MYCpcq3GttDrqKLoHcPNUFijvSJ1lDoM7M work laptop (ED25519)\\n3072 SHA256:abc ci@runner (RSA)\\n"\n')
    world.tool("systemctl", 'case "$*" in *ufw.service*) echo active ;; *) echo inactive; exit 3 ;; esac\n')
    world.tool("ss", 'printf "LISTEN 0 128 0.0.0.0:22 0.0.0.0:* users:((\\"sshd\\",pid=1,fd=3))\\nLISTEN 0 128 127.0.0.1:631 0.0.0.0:*\\n"\n')
    world.tool("journalctl", "exit 0\n")
    proc = tmp_path / "proc"
    proc.mkdir()
    (proc / "meminfo").write_text("SwapTotal: 8000000 kB\nSwapFree: 100000 kB\n")
    manager = tmp_path / "manager.env"
    manager.write_text("PATH=/usr/bin\n")
    secret_value = "sk-live-" + "v" * 32
    (world.home / ".zshrc").write_text(f'export OPENAI_API_KEY="{secret_value}"\n')
    env = dict(world.env, KUWAI_PROC=str(proc), KUWAI_SYS=str(tmp_path / "sys"), KUWAI_MANAGER_ENV=str(manager),
               KUWAI_PACMAN_LOCAL=str(tmp_path / "pacman"))
    r = subprocess.run([str(SEC)], env=env, capture_output=True, text=True, timeout=60)
    assert r.returncode == 0, r.stderr
    assert secret_value not in r.stdout
    assert "4111" not in r.stdout
    info = json.loads(r.stdout)
    for key in ("firewall", "firewallActive", "polkitActive", "podmanRootless", "dockerActive", "exposedPorts",
                "secretShots", "sshKeys", "kernel", "tips"):
        assert key in info, key
    assert info["firewall"] == "ufw" and info["firewallActive"] is True
    assert info["exposedPorts"] == [{"proto": "tcp", "port": 22, "host": "0.0.0.0", "proc": "sshd"}]
    assert info["secretShots"] == 1
    assert [(s["name"], s["reason"]) for s in info["secretShotItems"]] == [("card.png", "Card number")]
    assert set(info["secretShotItems"][0]) == {"path", "name", "reason", "mtime"}
    assert info["sshKeys"] == 2
    assert info["sshKeyItems"] == [
        {"bits": 256, "fingerprint": "SHA256:uqitExQk1MYCpcq3GttDrqKLoHcPNUFijvSJ1lDoM7M", "comment": "work laptop", "type": "ED25519"},
        {"bits": 3072, "fingerprint": "SHA256:abc", "comment": "ci@runner", "type": "RSA"},
    ]
    assert info["shellSecrets"] == [{"name": "OPENAI_API_KEY", "file": str(world.home / ".zshrc"), "line": 1, "kind": "line", "movable": True}]
    assert {"level": "warn", "message": info["stackHealth"][0]["message"]} == info["stackHealth"][0]
    assert "swap almost full" in info["stackHealth"][0]["message"]
    assert all(row["level"] in ("ok", "warn", "bad") for row in info["stackHealth"])
    assert any("plain text" in t for t in info["tips"])


def test_sec_info_caps_items_and_skips_dismissed(world):
    for i in range(12):
        world.shot(f"s{i:02}.png", "AKIA" + "ABCDEFGHIJKLMNOP", 1_700_000_000 + i)
    world.run("index")
    world.run("dismiss", str(world.dir / "s11.png"))
    world.tool("ssh-add", "echo 'The agent has no identities.'; exit 1\n")
    world.tool("systemctl", "echo inactive; exit 3\n")
    world.tool("journalctl", "exit 0\n")
    r = subprocess.run([str(SEC)], env=world.env, capture_output=True, text=True, timeout=60)
    info = json.loads(r.stdout)
    assert info["secretShots"] == 11
    assert len(info["secretShotItems"]) == 10
    assert info["secretShotItems"][0]["name"] == "s10.png"
    assert info["sshKeys"] == 0 and info["sshKeyItems"] == []
    assert info["shellSecrets"] == []


def test_bulk_cleanup_keeps_fts_in_sync_across_batches():
    with sqlite3.connect(":memory:") as db:
        db.execute("create table shots(path text primary key)")
        db.execute("create virtual table shots_fts using fts5(path unindexed, ocr)")
        names = [("shot-" + str(i),) for i in range(1024)]
        db.executemany("insert into shots values(?)", names)
        db.executemany("insert into shots_fts values(?, 'match')", reversed(names))
        shots.remove_missing(db, {r[0] for r in names[1:]})
        assert db.execute("select path from shots").fetchall() == names[:1]
        assert db.execute("select path from shots_fts where shots_fts match 'match'").fetchall() == names[:1]
