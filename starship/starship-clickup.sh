#!/usr/bin/env bash
b=$(git rev-parse --abbrev-ref HEAD 2>/dev/null) || exit 1
id=$(echo "$b" | sed 's|.*/||' | cut -d'-' -f1)

[[ "$id" =~ ^[0-9][a-z0-9]{6,}$ ]] || exit 1
[ -n "${CLICKUP_API_KEY:-}" ] || exit 1
[[ "$CLICKUP_API_KEY" != *$'\r'* && "$CLICKUP_API_KEY" != *$'\n'* ]] || exit 1

umask 077
cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/starship-clickup"
if ! mkdir -p "$cache_dir" 2>/dev/null || [ -L "$cache_dir" ] ||
   [ ! -O "$cache_dir" ] || ! chmod 700 "$cache_dir" 2>/dev/null; then
  exit 1
fi
cache="$cache_dir/$(printf '%s' "$id" | git hash-object --stdin)"

cache_age() {
  local mtime
  mtime=$(stat -c %Y "$1" 2>/dev/null) || mtime=$(stat -f %m "$1" 2>/dev/null) || return 1
  [[ "$mtime" =~ ^[0-9]+$ ]] || return 1
  printf '%s' "$(( $(date +%s) - mtime ))"
}

status_color() {
  case "$1" in
    "DOING")              echo "233;30;140" ;;   # rose
    "TODO")               echo "220;50;50" ;;    # rouge
    "NEED REVIEW")        echo "230;120;0" ;;    # orange
    "ON HOLD")            echo "65;105;225" ;;   # bleu
    "MERGE")              echo "180;40;80" ;;    # rouge foncé
    "PUSH TO PROD")       echo "101;78;45" ;;    # brun foncé
    "READY TO DEV")       echo "124;77;255" ;;   # violet
    "TO DEPLOY IN APP")   echo "46;125;50" ;;    # vert foncé
    "DEPLOYED")           echo "67;160;71" ;;    # vert
    "CLOSED")             echo "56;142;60" ;;    # vert
    *)                    echo "150;150;150" ;;  # gris
  esac
}

colorize() {
  local text="$1"
  local rgb
  rgb=$(status_color "$text")
  printf '\033[0m\033[48;2;%sm\033[97m %s \033[0m' "$rgb" "$text"
}

refresh() {
  local result upper tmp
  # Read the header from stdin, not an argument containing the API token.
  result=$(printf 'Authorization: %s\n' "$CLICKUP_API_KEY" |
    curl -fsS --max-time 5 --header @- \
    "https://api.clickup.com/api/v2/task/$id" 2>/dev/null |
    jq -er '.status.status | strings' 2>/dev/null)
  if [ -n "$result" ]; then
    upper=$(printf '%s' "$result" | LC_ALL=C tr -d '[:cntrl:]' | tr '[:lower:]' '[:upper:]')
    tmp=$(mktemp "$cache_dir/.tmp.XXXXXX") || return
    if ! colorize "$upper" > "$tmp" || ! mv -f "$tmp" "$cache"; then rm -f "$tmp"; fi
  fi
}

if [ -f "$cache" ] && [ ! -L "$cache" ]; then
  cat "$cache"
  if ! age=$(cache_age "$cache") || [ "$age" -lt 0 ] || [ "$age" -gt 300 ]; then
    refresh >/dev/null 2>&1 &
  fi
else
  refresh >/dev/null 2>&1 &
  exit 1
fi
