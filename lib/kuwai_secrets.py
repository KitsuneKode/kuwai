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


class Keyring:
    label = "the keyring"

    def __init__(self):
        if not shutil.which("secret-tool"):
            raise StoreError("needs secret-tool (libsecret) and a running keyring")

    def call(self, *args, value=None):
        return subprocess.run(["secret-tool", *args], input=value, text=True, capture_output=True, timeout=30)

    def names(self):
        p = self.call("search", "--all", "service", SERVICE)
        if p.returncode:
            raise StoreError("couldn't list the keyring")
        attributes = p.stderr if "secret = " in p.stdout else p.stderr + "\n" + p.stdout
        keys = re.findall(r"^attribute\.key = (\S+)$", attributes, re.M)
        if len(set(keys)) != len(keys):
            raise StoreError("duplicate keys in the keyring")
        return {key for key in keys if NAME.fullmatch(key)}

    def lookup(self, name):
        p = self.call("lookup", "service", SERVICE, "key", name)
        return p.stdout if p.returncode == 0 else None

    def store(self, name, value):
        p = self.call("store", "--label", f"kuwai: {name}", "service", SERVICE, "key", name, value=value)
        return p.returncode == 0 and self.lookup(name) == value


class Bitwarden:
    label = "Bitwarden"

    def __init__(self):
        if not shutil.which("rbw"):
            raise StoreError("install rbw (sudo pacman -S rbw), then run rbw login and rbw unlock")
        self.items = self.inventory()

    def call(self, *args, value=None):
        allowed = ("HOME", "PATH", "LANG", "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME",
                   "XDG_STATE_HOME", "XDG_RUNTIME_DIR", "RBW_PROFILE")
        env = {k: os.environ[k] for k in allowed if k in os.environ}
        probe = subprocess.run(["rbw", "unlocked"], env=env, stdin=subprocess.DEVNULL,
                               capture_output=True, timeout=5)
        if probe.returncode:
            raise StoreError("Bitwarden is locked: rbw unlock (if not logged in, run rbw login first)")
        p = subprocess.run(["rbw", *args], input=value, env=env, capture_output=True, timeout=30,
                           stdin=subprocess.DEVNULL if value is None else None)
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
        item = json.loads(self.call("get", "--raw", self.items[name]))
        if item["id"] != self.items[name] or item["folder"] != SERVICE or item["name"] != name:
            raise StoreError("Bitwarden item changed during lookup")
        value = item["data"]["password"]
        if not isinstance(value, str) or "\0" in value:
            raise StoreError("invalid Bitwarden password")
        return value

    def store(self, name, value):
        if name not in self.items:
            if any(c in value for c in "\r\n\0"):
                raise StoreError("Bitwarden requires a single-line key")
            self.call("add", "--folder", SERVICE, name, value=(value + "\n").encode())
            self.items = self.inventory()
        return self.lookup(name) == value


STORES = {"keyring": Keyring, "bitwarden": Bitwarden}
