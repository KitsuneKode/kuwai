#!/bin/bash
set -euo pipefail
name=$1 what=$2
cd ~/kuwai
export GIT_AUTHOR_NAME=Lab GIT_AUTHOR_EMAIL=lab@example.invalid GIT_COMMITTER_NAME=Lab GIT_COMMITTER_EMAIL=lab@example.invalid
if ! gpg --list-secret-keys lab@example.invalid >/dev/null 2>&1; then
    gpg --batch --quiet --passphrase '' --quick-gen-key 'Lab <lab@example.invalid>' ed25519 sign never
fi
gpg --export --armor lab@example.invalid >release-signers/lab.asc
sed -i 's|^SOURCE=https://.*|SOURCE=file:///srv/kuwai.git|' bin/kuwai-setup
printf '%s\n' "${name#v}" >VERSION
case $what in
    good) printf '\nlab: release %s\n' "$name" >>CHANGELOG.md ;;
    migration-fails)
        printf '#!/usr/bin/env bash\n# what: a step that breaks (lab)\n# touches: $XDG_CONFIG_HOME/kuwai/lab-half\necho "half done" >~/.config/kuwai/lab-half\nexit 1\n' >migrations/9001-lab.sh
        chmod +x migrations/9001-lab.sh ;;
    shell-invalid) printf '\ninvalid qml {\n' >>shell/shell.qml ;;
    shell-dies|shell-hangs) python3 -I - "$what" <<'PY'
import re, sys
p = "shell/shell.qml"
s = open(p).read()
action = "Qt.exit(3)" if sys.argv[1] == "shell-dies" else "{ while (true) {} }"
s, count = re.subn(r"^ShellRoot \{", "ShellRoot {\n    Timer { interval: 1500; running: true; onTriggered: " + action + " }", s, count=1, flags=re.M)
assert count == 1
open(p, "w").write(s)
PY
        ;;
    repair) git checkout -q "$3" -- shell migrations && git rm -qf --ignore-unmatch migrations/9001-lab.sh ;;
esac
git add -A
git commit -qm "Lab release $name ($what)"
digest=$(bin/kuwai-verify manifest-rev . HEAD)
git tag -s -u lab@example.invalid -m "kuwai ${name#v}" -m "kuwai-tree-sha256 $digest" "$name"
git push -q /srv/kuwai.git HEAD:main "$name"
git log --oneline -1
