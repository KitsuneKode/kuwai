"""A background helper gets nothing it doesn't use: no new privileges, no memory dump, files that are yours alone.

The units that open apps or ask for your password are left out on purpose: sudo, pkexec and a browser's own
sandbox need what these settings take away.
"""
from pathlib import Path

import pytest

UNITS = Path(__file__).resolve().parents[2] / "systemd"
CONFINED = {"NoNewPrivileges": "yes", "LimitCORE": "0", "LockPersonality": "yes", "RestrictRealtime": "yes",
            "RestrictSUIDSGID": "yes", "UMask": "0077"}
HELPERS = ("auth", "backup", "clipboard", "feeds", "hotwatch", "screentime", "shots-watch", "wallpaper")
OFFLINE = ("backup", "clipboard", "screentime", "shots-watch")
OPENS_THINGS = ("shell", "shell-broken", "sleepguard", "first-run")


def service(name):
    section, found = "", {}
    for line in (UNITS / f"kuwai-{name}.service").read_text().splitlines():
        if line.startswith("["):
            section = line
        elif section == "[Service]" and "=" in line and not line.startswith("#"):
            key, _, value = line.partition("=")
            found[key] = value
    return found


@pytest.mark.parametrize("name", HELPERS)
def test_a_background_helper_is_confined(name):
    unit = service(name)
    assert {k: unit.get(k) for k in CONFINED} == CONFINED


@pytest.mark.parametrize("name", OFFLINE)
def test_a_helper_that_never_goes_online_cannot(name):
    assert service(name).get("RestrictAddressFamilies") == "AF_UNIX"


@pytest.mark.parametrize("name", OPENS_THINGS)
def test_what_opens_apps_for_you_keeps_what_they_need(name):
    assert not {"NoNewPrivileges", "RestrictAddressFamilies"} & service(name).keys()
