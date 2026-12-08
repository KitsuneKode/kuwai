#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=install/suite/lib.sh
. "$(dirname "$(readlink -f "$0")")/lib.sh"
suite_main luciole "$@"
