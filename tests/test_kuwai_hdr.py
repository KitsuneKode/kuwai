"""Fixture tests ensuring bin/kuwai-hdr skips sleeping GPUs without opening their DRM nodes."""
import ctypes
import importlib.machinery
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def load_hdr():
    loader = importlib.machinery.SourceFileLoader("kuwai_hdr", str(ROOT / "bin/kuwai-hdr"))
    spec = importlib.util.spec_from_loader("kuwai_hdr", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class FakeDrm:
    def __init__(self, mod):
        self.mod = mod
        self._cids = (ctypes.c_uint32 * 1)(42)
        self._res = mod.Res(count_connectors=1, connectors=self._cids)
        self._conn = mod.Conn(connector_id=42, encoder_id=1, connector_type=10, connector_type_id=3, connection=1)
        self._pids = (ctypes.c_uint32 * 2)(1, 2)
        self._pvals = (ctypes.c_uint64 * 2)(9, 77)
        self._props = mod.Props(count_props=2, props=self._pids, prop_values=self._pvals)
        self._prop_cs = mod.Prop(prop_id=1, flags=0, name=b"Colorspace")
        self._prop_hdr = mod.Prop(prop_id=2, flags=0, name=b"HDR_OUTPUT_METADATA")
        raw = bytearray(24)
        raw[4] = 2
        raw[22:24] = (1000).to_bytes(2, "little")
        self._buf = ctypes.create_string_buffer(bytes(raw), len(raw))
        self._blob = mod.Blob(id=77, length=len(raw), data=ctypes.addressof(self._buf))

    def drmModeGetResources(self, _fd):
        return ctypes.pointer(self._res)

    def drmModeGetConnectorCurrent(self, _fd, _cid):
        return ctypes.pointer(self._conn)

    def drmModeObjectGetProperties(self, _fd, _cid, _kind):
        return ctypes.pointer(self._props)

    def drmModeGetProperty(self, _fd, pid):
        return ctypes.pointer(self._prop_cs if pid == 1 else self._prop_hdr)

    def drmModeGetPropertyBlob(self, _fd, _bid):
        return ctypes.pointer(self._blob)

    def drmModeFreeResources(self, _ptr):
        pass

    def drmModeFreeConnector(self, _ptr):
        pass

    def drmModeFreeObjectProperties(self, _ptr):
        pass

    def drmModeFreeProperty(self, _ptr):
        pass

    def drmModeFreePropertyBlob(self, _ptr):
        pass


def test_suspended_and_d3_cards_are_never_opened(tmp_path):
    mod = load_hdr()
    dev_dri = tmp_path / "dev/dri"
    sys_drm = tmp_path / "sys/class/drm"
    dev_dri.mkdir(parents=True)
    for name, status, state in [
        ("card0", "suspended", "D3cold"),
        ("card1", "active", "D3hot"),
        ("card2", "suspending", "D0"),
        ("card3", "active", "D0"),
    ]:
        (dev_dri / name).write_text("")
        p = sys_drm / name / "device/power"
        p.mkdir(parents=True)
        (p / "runtime_status").write_text(status + "\n")
        (sys_drm / name / "device/power_state").write_text(state + "\n")

    opened = []

    def fake_open(path, _flags):
        opened.append(Path(path).name)
        return 100 + len(opened)

    out = mod.scan(
        dev_dri=str(dev_dri),
        sys_drm=str(sys_drm),
        lib=FakeDrm(mod),
        opener=fake_open,
        closer=lambda _fd: None,
    )
    assert opened == ["card3"]
    assert out == {"DP-3": {"hdr": True, "eotf": "PQ", "maxNits": 1000, "colorspace": 9}}


def test_unreadable_blob_or_colorspace_alone_is_not_sdr():
    mod = load_hdr()
    for count in (1, 2):
        lib = FakeDrm(mod)
        lib._props.count_props = count
        lib._blob.length = 3
        out = {}
        mod.read_card("fake", out, lib, lambda *_: 1, lambda *_: None)
        assert not out
