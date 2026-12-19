import hashlib
import importlib.machinery
import importlib.util
import json
from pathlib import Path
import subprocess

from PIL import ImageCms

CLI = Path(__file__).resolve().parents[1] / "bin/kuwai"


def run(home, *args):
    return subprocess.run([CLI, "display", "profile", *args], capture_output=True, text=True,
                          env={"PATH": str(home) + ":/usr/bin:/bin", "HOME": str(home)}, timeout=10)


def setup(tmp_path, rows):
    ctl = tmp_path / "hyprctl"
    ctl.write_text("#!/bin/sh\n[ \"$1\" = repl ] || exit 1\ncat \"$HOME/targets\"\n")
    ctl.chmod(0o700)
    (tmp_path / "targets").write_text(json.dumps(rows))
    file = tmp_path / "display profile.icc"
    file.write_bytes(ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes())
    return file, tmp_path / ".local/share/kuwai-data/icc"


def test_import_validates_before_install_and_retains_previous(tmp_path):
    file, folder = setup(tmp_path, [["DP-3", "acer-unit1"], ["eDP-1", "panel"]])
    assert run(tmp_path, "check", file).returncode == 0
    assert not folder.exists()
    folder.mkdir(parents=True)
    target = folder / "acer-unit1.icc"
    target.write_bytes(b"old")
    for _ in range(2):
        result = run(tmp_path, "install", "DP-3", file)
        assert result.returncode == 0, result.stderr
        assert target.read_bytes() == file.read_bytes()
        assert target.with_suffix(".icc.previous").read_bytes() == b"old"
    assert not (folder / "panel.icc").exists()
    file.write_bytes(b"bad")
    assert run(tmp_path, "install", "DP-3", file).returncode == 2
    assert target.read_bytes() != b"bad"


def test_relocated_user_data_must_be_private_and_stay_within_home(tmp_path):
    file, folder = setup(tmp_path, [["eDP-1", "panel"]])
    folder.parent.parent.mkdir(parents=True)
    data = tmp_path / "Storage/.local/share/kuwai-data"
    data.mkdir(parents=True)
    folder.parent.symlink_to(data)
    data.chmod(0o777)
    assert run(tmp_path, "install", "eDP-1", file).returncode == 2
    data.chmod(0o700)
    assert run(tmp_path, "install", "eDP-1", file).returncode == 0
    assert (data / "icc/panel.icc").read_bytes() == file.read_bytes()
    (data / "icc").rename(data / "elsewhere")
    (data / "icc").symlink_to(data / "elsewhere")
    assert run(tmp_path, "install", "eDP-1", file).returncode == 2
    folder.parent.unlink()
    folder.parent.symlink_to(tmp_path.parent / ".local/share/kuwai-data")
    assert run(tmp_path, "verify", "--screen", "eDP-1").returncode == 2


def test_rejects_wrong_class_ambiguous_targets_and_symlinks(tmp_path):
    file, folder = setup(tmp_path, [["DP-3", "acer"], ["DP-4", "acer"], ["evil", "../bad"], ["eDP-1", "panel"]])
    for name in ("DP-3", "unknown", "evil"):
        assert run(tmp_path, "install", name, file).returncode == 2
    assert not folder.exists()
    folder.mkdir(parents=True)
    (folder / "panel.icc").symlink_to(file)
    assert run(tmp_path, "install", "eDP-1", file).returncode == 2
    file.write_bytes(ImageCms.ImageCmsProfile(ImageCms.createProfile("LAB")).tobytes())
    assert run(tmp_path, "check", file).returncode == 2


ICC = Path(__file__).resolve().parents[1] / "bin/kuwai-icc"
SRGB_MATRIX = ((0.4124564, 0.3575761, 0.1804375), (0.2126729, 0.7151522, 0.0721750), (0.0193339, 0.1191920, 0.9503041))


def load_icc():
    spec = importlib.util.spec_from_file_location("kuwai_icc", ICC, loader=importlib.machinery.SourceFileLoader("kuwai_icc", str(ICC)))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def ti3(gamma=None):
    def lin(c):
        return c ** gamma if gamma else (c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4)
    rows = []
    for r in (0, 25, 50, 75, 100):
        for g in (0, 50, 100):
            for b in (0, 50, 100):
                rgb = [lin(v / 100) for v in (r, g, b)]
                xyz = [100 * sum(SRGB_MATRIX[i][j] * rgb[j] for j in range(3)) + 0.05 for i in range(3)]
                rows.append(f"{r} {g} {b} {xyz[0]:.4f} {xyz[1]:.4f} {xyz[2]:.4f}")
    return ('CTI3\nLUMINANCE_XYZ_CDM2 "114.1 120.0 130.7"\nBEGIN_DATA_FORMAT\nRGB_R RGB_G RGB_B XYZ_X XYZ_Y XYZ_Z\n'
            "END_DATA_FORMAT\nBEGIN_DATA\n" + "\n".join(rows) + "\nEND_DATA\n")


def dict_tag(values):
    items = [(k.encode("utf-16-be"), v.encode("utf-16-be")) for k, v in values.items()]
    start, records, strings = 16 + 16 * len(items), b"", b""
    for key, value in items:
        for blob in (key, value):
            records += (start + len(strings)).to_bytes(4, "big") + len(blob).to_bytes(4, "big")
            strings += blob
    return b"dict" + bytes(4) + len(items).to_bytes(4, "big") + (16).to_bytes(4, "big") + records + strings


def with_tags(data, extra):
    count = int.from_bytes(data[128:132], "big")
    shift = 12 * len(extra)
    entries = [(data[132 + 12 * i:136 + 12 * i], int.from_bytes(data[136 + 12 * i:140 + 12 * i], "big") + shift,
                int.from_bytes(data[140 + 12 * i:144 + 12 * i], "big")) for i in range(count)]
    body = bytearray(data[132 + 12 * count:])
    table = 132 + 12 * (count + len(extra))
    for sig, blob in extra.items():
        while len(body) % 4:
            body += b"\0"
        entries.append((sig.encode(), table + len(body), len(blob)))
        body += blob
    out = bytearray(data[:128]) + (count + len(extra)).to_bytes(4, "big")
    out += b"".join(sig + off.to_bytes(4, "big") + size.to_bytes(4, "big") for sig, off, size in entries) + body
    out[0:4] = len(out).to_bytes(4, "big")
    out[84:100] = bytes(16)
    return bytes(out)


def edid(name="XV272U", serial="UNIT1"):
    raw = bytearray(128)
    raw[0:8] = b"\x00\xff\xff\xff\xff\xff\xff\x00"
    raw[8:10] = ((ord("A") - 64) << 10 | (ord("C") - 64) << 5 | (ord("R") - 64)).to_bytes(2, "big")
    raw[10:12] = (0x0742).to_bytes(2, "little")
    for base, tag, text in ((54, 0xFC, name), (72, 0xFF, serial)):
        raw[base + 3] = tag
        raw[base + 5:base + 18] = (text.encode() + b"\n").ljust(13, b" ")
    return bytes(raw)


def panel_env(tmp_path, raw):
    conn = tmp_path / "sys/class/drm/card1-DP-3"
    conn.mkdir(parents=True)
    (conn / "edid").write_bytes(raw)
    return {"PATH": str(tmp_path) + ":/usr/bin:/bin", "HOME": str(tmp_path), "KUWAI_ICC_SYS": str(tmp_path / "sys")}


def kuwai(env, *args):
    return subprocess.run([CLI, "display", "profile", *args], capture_output=True, text=True, env=env, timeout=30)


def test_ciede2000_matches_the_published_reference_pairs():
    icc = load_icc()
    assert round(icc.de2000((50, 2.6772, -79.7751), (50, 0, -82.7485)), 4) == 2.0425
    assert round(icc.de2000((50, -1.3802, -84.2814), (50, 0, -82.7485)), 4) == 1.0
    assert round(icc.de2000((2.0776, 0.0795, -1.135), (0.9033, -0.0636, -0.5514)), 4) == 0.9082


def test_verify_compares_a_fresh_measurement_with_the_profile_and_exits_on_drift(tmp_path):
    file, _ = setup(tmp_path, [])
    env = {"PATH": str(tmp_path) + ":/usr/bin:/bin", "HOME": str(tmp_path)}
    (tmp_path / "good.ti3").write_text(ti3())
    (tmp_path / "bad.ti3").write_text(ti3(gamma=2.7))
    good = kuwai(env, "verify", file, "--measurements", tmp_path / "good.ti3", "--json")
    assert good.returncode == 0, good.stderr
    m = json.loads(good.stdout)["measurement"]
    assert m["verdict"] == "fits" and m["mean_de2000"] < 0.5 and m["patches"] == 45
    assert m["white_cd_m2"] == 120.0 and 6400 < m["white_cct_k"] < 6600 and m["contrast"] > 1000
    assert m["in_sample"] is False
    bad = kuwai(env, "verify", file, "--measurements", tmp_path / "bad.ti3")
    assert bad.returncode == 1 and "Measure it again" in bad.stdout
    plain = kuwai(env, "verify", file)
    assert plain.returncode == 0 and "Accuracy: unmeasured" in plain.stdout


def test_verify_says_when_the_measurement_is_the_profiles_own_build_set(tmp_path):
    file, _ = setup(tmp_path, [])
    text = ti3()
    file.write_bytes(with_tags(file.read_bytes(), {"targ": b"text" + bytes(4) + text.encode() + b"\0"}))
    (tmp_path / "m.ti3").write_text(text)
    out = kuwai({"PATH": "/usr/bin:/bin", "HOME": str(tmp_path)}, "verify", file, "--measurements", tmp_path / "m.ti3")
    assert out.returncode == 0, out.stderr
    assert "checks its fit, not today's panel" in out.stdout


def test_verify_refuses_measurements_it_cannot_compare(tmp_path):
    file, _ = setup(tmp_path, [])
    env = {"PATH": "/usr/bin:/bin", "HOME": str(tmp_path)}
    lines = ti3().splitlines()
    (tmp_path / "few.ti3").write_text("\n".join(lines[:7] + lines[-1:]) + "\n")
    no_white = [l for l in lines if not l.startswith("100 100 100")]
    (tmp_path / "nowhite.ti3").write_text("\n".join(no_white) + "\n")
    (tmp_path / "cols.ti3").write_text("BEGIN_DATA_FORMAT\nRGB_R RGB_G RGB_B\nEND_DATA_FORMAT\n")
    for name, why in (("few", "at least 8"), ("nowhite", "no white patch"), ("cols", "XYZ_X")):
        out = kuwai(env, "verify", file, "--measurements", tmp_path / f"{name}.ti3")
        assert out.returncode == 2 and why in out.stderr, (name, out.stderr)


def test_panel_identity_comes_from_the_edid_and_guards_install(tmp_path):
    file, folder = setup(tmp_path, [["DP-3", "acer-unit1"]])
    raw = edid()
    env = panel_env(tmp_path, raw)
    same = tmp_path / "same.icc"
    same.write_bytes(with_tags(file.read_bytes(), {"meta": dict_tag({"EDID_md5": hashlib.md5(raw).hexdigest()})}))
    out = kuwai(env, "verify", same, "--screen", "DP-3", "--json")
    assert json.loads(out.stdout)["panel"]["match"] == "same", out.stderr
    unit = tmp_path / "unit.icc"
    unit.write_bytes(with_tags(file.read_bytes(), {"meta": dict_tag({"EDID_md5": "0" * 32, "EDID_model": "XV272U", "EDID_serial": "UNIT1"})}))
    assert json.loads(kuwai(env, "verify", unit, "--screen", "DP-3", "--json").stdout)["panel"]["match"] == "same"
    other = tmp_path / "other.icc"
    other.write_bytes(with_tags(file.read_bytes(), {"meta": dict_tag({"EDID_model": "XV272U", "EDID_serial": "UNIT2"})}))
    report = kuwai(env, "verify", other, "--screen", "DP-3")
    assert "another unit of this model" in report.stdout
    refused = kuwai(env, "install", "DP-3", other)
    assert refused.returncode == 2 and "--any-panel" in refused.stderr and not (folder / "acer-unit1.icc").exists()
    forced = kuwai(env, "install", "DP-3", other, "--any-panel")
    assert forced.returncode == 0 and "another unit" in forced.stdout
    assert (folder / "acer-unit1.icc").read_bytes() == other.read_bytes()
    bare = kuwai(env, "verify", file, "--screen", "DP-3", "--json")
    assert json.loads(bare.stdout)["panel"]["match"] == "unrecorded"
    model = tmp_path / "model.icc"
    model.write_bytes(with_tags(file.read_bytes(), {"meta": dict_tag({"EDID_model": "Other 27"})}))
    assert json.loads(kuwai(env, "verify", model, "--screen", "DP-3", "--json").stdout)["panel"]["match"] == "other"


def test_verify_of_the_installed_profile_finds_it_by_screen(tmp_path):
    file, folder = setup(tmp_path, [["DP-3", "acer-unit1"]])
    env = panel_env(tmp_path, edid())
    assert "No profile is installed for DP-3" in kuwai(env, "verify", "--screen", "DP-3").stderr
    assert kuwai(env, "install", "DP-3", file).returncode == 0
    out = kuwai(env, "verify", "--screen", "DP-3")
    assert out.returncode == 0 and "records no panel identity" in out.stdout
