#!/bin/sh
# Claude Code status line - inspired by starship config

input=$(cat)

# --- Debug mode ---
if [ "${CLAUDE_STATUSLINE_DEBUG:-0}" = "1" ]; then
  echo "$input" > /tmp/claude-statusline-debug.json
  printf "[debug] JSON written to /tmp/claude-statusline-debug.json\n"
  exit 0
fi

# All session fields in one jq call; \x1f separator keeps empty fields
IFS=$'\x1f' read -r cwd vim_mode model_raw effort session_id remaining tokens_total five_h_used week_used five_h_resets_at week_resets_at usd exit_code < <(
  echo "$input" | jq -r '[.workspace.current_dir // .cwd, .vim.mode, .model.id // .model,
    (.effort | if type == "object" then .level else . end), .session_id // "default",
    .context_window.remaining_percentage, .context_window.context_window_size,
    .rate_limits.five_hour.used_percentage, .rate_limits.seven_day.used_percentage // 0,
    .rate_limits.five_hour.resets_at, .rate_limits.seven_day.resets_at,
    .cost.total_cost_usd, .exit_code] | map(. // "" | tostring) | join("\u001f")')
[ -z "$cwd" ] && cwd="$HOME"

# --- Escape char (POSIX-safe way to embed ANSI codes in variables) ---
E=$(printf '\033')
RESET="${E}[0m"
DIM="${E}[2m"
BOLD_CYAN="${E}[1;36m"
BOLD_YELLOW="${E}[1;33m"
BOLD_GREEN="${E}[1;32m"
BOLD_RED="${E}[1;31m"
ORANGE="${E}[38;2;255;107;53m"
BLUE="${E}[38;2;91;156;246m"
BRIGHT_YELLOW="${E}[38;2;255;215;0m"
TEAL="${E}[38;2;90;158;158m"
DARK_BLUE="${E}[38;2;58;90;158m"
BLINK_YELLOW="${E}[1;5;33m"
SEP="${DIM}❯${RESET}"

# --- Format token count as Xk ---
fmt_tokens() {
  echo "$1" | awk '{if($1>=1000000 && $1%1000000==0) printf "%dM", $1/1000000; else if($1>=1000) printf "%dk", int($1/1000+0.5); else printf "%d", $1}'
}

# --- Format epoch reset time -> temps restant "Xh Ym" / "Ym" (vide si passé/absent) ---
fmt_reset() {
  [ -z "$1" ] && return
  secs=$(( $1 - $(date +%s) ))
  [ "$secs" -le 0 ] && return
  h=$(( secs / 3600 ))
  m=$(( (secs % 3600) / 60 ))
  printf '%d:%02d' "$h" "$m"
}

# ============================================================
# BUILD LINE
# ============================================================
L=""

# Time (hh:mm)
L="${L}${E}[38;2;200;200;200m$(date +%H:%M:%S)${RESET}"

# Model
if [ -n "$model_raw" ]; then
  model_short=$(echo "$model_raw" | sed 's/^claude-//' | sed 's/-\([0-9][0-9]*\)$/.\1/')
fi

# Effort (JSON de session, sinon effortLevel des settings)
[ -z "$effort" ] && effort=$(jq -r --arg m "$model_raw" '.modelSettings[$m].effortLevel // .effortLevel // empty' ~/.claude/settings.json 2>/dev/null)

# Model · effort in purple with one white glint (purple > white > purple) that moves one char per refresh
model_label="${model_short:-}${effort:+${model_short:+ · }${effort}}"
if [ -n "$model_label" ]; then
  glint_file="/tmp/claude-statusline-glint-${session_id}"
  glint_offset=$(( $(cat "$glint_file" 2>/dev/null || echo 0) + 1 ))
  echo "$glint_offset" > "$glint_file"
  shiny=$(printf '%s' "$model_label" | awk -v e="$E" -v off="$glint_offset" 'BEGIN{FS=""} {
    n=NF; c=(off*2)%n+1; w=6
    for(i=1;i<=NF;i++){ d=i-c; if(d<0)d=-d; if(n-d<d)d=n-d
      k=(d<w)?1-d/w:0
      printf "%s[1;38;2;%d;%d;%dm%s", e, 150+int(105*k), 80+int(175*k), 230+int(25*k), $i }
  }')
  L="${L} ${SEP} ${shiny}${RESET}"
fi

# Context window
if [ -n "$remaining" ]; then
  remaining_int=$(printf "%.0f" "$remaining")
  # remaining_percentage is relative to the auto-compact window when it is set, not to the model's window
  pct_base=$tokens_total
  if [ -n "${CLAUDE_CODE_AUTO_COMPACT_WINDOW:-}" ] && [ -n "$tokens_total" ] && [ "$CLAUDE_CODE_AUTO_COMPACT_WINDOW" -lt "$tokens_total" ]; then
    pct_base=$CLAUDE_CODE_AUTO_COMPACT_WINDOW
  fi

  if [ -n "$tokens_total" ]; then
    tokens_used=$(echo "$pct_base $remaining_int" | awk '{printf "%.0f", $1 * (1 - $2/100)}')
    token_str="$(fmt_tokens "$tokens_used")/$(fmt_tokens "$tokens_total")"
  fi

  used_pct=$((100 - remaining_int))
  [ -n "$tokens_total" ] && used_pct=$(echo "$tokens_used $tokens_total" | awk '{printf "%.0f", $1 * 100 / $2}')
  # green until half-way to auto-compact, then yellow at 80%, red at 100% (300k = 30% of 1M)
  ctx_color=$(echo "$((100 - remaining_int))" | awk -v e="$E" '{p=$1/100; if(p<0)p=0; if(p>1)p=1;
    if(p<0.5){r=0; g=200} else if(p<0.8){r=int(255*(p-0.5)/0.3); g=200} else {r=255; g=int(200*(1-p)/0.2)}
    printf "%s[1;38;2;%d;%d;0m", e, r, g}')

  L="${L} ${SEP} ${DIM}${token_str} ${RESET}${ctx_color}${used_pct}%${RESET}"
fi

# Quota d'abonnement (Pro/Max) ou coût API en EUR (pay-per-use)
if [ -n "$five_h_used" ]; then
  five_h_rem=$(awk -v u="$five_h_used" 'BEGIN{printf "%d", 100 - u}')
  week_rem=$(awk -v u="$week_used" 'BEGIN{printf "%d", 100 - u}')
  if   [ "$five_h_rem" -ge 50 ]; then quota_color="$BOLD_GREEN"
  elif [ "$five_h_rem" -ge 20 ]; then quota_color="$BOLD_YELLOW"
  else quota_color="$BOLD_RED"
  fi
  if   [ "$week_rem" -ge 50 ]; then week_color="$BOLD_GREEN"
  elif [ "$week_rem" -ge 20 ]; then week_color="$BOLD_YELLOW"
  else week_color="$BOLD_RED"
  fi

  # Label = temps avant reset de chaque fenêtre (fallback 5h/7d si resets_at absent)
  five_h_reset=$(fmt_reset "$five_h_resets_at")
  week_reset=$(fmt_reset "$week_resets_at")
  five_h_label="${five_h_reset:-5h}"
  week_label="${week_reset:-7d}"

  L="${L} ${SEP} ${DIM}${five_h_label} ${RESET}${quota_color}${five_h_rem}%${RESET} ${DIM}${week_label} ${RESET}${week_color}${week_rem}%${RESET}"
elif [ -n "${ANTHROPIC_API_KEY}${ANTHROPIC_AUTH_TOKEN}${CLAUDE_CODE_USE_BEDROCK}${CLAUDE_CODE_USE_VERTEX}" ] \
  || ! jq -e '.oauthAccount' ~/.claude.json >/dev/null 2>&1; then
  # rate_limits absent aussi en abonnement (avant 1re réponse API) : coût seulement si pay-per-token
  if [ -n "$usd" ]; then
    eur=$(awk -v u="$usd" 'BEGIN{printf "%.2f", u * 0.92}')
    L="${L} ${SEP} ${DIM}€${eur}${RESET}"
  fi
fi

# Dir + git: the costliest part (git status ~125ms), cached 5s per cwd so a 1s refresh stays cheap
git_cache="/tmp/claude-statusline-git-$(md5 -qs "$cwd")"
if [ -f "$git_cache" ] && [ $(( $(date +%s) - $(stat -f %m "$git_cache") )) -lt 5 ]; then
  IFS=$'\x1f' read -r -d '' C G < "$git_cache"
else
G=""
# Dir — mirror starship truncate_to_repo : chemin relatif à la racine git.
# Dans un worktree la racine git = le dossier du worktree -> affiche juste son nom
# (pas .../<repo>.worktrees/<nom>).
repo_root=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)
if [ -n "$repo_root" ]; then
  rel=${cwd#"$repo_root"}
  rel=${rel#/}
  if [ -n "$rel" ]; then path_full="$(basename "$repo_root")/$rel"; else path_full="$(basename "$repo_root")"; fi
else
  path_full=$(echo "$cwd" | sed "s|^$HOME|~|")
fi
# cap aux 4 derniers segments
dir_display=$(echo "$path_full" | awk -F'/' '{
  n = NF
  if (n <= 4) { print $0 }
  else {
    out = ""
    for (i = n-3; i <= n; i++) {
      if (out != "") out = out "/"
      out = out $i
    }
    print ".../" out
  }
}')
G="${G} ${SEP} ${BOLD_CYAN}${dir_display}${RESET}"

# Git
if git -C "$cwd" rev-parse --git-dir > /dev/null 2>&1; then
  branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null || git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
  G="${G} ${SEP} ${ORANGE}${branch}${RESET}"
  # Last commit line above, mirroring the starship first line:
  # age · hash · subject · <author name, else email, Me if mine> · +added -deleted ~files (↟ stays on the main line)
  IFS=$'\t' read -r c_age c_hash c_subject c_email c_name < <(git -C "$cwd" log -1 --format='%cr%x09%h%x09%s%x09%ae%x09%an' --abbrev=10 2>/dev/null)
  if [ -n "${c_hash:-}" ]; then
    BB="${E}[90m"
    C="${BB}${c_age% ago}${RESET} ${E}[38;2;215;215;215m${c_hash}${RESET} ${E}[38;2;215;215;215m${c_subject}${RESET} "
    c_author=${c_name:-$c_email}
    [ "$c_email" = "$(git -C "$cwd" config user.email)" ] && c_author=Me
    C="${C}${BB}<${c_author}>${RESET} "
    read -r c_add c_del c_files < <(git -C "$cwd" diff HEAD^1 HEAD --numstat 2>/dev/null | awk 'NF{a+=$1; d+=$2; f++} END{printf "%d %d %d", a, d, f}')
    [ "${c_add:-0}" -gt 0 ] && C="${C}${E}[38;2;90;158;90m+${c_add}${RESET}"
    [ "${c_del:-0}" -gt 0 ] && C="${C}${E}[38;2;158;90;90m-${c_del}${RESET}"
    [ "${c_files:-0}" -gt 0 ] && C="${C}${E}[38;2;158;122;58m~${c_files}${RESET} "
  fi

  porcelain=$(git -C "$cwd" status --porcelain 2>/dev/null)
  conflicts=$(echo "$porcelain" | grep -c "^UU" 2>/dev/null || echo 0)
  staged=$(echo "$porcelain"    | grep -c "^[MADRC][[:space:]]" 2>/dev/null || echo 0)
  modified=$(echo "$porcelain"  | grep -c "^[[:space:]][MD]" 2>/dev/null || echo 0)
  untracked=$(echo "$porcelain" | grep -c "^??" 2>/dev/null || echo 0)

  status_str=""
  [ "${conflicts:-0}" -gt 0 ] 2>/dev/null && status_str="${status_str}»"
  [ "${staged:-0}"    -gt 0 ] 2>/dev/null && status_str="${status_str}+"
  [ "${modified:-0}"  -gt 0 ] 2>/dev/null && status_str="${status_str}!"
  [ "${untracked:-0}" -gt 0 ] 2>/dev/null && status_str="${status_str}?"
  [ -n "$status_str" ] && G="${G}${BRIGHT_YELLOW}${status_str}${RESET}"

  upstream=$(git -C "$cwd" rev-parse --abbrev-ref --symbolic-full-name @{upstream} 2>/dev/null)
  if [ -n "$upstream" ]; then
    counts=$(git -C "$cwd" rev-list --left-right --count HEAD...@{upstream} 2>/dev/null)
    ab_ahead=$(echo "$counts" | awk '{print $1}')
    ab_behind=$(echo "$counts" | awk '{print $2}')
    ab_str=""
    if   [ "${ab_ahead:-0}" -gt 0 ] && [ "${ab_behind:-0}" -gt 0 ]; then ab_str="↑${ab_ahead}↓${ab_behind}"
    elif [ "${ab_ahead:-0}" -gt 0 ];  then ab_str="↑${ab_ahead}"
    elif [ "${ab_behind:-0}" -gt 0 ]; then ab_str="↓${ab_behind}"
    fi
    [ -n "$ab_str" ] && G="${G} ${BLUE}${ab_str}${RESET}"
  fi

  git_dir=$(git -C "$cwd" rev-parse --git-dir 2>/dev/null)
  state=""
  progress_current=""
  progress_total=""
  if [ -d "$git_dir/rebase-merge" ]; then
    state="REBASING"
    progress_current=$(cat "$git_dir/rebase-merge/msgnum" 2>/dev/null)
    progress_total=$(cat "$git_dir/rebase-merge/end" 2>/dev/null)
  elif [ -d "$git_dir/rebase-apply" ]; then
    if [ -f "$git_dir/rebase-apply/rebasing" ]; then state="REBASING"
    elif [ -f "$git_dir/rebase-apply/applying" ]; then state="AM"
    else state="AM/REBASE"
    fi
    progress_current=$(cat "$git_dir/rebase-apply/next" 2>/dev/null)
    progress_total=$(cat "$git_dir/rebase-apply/last" 2>/dev/null)
  elif [ -f "$git_dir/MERGE_HEAD" ]; then state="MERGING"
  elif [ -f "$git_dir/CHERRY_PICK_HEAD" ]; then state="CHERRY-PICKING"
  elif [ -f "$git_dir/REVERT_HEAD" ]; then state="REVERTING"
  elif [ -f "$git_dir/BISECT_LOG" ]; then state="BISECTING"
  fi
  if [ -n "$state" ]; then
    if [ -n "$progress_current" ] && [ -n "$progress_total" ]; then
      G="${G} ${BLINK_YELLOW}${state}(${progress_current}/${progress_total})${RESET}"
    else
      G="${G} ${BLINK_YELLOW}${state}${RESET}"
    fi
  fi

  diff_stat=$(git -C "$cwd" diff --shortstat HEAD 2>/dev/null)
  diff_str=""
  if [ -n "$diff_stat" ]; then
    insertions=$(echo "$diff_stat" | grep -o '[0-9]* insertion' | grep -o '[0-9]*')
    deletions=$(echo "$diff_stat"  | grep -o '[0-9]* deletion'  | grep -o '[0-9]*')
    [ -n "$insertions" ] && [ "$insertions" -gt 0 ] && diff_str="${diff_str}${BOLD_GREEN}+${insertions}${RESET}"
    [ -n "$deletions"  ] && [ "$deletions"  -gt 0 ] && diff_str="${diff_str}${BOLD_RED}-${deletions}${RESET}"
  fi

  changed=$(echo "$porcelain" | grep -c "." 2>/dev/null || echo 0)
  if [ "${changed:-0}" -gt 0 ] 2>/dev/null; then
    G="${G} ${diff_str}${BRIGHT_YELLOW}~${changed}${RESET}"
  elif [ -n "$diff_str" ]; then
    G="${G} ${diff_str}"
  fi

  stash_count=$(git -C "$cwd" stash list 2>/dev/null | wc -l | tr -d ' ')
  [ "${stash_count:-0}" -gt 0 ] 2>/dev/null && G="${G} ${TEAL}≣${stash_count}${RESET}"

  case "$branch" in
    main|staging|develop) ;;
    *)
      # stacked MR: count from the parent branch of the same ticket (origin/<type>/<id>-*) when HEAD sits on it
      base=origin/main
      ticket=$(sed -nE 's#^[a-z]+/([0-9a-z]{8,})-.*#\1#p' <<<"$branch")
      if [ -n "$ticket" ]; then
        for ref in $(git -C "$cwd" for-each-ref --format='%(refname:short)' --merged HEAD "refs/remotes/origin/*/${ticket}-*" 2>/dev/null); do
          [ "$ref" = "origin/$branch" ] && continue
          [ "$(git -C "$cwd" rev-list --count "$ref..HEAD")" -lt "$(git -C "$cwd" rev-list --count "$base..HEAD")" ] && base=$ref
        done
      fi
      main_ahead=$(git -C "$cwd" rev-list --count "$base..HEAD" 2>/dev/null)
      [ "${main_ahead:-0}" -gt 0 ] 2>/dev/null && G="${G} ${DARK_BLUE}↟${main_ahead}${RESET}"
      ;;
  esac
fi
printf '%s\x1f%s' "${C:-}" "$G" > "$git_cache"
fi
L="${L}${G}"

# Prompt character (mirrors Starship: bold green on success, bold red on error)
if [ -n "$exit_code" ] && [ "$exit_code" != "0" ]; then
  prompt_char="${BOLD_RED}❯${RESET}"
else
  prompt_char="${BOLD_GREEN}❯${RESET}"
fi
L="${L} ${prompt_char}"

# ============================================================
# OUTPUT
# ============================================================
[ -n "${C:-}" ] && printf '%s\n' "$C"
printf '%s\n' "$L"
