#!/bin/sh
export LC_ALL=C
command=$(jq -r '.tool_input.command // empty')
[ -n "$command" ] && [ "${#command}" -le 200 ] || exit 0
case $command in *[![:print:]]*) exit 0 ;; esac

shown=$(printf '%s' "$command" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g')
answer=$(timeout 45 notify-send --wait --expire-time=40000 \
  --action=allow=Allow --action=deny=Deny -- 'Claude wants to run' "$shown")

case $answer in
  allow) decision='{"behavior":"allow"}' ;;
  deny) decision='{"behavior":"deny","message":"Denied on the desktop"}' ;;
  *) exit 0 ;;
esac
printf '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":%s}}\n' "$decision"
