# Starship prompt + Claude Code status line

Terminal prompt (Starship) and Claude Code status line that show the same git info.

- Line 1: last commit (age, hash, subject, author when not you, +added -deleted ~files).
- Line 2: user, directory, branch, git status, ahead/behind, rebase/merge state, working diff, stash count, commits on the branch (↟, from `origin/main` or the parent branch of a stacked MR).
- Claude status line adds: time, model · effort, context window usage, 5h / 7d quota with time to reset (or API cost).

## Install

```sh
cp starship/starship.toml ~/.config/starship.toml
cp starship/starship-*.sh ~/.config/
cp claude/statusline-command.sh ~/.claude/statusline-command.sh
```

`~/.claude/settings.json`:

```json
"statusLine": {
  "type": "command",
  "command": "bash ~/.claude/statusline-command.sh",
  "refreshInterval": 1
}
```

Needs `jq` and `git`. macOS (`stat -f`, `md5 -qs`).

`starship-clickup.sh` (optional, `custom.clickup`, not in the default format) shows the ClickUp status of the task whose ID starts the branch name; it reads `CLICKUP_API_KEY` from the environment.
