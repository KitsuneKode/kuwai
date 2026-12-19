"""Stores for kuwai-secrets. Only get may forward a value to stdout."""

import json
import os
import re
import shutil
import subprocess
from uuid import UUID

SERVICE = "kuwai-env"
NAME = re.compile(r"[A-Z_][A-Z0-9_]*")


class StoreError(Exception):
    pass


def helper(argv, *, value=None, read=False, attributes=False, timeout=30):
    allowed = ("HOME", "PATH", "LANG", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME",
               "XDG_STATE_HOME", "XDG_RUNTIME_DIR")
    if argv[0] == "rbw":
        allowed += ("RBW_PROFILE",)
    else:
        allowed += ("DBUS_SESSION_BUS_ADDRESS", "GNOME_KEYRING_CONTROL")
    env = {k: os.environ[k] for k in allowed if k in os.environ}
    return subprocess.run(argv, env=env, input=value, timeout=timeout,
                          stdin=subprocess.DEVNULL if value is None else None,
                          stdout=subprocess.PIPE if read else subprocess.DEVNULL,
                          stderr=subprocess.PIPE if attributes else subprocess.DEVNULL)


class Keyring:
    label = "the keyring"

    def __init__(self):
        if not shutil.which("secret-tool"):
            raise StoreError("needs secret-tool (libsecret) and a running keyring")

    def names(self):
        p = helper(["secret-tool", "search", "--all", "service", SERVICE], read=True, attributes=True)
        if p.returncode:
            raise StoreError("couldn't list the keyring")
        attributes = p.stderr
        if not attributes and all(line.startswith(b"attribute.") for line in p.stdout.splitlines()):
            attributes = p.stdout
        keys = re.findall(r"^attribute\.key = (\S+)$", attributes.decode(), re.M)
        if p.stdout and not keys:
            raise StoreError("couldn't identify the keys in the keyring")
        if len(set(keys)) != len(keys):
            raise StoreError("duplicate keys in the keyring")
        return {key for key in keys if NAME.fullmatch(key)}

    def lookup(self, name):
        p = helper(["secret-tool", "lookup", "service", SERVICE, "key", name], read=True)
        return p.stdout.decode() if p.returncode == 0 else None

    def store(self, name, value):
        p = helper(["secret-tool", "store", "--label", f"kuwai: {name}", "service", SERVICE, "key", name],
                   value=value.encode())
        return p.returncode == 0 and self.lookup(name) == value

    def remove(self, name, expected):
        if self.lookup(name) != expected:
            raise StoreError("copies changed. Stopped pruning")
        if helper(["secret-tool", "clear", "service", SERVICE, "key", name]).returncode:
            raise StoreError("couldn't prune the keyring")


class Bitwarden:
    label = "Bitwarden"

    def __init__(self, *, sync=False):
        if not shutil.which("rbw"):
            raise StoreError("install rbw (sudo pacman -S rbw), then run rbw login and rbw unlock")
        if sync:
            self.call("sync")
        self.items = self.inventory()

    def call(self, *args, value=None):
        probe = helper(["rbw", "unlocked"], timeout=5)
        if probe.returncode:
            raise StoreError("Bitwarden is locked: rbw unlock (if not logged in, run rbw login first)")
        p = helper(["rbw", *args], value=value, read=args[0] in ("list", "get"))
        if p.returncode:
            raise StoreError("Bitwarden operation failed. Check rbw login, rbw unlock and rbw sync")
        return p.stdout

    def inventory(self):
        entries = json.loads(self.call("list", "--raw"))
        if not isinstance(entries, list):
            raise StoreError("invalid Bitwarden list")
        items = {}
        for entry in entries:
            if entry["folder"] != SERVICE or entry["type"] != "Login":
                continue
            name = entry["name"]
            if not NAME.fullmatch(name):
                continue
            if name in items:
                raise StoreError("duplicate login names in the kuwai-env folder")
            items[name] = str(UUID(entry["id"]))
        return items

    def names(self):
        return self.items.keys()

    def lookup(self, name):
        if name not in self.items:
            return None
        value = self.item(name)["data"]["password"]
        if not isinstance(value, str) or "\0" in value:
            raise StoreError("invalid Bitwarden password")
        return value

    def item(self, name):
        item = json.loads(self.call("get", "--raw", self.items[name]))
        if item["id"] != self.items[name] or item["folder"] != SERVICE or item["name"] != name:
            raise StoreError("Bitwarden item changed during lookup")
        return item

    def store(self, name, value):
        if name not in self.items:
            if any(c in value for c in "\r\n\0"):
                raise StoreError("Bitwarden requires a single-line key")
            self.call("add", "--folder", SERVICE, name, value=(value + "\n").encode())
            self.items = self.inventory()
        return self.lookup(name) == value

    def remove(self, name, expected):
        item = self.item(name)
        if item["data"]["password"] != expected:
            raise StoreError("copies changed. Stopped pruning")
        if (item.get("notes") or item.get("fields") or item.get("history")
                or any(item["data"].get(k) for k in ("username", "totp", "uris"))):
            raise StoreError("won't prune a Bitwarden login with additional data")
        self.call("remove", "--folder", SERVICE, self.items[name])


STORES = {"keyring": Keyring, "bitwarden": Bitwarden}
