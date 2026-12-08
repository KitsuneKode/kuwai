# shellcheck shell=bash

KUWAI_TUI_YES=${KUWAI_TUI_YES:-0}

tui_mode() {
    if [ "$KUWAI_TUI_YES" = 1 ] || [ ! -t 0 ] || [ ! -t 1 ]; then echo plain-default
    elif command -v gum >/dev/null 2>&1 && [ -z "${KUWAI_TUI_NO_GUM:-}" ]; then echo gum
    else echo tty; fi
}

tui_choose() {
    local title=$1 default=$2 reply
    shift 2
    case $(tui_mode) in
        plain-default) printf '%s\n' "$default" ;;
        gum) gum choose --header "$title" --selected "$default" "$@" || printf '%s\n' "$default" ;;
        tty)
            printf '%s (%s) [%s]: ' "$title" "$*" "$default" >&2
            read -r reply || reply=""
            reply=${reply:-$default}
            case " $* " in *" $reply "*) printf '%s\n' "$reply" ;; *) printf '%s\n' "$default" ;; esac ;;
    esac
}

tui_multi() {
    local title=$1 defaults=$2 reply out="" item
    shift 2
    case $(tui_mode) in
        plain-default) printf '%s\n' "$defaults" ;;
        gum)
            reply=$(gum choose --no-limit --header "$title" --selected "$defaults" "$@") || { printf '%s\n' "$defaults"; return 0; }
            printf '%s\n' "$reply" | paste -sd, - ;;
        tty)
            printf '%s, comma-separated, or none (%s) [%s]: ' "$title" "$*" "${defaults:-none}" >&2
            read -r reply || reply=""
            reply=${reply:-$defaults}
            [ "$reply" = none ] && { printf '\n'; return 0; }
            for item in ${reply//,/ }; do
                case " $* " in *" $item "*) out=${out:+$out,}$item ;; esac
            done
            printf '%s\n' "$out" ;;
    esac
}

tui_confirm() {
    local question=$1 default=${2:-no} reply
    case $(tui_mode) in
        plain-default) [ "$default" = yes ] ;;
        gum)
            if [ "$default" = yes ]; then gum confirm --default=true "$question"
            else gum confirm --default=false "$question"; fi ;;
        tty)
            if [ "$default" = yes ]; then printf '%s [Y/n] ' "$question" >&2; else printf '%s [y/N] ' "$question" >&2; fi
            read -r reply || reply=""
            case ${reply:-$default} in [yY]*) return 0 ;; *) return 1 ;; esac ;;
    esac
}
