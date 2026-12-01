"""Every shader pack compiles for every GL the shell can get.

Qt draws a ShaderEffect with whichever GLSL its context speaks. On this
machine's NVIDIA EGL context that is GLSL ES 1.00, where integer min() does
not exist: voxring.frag's min(int, int) failed there from 27 Nov 2026, so the
dictation ring drew nothing while the rehearsal (Mesa, GLSL 1.50) pictured it
fine. Each pack is also what its .frag builds today, so a fix can't ship with a
stale pack.
"""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SHADERS = ROOT / "shell" / "shaders"
QSB = shutil.which("qsb") or next((p for p in ("/usr/lib/qt6/bin/qsb", "/usr/lib64/qt6/bin/qsb") if Path(p).exists()), None)
GLSLANG = shutil.which("glslangValidator")
TARGETS = ["--glsl", "100 es,120,150", "--hlsl", "50", "--msl", "12"]


@unittest.skipUnless(QSB, "qsb (Qt shader tools) is not installed")
class ShaderPacks(unittest.TestCase):
    def test_every_pack_is_built_from_its_source(self):
        with tempfile.TemporaryDirectory() as tmp:
            for frag in sorted(SHADERS.glob("*.frag")):
                built = Path(tmp) / (frag.name + ".qsb")
                subprocess.run([QSB, *TARGETS, "-o", str(built), str(frag)], check=True, capture_output=True)
                self.assertEqual(built.read_bytes(), (SHADERS / (frag.name + ".qsb")).read_bytes(),
                                 f"{frag.name}.qsb is stale: qsb {' '.join(TARGETS)} -o {frag.name}.qsb {frag.name}")

    @unittest.skipUnless(GLSLANG, "glslangValidator is not installed")
    def test_every_glsl_variant_compiles(self):
        with tempfile.TemporaryDirectory() as tmp:
            for pack in sorted(SHADERS.glob("*.qsb")):
                for version in ("100 es", "120", "150"):
                    out = Path(tmp) / "variant.frag"
                    subprocess.run([QSB, "-x", f"glsl,{version}", "-o", str(out), str(pack)], check=True, capture_output=True)
                    run = subprocess.run([GLSLANG, "-S", "frag", str(out)], capture_output=True, text=True)
                    self.assertEqual(run.returncode, 0, f"{pack.name} as GLSL {version}:\n{run.stdout}{run.stderr}")


class LockShader(unittest.TestCase):
    def test_the_lock_portal_compiles_for_every_gl_the_shell_can_get(self):
        self.assertTrue(QSB and GLSLANG, "qsb and glslangValidator are needed to prove the lock's shader compiles")
        pack = SHADERS / "portal.frag.qsb"
        with tempfile.TemporaryDirectory() as tmp:
            for version in ("100 es", "120", "150"):
                out = Path(tmp) / "portal.frag"
                subprocess.run([QSB, "-x", f"glsl,{version}", "-o", str(out), str(pack)], check=True, capture_output=True)
                run = subprocess.run([GLSLANG, "-S", "frag", str(out)], capture_output=True, text=True)
                self.assertEqual(run.returncode, 0, f"the lock's portal as GLSL {version}:\n{run.stdout}{run.stderr}")
        view = (ROOT / "shell/modules/lock/LockView.qml").read_text()
        self.assertIn('fragmentShader: Qt.resolvedUrl("../../shaders/portal.frag.qsb")', view)


if __name__ == "__main__":
    unittest.main()
