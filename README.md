# Starship prompt + Claude Code status line

A matching terminal prompt and Claude Code status line for macOS and Linux. Both
show the current Git branch, changes and last commit; the Claude Code status line
also displays the model, effort, context usage and subscription quota or API cost.

Example (illustrative values; colours omitted):

```text
2 minutes 0123456789 Refactor parser <Me> +12-3~2
14:25:00 ❯ sonnet-4.5 · high ❯ 50k/200k 25% ❯ 5h 80% 7d 60% ❯ demo/repo ❯ feature/parser+! ❯
```

- First line: age, hash, subject, author and change counts of the last commit.
- Second line: directory, branch, Git status, upstream divergence, Git operation,
  worktree changes, stash count and branch-ahead count relative to `origin/main`
  or a matching stacked branch.
- Claude Code reads the JSON status-line payload from standard input. Missing
  fields are omitted, and cost remains in USD (no fixed FX assumption).
  The quota and reset labels come from the payload.

## Install

Requirements: Bash, Git, `jq` and [Starship](https://starship.rs/) for the terminal
prompt. Git cache timestamps support both BSD and GNU `stat`. CI tests use
macOS and Linux.

Back up your existing configuration before replacing any files. From the
repository root:

```sh
mkdir -p ~/.config ~/.claude
cp starship/starship.toml ~/.config/starship.toml
cp starship/starship-*.sh ~/.config/
cp claude/statusline-command.sh ~/.claude/statusline-command.sh
```

Add the `statusLine` property to your existing `~/.claude/settings.json` (do
not replace unrelated settings):

```json
{
  "statusLine": {
    "type": "command",
    "command": "bash ~/.claude/statusline-command.sh",
    "refreshInterval": 1
  }
}
```

## Privacy and optional ClickUp integration

- The status line never writes the raw Claude JSON to disk. The previous raw
  debug-dump option has been removed. Existing legacy debug files or caches
  created by older versions are not automatically deleted.
- Only rendered Git details and animation offsets are cached in private
  user-owned directories (`$XDG_CACHE_HOME` or `~/.cache`), not shared
  `/tmp` files. Cache entries are keyed by a hash of the directory/session.
- `starship-clickup.sh` is an optional module, not included in the default
  prompt. Enable it by adding `${custom.clickup}` to the Starship format if
  you want to send matching branch task IDs to the ClickUp API. It requires
  `curl` and the `CLICKUP_API_KEY` environment variable; keep the key out
  of source control. The header is passed via stdin and never stored in the
  cache. Only the rendered task status is cached.
- The prompt displays local repository paths, Git authors and commit subjects;
  use synthetic examples for screenshots that will be shared publicly.

## Local smoke tests

```sh
bash tests/smoke.sh
```

Tests use temporary home directories, a synthetic Git repository, generated JSON
fixtures and a mocked ClickUp transport. No credentials or real API calls are
needed.
