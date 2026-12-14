#!/bin/bash
b=$(git rev-parse --abbrev-ref HEAD 2>/dev/null) || exit 1
id=$(echo "$b" | sed 's|.*/||' | cut -d'-' -f1)

echo "$id" | grep -qE '^[0-9][a-z0-9]{6,}' || exit 1
[ -z "$CLICKUP_API_KEY" ] && exit 1

cache="/tmp/clickup_${id}.cache"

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
  printf "\033[0m\033[48;2;${rgb}m\033[97m ${text} \033[0m"
}

refresh() {
  result=$(curl -s --max-time 5 \
    -H "Authorization: $CLICKUP_API_KEY" \
    "https://api.clickup.com/api/v2/task/$id" 2>/dev/null \
    | python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('status',{}).get('status',''))" 2>/dev/null)
  if [ -n "$result" ]; then
    upper=$(echo "$result" | tr '[:lower:]' '[:upper:]')
    colorize "$upper" > "$cache"
  fi
}

if [ -f "$cache" ]; then
  cat "$cache"
  age=$(( $(date +%s) - $(stat -f %m "$cache") ))
  [ $age -gt 300 ] && refresh &
else
  refresh &
  exit 1
fi
