from pathlib import Path
import re

SHELL = Path(__file__).resolve().parents[2] / "shell" / "services"


def test_state_writers_request_atomic_publication():
    for name, ids in {
        "Alarms": ["store"], "Reminders": ["store"],
        "Island": ["usesFile", "summonFile"], "Moments": ["toldFile", "hello"],
    }.items():
        source = (SHELL / f"{name}.qml").read_text()
        for writer in ids:
            assert re.search(rf"FileView\s*\{{\s*id: {writer}\b[^{{}}]*atomicWrites: true", source), (name, writer)
