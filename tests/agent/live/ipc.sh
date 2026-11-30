#!/bin/bash
Q() { qs ipc -p "${KUWAI_SHELL:-$HOME/Projects/rice/shell}" call "$@"; }
wait_idle() { for _ in $(seq 1 "${1:-120}"); do sleep 1; [ "$(Q ollama isStreaming)" = "false" ] && return 0; done; return 1; }
