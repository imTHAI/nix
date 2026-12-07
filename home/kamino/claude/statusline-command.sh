#!/usr/bin/env bash
# Claude Code statusline
# Format: 123k/1M · 23% 5h (2h10m) · 41% week (3d4h) · opus 5.5 medium   ~/dir (branch)
# Input: JSON from Claude Code via stdin (schema: code.claude.com/docs/en/statusline).
# Session cost is deliberately not shown: on a subscription it's list-price
# fiction, quotas are what actually limit usage.

input=$(cat)

# fr_FR locale makes printf expect a decimal comma: "23.5" from the JSON
# would be rejected as an invalid number. LC_ALL, not LC_NUMERIC: zsh.nix
# exports LC_ALL=fr_FR.UTF-8, which overrides every LC_* category.
export LC_ALL=C

reset='\033[0m'
dim='\033[38;5;245m'
text='\033[38;5;252m'
accent='\033[38;5;110m'
green='\033[38;5;114m'
orange='\033[38;5;215m'
red='\033[38;5;203m'

sep="${dim} · ${reset}"

# One jq pass instead of one per field: the script runs after every assistant
# message, and forking jq ~10 times was the bulk of its runtime.
# Fields are joined with \x1f, not a tab: tab is IFS whitespace, so read would
# collapse consecutive empty fields and shift every value after them.
IFS=$'\x1f' read -r model effort cwd ctx_used ctx_size ctx_pct \
  l_pct l_reset w_pct w_reset < <(echo "$input" | jq -r '[
    (.model.display_name // "claude"),
    (.effort.level // ""),
    (.workspace.current_dir // .cwd // ""),
    # Current context = what the last request sent. total_input_tokens is
    # not used: depending on version it has been cumulative over the session.
    ((.context_window.current_usage // {}) | ((.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0))),
    (.context_window.context_window_size // 0),
    (.context_window.used_percentage // ""),
    (.rate_limits.five_hour.used_percentage // ""),
    (.rate_limits.five_hour.resets_at // ""),
    (.rate_limits.seven_day.used_percentage // ""),
    (.rate_limits.seven_day.resets_at // "")
  ] | map(tostring) | join("\u001f")')

# Green < 50% < orange < 80% < red.
pct_color() {
  if [ "$1" -ge 80 ]; then printf '%s' "$red"
  elif [ "$1" -ge 50 ]; then printf '%s' "$orange"
  else printf '%s' "$green"
  fi
}

# Token count as 123k / 1M.
human_tokens() {
  local n=$1
  if [ "$n" -ge 1000000 ]; then
    # 1M, 1.5M: drop the decimal when it's zero.
    awk -v n="$n" 'BEGIN { v = n / 1000000; if (v == int(v)) printf "%dM", v; else printf "%.1fM", v }'
  elif [ "$n" -ge 1000 ]; then
    printf '%dk' $(( n / 1000 ))
  else
    printf '%d' "$n"
  fi
}

# Time until a reset epoch: 2h10m / 45m for the 5h window, 3d4h / 7h for the week.
until_reset() {
  local diff=$(( $1 - $(date +%s) ))
  [ "$diff" -le 0 ] && { printf 'now'; return; }
  local d=$(( diff / 86400 )) h=$(( (diff % 86400) / 3600 )) m=$(( (diff % 3600) / 60 ))
  if [ "$2" = long ]; then
    [ "$d" -gt 0 ] && printf '%dd%dh' "$d" "$h" || printf '%dh' "$h"
  else
    [ "$h" -gt 0 ] && printf '%dh%dm' "$h" "$m" || printf '%dm' "$m"
  fi
}

segs=()

# --- Context: tokens used / window size, colored by the auto-compact
# percentage Claude Code reports (that's what actually triggers compaction).
if [ "$ctx_size" -gt 0 ] 2>/dev/null; then
  if [ -n "$ctx_pct" ]; then
    c=$(pct_color "$(printf '%.0f' "$ctx_pct")")
  else
    c="$text"
  fi
  segs+=("${c}$(human_tokens "$ctx_used")${dim}/$(human_tokens "$ctx_size")${reset}")
fi

# --- Quotas: absent before the first API response and on API-key auth.
if [ -n "$l_pct" ]; then
  p=$(printf '%.0f' "$l_pct")
  segs+=("$(pct_color "$p")${p}%${reset}${text} 5h${dim} ($(until_reset "$l_reset"))${reset}")
fi
if [ -n "$w_pct" ]; then
  p=$(printf '%.0f' "$w_pct")
  segs+=("$(pct_color "$p")${p}%${reset}${text} week${dim} ($(until_reset "$w_reset" long))${reset}")
fi

# --- Model + effort level (effort absent on models without the parameter).
model_seg="${accent}$(printf '%s' "$model" | tr '[:upper:]' '[:lower:]')${reset}"
[ -n "$effort" ] && model_seg="${model_seg} ${text}${effort}${reset}"
segs+=("$model_seg")

# --- Folder, ~-abbreviated, with the git branch when inside a repo.
dir_seg=""
if [ -n "$cwd" ]; then
  dir_seg="${text}${cwd/#"$HOME"/"~"}${reset}"
  branch=$(git -C "$cwd" --no-optional-locks symbolic-ref --short HEAD 2>/dev/null)
  [ -n "$branch" ] && dir_seg="${dir_seg}${dim} (${branch})${reset}"
fi

out=""
for s in "${segs[@]}"; do
  [ -n "$out" ] && out="${out}${sep}"
  out="${out}${s}"
done
[ -n "$dir_seg" ] && out="${out}   ${dir_seg}"

printf "%b" "$out"
