# Quickshell never uses Qt's compiled files

An issue for Quickshell, ready to post. Nobody has posted it. What kuwai does
in the meantime is in [ARCHITECTURE.md](../ARCHITECTURE.md), how the shell's
files are loaded.

---

**Title:** The QML disk cache is never used, because every file is loaded through `qs:@/`

### What happens

Qt keeps the compiled form of `.qml`, `.js` and `.mjs` files on disk and maps it
at the next start. Quickshell 0.3.2 loads a configuration through its own
`qs:@/qs/…` addresses. In Qt, `ExecutableCompilationUnit::loadFromDisk` and
`saveToDisk` return early unless the address is a local file. So each start
compiles every file again, and the result stays in private memory. The note in
`src/launch/launch.cpp` ("The qml engine currently refuses to cache non file
paths") says the same. This is what it costs, and a way around it.

With a configuration of about 700 files, on Quickshell 0.3.2 and Qt 6.12.1:

| | Now | With the cache |
|---|---|---|
| Compiled files mapped from disk | 0 | about 715 |
| CPU time until the configuration is loaded | 4.4 s | 2.8 s |
| Private memory after loading | 157.5 MB | 128.6 MB |

### How to repeat it

1. Put a component in a folder and import it: `import qs.widgets`.
2. Start it with `QT_LOGGING_RULES="qt.qml.diskcache.debug=true" qs -p DIR`.
3. Every file is reported as refused, because its address isn't a local file.
   Nothing is written below `~/.cache/quickshell/qmlcache`, or to the folder in
   `QML_DISK_CACHE_PATH`, and `grep qmlc /proc/PID/maps` finds nothing.

### What works around it

Qt looks for a module's `qmldir` in all import paths and prefers a local one.
With a real `qmldir` in every folder, and `QML_IMPORT_PATH` set to a folder with
a link `qs` that leads to the configuration, all `import qs.…` files load from
disk and use the cache. The root file stays uncached. The price is that every
`qmldir` has to be written and kept right by hand, which is what Quickshell
does so well today.

### A suggestion

Keep the `qs:@/` addresses for finding files, and let the interceptor answer
with the `file://` address for `.qml`, `.js` and `.mjs` files that exist on disk
unchanged. Only files that Quickshell generates or rewrites, such as `qmldir`,
have to stay behind its own scheme.

Two things need care:

- Qt 6.8 to 6.11 match a compiled file by the modification time of its source.
  On systems that give every file the same time (Nix), an update could run old
  code. Qt 6.12 matches by content. A cache folder per configuration path and
  Quickshell build avoids the question.
- A file must not be loaded under two addresses at once, or its singletons
  exist twice.

If that is too much change, an opt-in line such as `//@ pragma UseDiskCache`
would already help large configurations.
