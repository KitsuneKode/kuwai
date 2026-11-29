import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
EXPECTED = {
    "Geist-Regular.ttf": "Kuwai Geist 400",
    "Geist-Medium.ttf": "Kuwai Geist 500",
    "Geist-SemiBold.ttf": "Kuwai Geist 600",
    "Geist-Bold.ttf": "Kuwai Geist 700",
    "GeistMono-Regular.ttf": "Kuwai Geist Mono 400",
    "GeistMono-Medium.ttf": "Kuwai Geist Mono 500",
}


def family(path):
    data = Path(path).read_bytes()
    _, num_tables = struct.unpack_from(">IH", data, 0)
    name_offset = None
    for idx in range(num_tables):
        tag, _, offset, _ = struct.unpack_from(">4sIII", data, 12 + idx * 16)
        if tag == b"name":
            name_offset = offset
            break
    if name_offset is None:
        return ""
    _, count, string_offset = struct.unpack_from(">HHH", data, name_offset)
    strings_base = name_offset + string_offset
    fallback = ""
    for idx in range(count):
        platform_id, _, _, name_id, length, rec_offset = struct.unpack_from(
            ">HHHHHH", data, name_offset + 6 + idx * 12
        )
        if name_id not in (1, 16):
            continue
        raw = data[strings_base + rec_offset : strings_base + rec_offset + length]
        encoding = "utf-16-be" if platform_id in (0, 3) else "latin-1"
        value = raw.decode(encoding, errors="replace")
        if name_id == 16 and value:
            return value
        if name_id == 1 and not fallback and value:
            fallback = value
    return fallback


def test_bundled_geist_weights_are_family_separated():
    directory = ROOT / "shell/assets/fonts"
    assert sorted(EXPECTED) == sorted(p.name for p in directory.glob("*.ttf"))
    for file, want in EXPECTED.items():
        assert family(directory / file) == want


def test_geist_license_and_notice_are_present():
    license_text = (ROOT / "shell/assets/fonts/OFL.txt").read_text(errors="replace")
    assert "SIL OPEN FONT LICENSE" in license_text.upper()
    assert "Geist" in (ROOT / "NOTICE.md").read_text()


def test_typography_settings_have_live_defaults_and_enums():
    schema = json.loads((ROOT / "shell/config/settings-schema.json").read_text())
    entries = {entry["key"]: entry for entry in schema["settings"]}
    assert entries["fontProfile"]["default"] == "auto"
    assert entries["fontProfile"]["enum"] == ["auto", "sf-rounded", "sf", "geist", "inter", "system"]
    assert entries["clockFont"]["enum"] == ["auto", "sf-rounded", "geist", "sf-display"]
    assert entries["monoFont"]["enum"] == ["auto", "sf-mono", "geist-mono", "monolisa", "dank-mono", "jetbrains", "maple", "iosevka"]
    assert all(entries[key]["restartScope"] == "live" for key in ("fontProfile", "clockFont", "monoFont"))
