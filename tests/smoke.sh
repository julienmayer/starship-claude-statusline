#!/usr/bin/env bash
# Synthetic tests: no real Claude payload, checkout, token or HTTP request.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

export HOME="$tmp/home" XDG_CACHE_HOME="$tmp/cache"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset ANTHROPIC_API_KEY ANTHROPIC_AUTH_TOKEN CLAUDE_CODE_USE_BEDROCK \
  CLAUDE_CODE_USE_VERTEX CLAUDE_CODE_AUTO_COMPACT_WINDOW CLICKUP_API_KEY
mkdir -p "$HOME" "$tmp/not-a-repo" "$tmp/mock"
repo="$tmp/demo-repo"
git init -q "$repo"
git -C "$repo" config user.name "Example Developer"
git -C "$repo" config user.email "fixture@example.invalid"
printf 'sample\n' > "$repo/sample.txt"
git -C "$repo" add sample.txt
git -C "$repo" -c commit.gpgsign=false commit -qm "Initial demo"
git -C "$repo" update-ref refs/remotes/origin/main HEAD
git -C "$repo" checkout -qb feature/demo
printf 'second\n' >> "$repo/sample.txt"
git -C "$repo" -c commit.gpgsign=false commit -qam "Update demo"
printf 'modified\n' >> "$repo/sample.txt"

status="$root/claude/statusline-command.sh"
strip_ansi() { sed -E "s/$(printf '\033')\\[[0-9;]*m//g"; }
assert_contains() {
  [[ "$1" == *"$2"* ]] || { printf 'Missing expected text: %s\n' "$2" >&2; exit 1; }
}
assert_not_contains() {
  [[ "$1" != *"$2"* ]] || { printf 'Unexpected text: %s\n' "$2" >&2; exit 1; }
}

bash -n "$status"
bash -n "$root/starship/starship-clickup.sh"
sh -n "$root/starship/starship-branch-commits.sh"

# Full synthetic payload exercises context math, quota, cache and Git output.
session=$(jq -n --arg cwd "$repo" '{
  workspace: {current_dir: $cwd}, model: {id: "claude-sonnet-4-5"},
  effort: {level: "high"}, session_id: "../../synthetic-session",
  context_window: {remaining_percentage: 75, context_window_size: 200000},
  rate_limits: {five_hour: {used_percentage: 20}, seven_day: {used_percentage: 40}},
  exit_code: 0, unrelated_field: "must-not-be-persisted"
}')
output=$(printf '%s' "$session" | bash "$status" 2>"$tmp/errors" | strip_ansi)
[ ! -s "$tmp/errors" ]
for expected in "sonnet-4.5" "high" "50k/200k" "25%" "5h 80%" "7d 60%" "feature/demo" "Update demo" "↟1" "!"; do
  assert_contains "$output" "$expected"
done
assert_not_contains "$output" "must-not-be-persisted"

# Cache hit keeps the same Git info and never writes raw payload.
cached=$(printf '%s' "$session" | CLAUDE_STATUSLINE_DEBUG=1 bash "$status" 2>"$tmp/errors" | strip_ansi)
[ ! -s "$tmp/errors" ]
assert_contains "$cached" "Update demo"
assert_contains "$cached" "feature/demo"
if grep -R -F -q "must-not-be-persisted" "$XDG_CACHE_HOME"; then
  printf 'Raw payload appeared in cache\n' >&2; exit 1
fi
[ -d "$XDG_CACHE_HOME/claude-statusline" ]
[ -z "$(find "$XDG_CACHE_HOME/claude-statusline" -type f ! -perm 600 -print)" ]

# Missing quota, cost, malformed input, partial quota, and unsafe numeric values.
partial=$(jq -n --arg cwd "$tmp/not-a-repo" '{
  cwd: $cwd, model: "claude-mini", rate_limits: {five_hour: {used_percentage: 30}}
}' | bash "$status" 2>"$tmp/errors" | strip_ansi)
[ ! -s "$tmp/errors" ]
assert_contains "$partial" "5h 70%"
assert_not_contains "$partial" "7d"

cost=$(jq -n --arg cwd "$tmp/not-a-repo" '{cwd: $cwd,cost:{total_cost_usd:1.25}}' |
  bash "$status" 2>"$tmp/errors" | strip_ansi)
[ ! -s "$tmp/errors" ]
assert_contains "$cost" "USD 1.25"

malformed=$(printf '%s' 'not-json' | bash "$status" 2>"$tmp/errors")
[ -z "$malformed" ] && [ ! -s "$tmp/errors" ]
invalid=$(jq -n --arg cwd "$tmp/not-a-repo" '{
  cwd:$cwd,context_window:{remaining_percentage:"not-a-number",context_window_size:0},
  rate_limits:{five_hour:{used_percentage:42,resets_at:"not-an-epoch"}}
}' | bash "$status" 2>"$tmp/errors" | strip_ansi)
[ ! -s "$tmp/errors" ]
assert_contains "$invalid" "5h 58%"

# Exercise Starship's branch count helper in the temporary repo.
count=$(cd "$repo" && sh "$root/starship/starship-branch-commits.sh")
[ "$count" = 1 ]

# ClickUp is tested offline through a fake transport. It accepts a synthetic
# authorization header on stdin and returns a fixed status only for the fixture.
git -C "$repo" checkout -qb feature/123abcd-demo
cat > "$tmp/mock/curl" <<'MOCK'
#!/bin/sh
IFS= read -r header
[ "$header" = "Authorization: fixture-token" ] || exit 1
case "$*" in *https://api.clickup.com/api/v2/task/123abcd) ;; *) exit 1 ;; esac
printf '{"status":{"status":"doing"}}\n'
MOCK
chmod +x "$tmp/mock/curl"
export PATH="$tmp/mock:$PATH"
export CLICKUP_API_KEY=fixture-token
(
  cd "$repo"
  bash "$root/starship/starship-clickup.sh" >/dev/null || true
  for attempt in 1 2 3 4 5 6 7 8 9 10; do
    rendered=$(bash "$root/starship/starship-clickup.sh" | strip_ansi) && \
      [[ "$rendered" == *DOING* ]] && break
    sleep 0.1
  done
  assert_contains "$rendered" "DOING"
)
[ -z "$(find "$XDG_CACHE_HOME/starship-clickup" -type f ! -perm 600 -print)" ]
if grep -R -qF fixture-token "$XDG_CACHE_HOME"; then
  printf 'Fixture token appeared in cache\n' >&2; exit 1
fi
printf 'All status-line smoke tests passed.\n'
