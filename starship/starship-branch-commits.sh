#!/bin/sh
# ↟ commits de la branche, comme la statusline Claude : depuis origin/main,
# ou depuis la branche parente du même ticket (MR empilée) si HEAD est dessus.
branch=$(git symbolic-ref --short HEAD 2>/dev/null) || exit 0
case "$branch" in main|staging|develop) exit 0 ;; esac
base=origin/main
ticket=$(printf '%s' "$branch" | sed -nE 's#^[a-z]+/([0-9a-z]{8,})-.*#\1#p')
if [ -n "$ticket" ] && git rev-parse --verify --quiet "$base" >/dev/null; then
  for ref in $(git for-each-ref --format='%(refname:short)' --merged HEAD "refs/remotes/origin/*/${ticket}-*" 2>/dev/null); do
    [ "$ref" = "origin/$branch" ] && continue
    [ "$(git rev-list --count "$ref..HEAD")" -lt "$(git rev-list --count "$base..HEAD")" ] && base=$ref
  done
fi
n=$(git rev-list --count "$base..HEAD" 2>/dev/null)
[ "${n:-0}" -gt 0 ] 2>/dev/null && printf '%s' "$n"
exit 0
