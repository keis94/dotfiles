#!/bin/bash
# Antigravity CLI (agy) custom status line.
# Receives the session state as JSON on stdin; stdout is rendered below the prompt.
# Payload schema: https://antigravity.google/docs/cli/statusline
input=$(cat)

# ANSI colors ($'...' embeds actual ESC byte)
GRN=$'\033[32m'
YLW=$'\033[33m'
CYN=$'\033[36m'
MAG=$'\033[35m'
ORG=$'\033[38;5;214m'
RED=$'\033[31m'
DIM=$'\033[2m'
RST=$'\033[0m'

IFS=$'\t' read -r model effort state mode ctx_total ctx_used ctx_used_pct \
  sandbox cost subagents tasks artifacts pending width < <(
  echo "$input" | jq -r '[
    (.model.display_name // .model.id // "Unknown"),
    (.model.effort // "-"),
    (.agent_state // "-"),
    (.cycle_mode // "-"),
    (.context_window.context_window_size // 0),
    (.context_window.total_input_tokens // 0),
    (.context_window.used_percentage // 0),
    (if .sandbox.enabled then "on" else "off" end),
    (.cost.total_usd // 0),
    ([.subagents[]? | select(.status == "running")] | length),
    (.task_count // 0),
    (.artifact_count // 0),
    (.pending_input_count // 0),
    (.terminal_width // 0)
  ] | @tsv' 2>/dev/null
)
model=${model:-Unknown}
effort=${effort:--}
state=${state:--}
mode=${mode:--}
ctx_total=${ctx_total:-0}
ctx_used=${ctx_used:-0}
ctx_used_pct=${ctx_used_pct:-0}
sandbox=${sandbox:-off}
cost=${cost:-0}
subagents=${subagents:-0}
tasks=${tasks:-0}
artifacts=${artifacts:-0}
pending=${pending:-0}
width=${width:-0}

# Float-tolerant truncation (bash printf '%d' chokes on values like "42.5")
to_int() {
  awk -v v="$1" 'BEGIN { printf "%d", v }'
}

# Percentage to 1 decimal, trailing .0 dropped
fmt_pct1() {
  awk -v v="$1" 'BEGIN { s = sprintf("%.1f", v); sub(/\.0$/, "", s); print s }'
}

# Number formatter (comma-separated)
fmt_num() {
  awk -v v="$1" 'BEGIN {
    n = int(v); s = ""
    while (n > 999) { s = "," sprintf("%03d", n%1000) s; n = int(n/1000) }
    print n s
  }'
}

# Usage color: <50 green, 50-79 yellow, >=80 red
pct_color() {
  if   [ "$1" -ge 80 ]; then printf '%s' "$RED"
  elif [ "$1" -ge 50 ]; then printf '%s' "$YLW"
  else printf '%s' "$GRN"
  fi
}

# Progress bar (10 segments, color by usage)
make_bar() {
  local pct=$(to_int "$1")
  local filled=$(( pct / 10 ))
  [ "$filled" -gt 10 ] && filled=10
  [ "$filled" -lt 0 ] && filled=0
  local color=$(pct_color "$pct")

  local bar=""
  local i=0
  while [ $i -lt $filled ]; do
    bar="${bar}${color}●${RST}"
    i=$(( i + 1 ))
  done
  while [ $i -lt 10 ]; do
    bar="${bar}${DIM}○${RST}"
    i=$(( i + 1 ))
  done
  printf '%s' "$bar"
}

# seconds -> "6d13h" / "2h14m" / "45m" (quota payload gives a relative reset,
# so no cross-platform date parsing is needed)
fmt_eta() {
  awk -v s="$1" 'BEGIN {
    s = int(s)
    if (s <= 0) { print "now"; exit }
    d = int(s / 86400); h = int((s % 86400) / 3600); m = int((s % 3600) / 60)
    if (d > 0)      printf "%dd%dh", d, h
    else if (h > 0) printf "%dh%dm", h, m
    else            printf "%dm", m
  }'
}

# Line 1: state | model[·effort] | tokens / window (used%) [| mode] [| sandbox] [| counters]
case "$state" in
  idle)                    state_color=$GRN;  state_label="ready" ;;
  working|tool_use)        state_color=$CYN;  state_label=$state ;;
  reviewing)               state_color=$MAG;  state_label=$state ;;
  error)                   state_color=$RED;  state_label=$state ;;
  authenticating|initializing) state_color=$YLW; state_label=$state ;;
  *)                       state_color=$DIM;  state_label=$state ;;
esac

# The third-party quota line is worth a row whenever a third-party model is
# selected, even at 0% used: the CLI only refreshes quota at startup and during
# long turns, so a fresh switch to Claude/GPT would otherwise show nothing.
case "$model" in
  Gemini*|gemini*|Orchestrator*|Unknown) tp_force=0 ;;
  *)                                     tp_force=1 ;;
esac

# display_name often already carries the effort ("Gemini 4 Argon (Medium)");
# drop that suffix so it is not printed twice.
if [ "$effort" != "-" ]; then
  model_lc=$(printf '%s' "$model" | tr '[:upper:]' '[:lower:]')
  effort_suffix=" (${effort})"
  if [ "${model_lc%"$effort_suffix"}" != "$model_lc" ]; then
    model=${model:0:$(( ${#model} - ${#effort_suffix} ))}
  fi
fi

model_seg="${GRN}${model}${RST}"
if [ "$effort" != "-" ]; then
  case "$effort" in
    high)  effort_color=$YLW ;;
    xhigh) effort_color=$ORG ;;
    max)   effort_color=$RED ;;
    *)     effort_color=$DIM ;;
  esac
  model_seg="${model_seg}${DIM}·${RST}${effort_color}${effort}${RST}"
fi

ctx_pct_int=$(to_int "$ctx_used_pct")
ctx_color=$(pct_color "$ctx_pct_int")
if [ "$(to_int "$ctx_total")" -gt 0 ]; then
  ctx_seg="$(fmt_num "$ctx_used") / $(fmt_num "$ctx_total") (${ctx_color}$(fmt_pct1 "$ctx_used_pct")%${RST})"
else
  ctx_seg="$(fmt_num "$ctx_used") tokens"
fi

line1="${state_color}${state_label}${RST} | ${model_seg} | ${ctx_seg}"
[ "$mode" != "-" ] && line1="${line1} | ${MAG}${mode}${RST}"
[ "$sandbox" = "on" ] && line1="${line1} | ${CYN}sandbox${RST}"

counters=""
[ "$subagents" -gt 0 ] 2>/dev/null && counters="${counters} ${CYN}▸${subagents}${RST}"
[ "$tasks" -gt 0 ]     2>/dev/null && counters="${counters} ${YLW}⚙${tasks}${RST}"
[ "$artifacts" -gt 0 ] 2>/dev/null && counters="${counters} ${DIM}◆${artifacts}${RST}"
[ "$pending" -gt 0 ]   2>/dev/null && counters="${counters} ${ORG}↵${pending}${RST}"
[ -n "$counters" ] && line1="${line1} |${counters}"

printf '%s\n' "$line1"

# Line 2: Gemini quota + cost. Line 3: third-party (Claude/GPT) quota, which
# only appears once something has actually consumed it.
# Each line keeps a bar variant, a bar-less variant for narrow terminals, and an
# ANSI-free copy of the bar variant to measure against terminal_width.
gem=""; gem_slim=""; gem_plain=""
tp="";  tp_slim="";  tp_plain=""
while IFS=$'\t' read -r bucket remaining amount eta; do
  [ -z "$bucket" ] && continue
  case "$bucket" in
    3p-*) group=tp;  label="3rd party ${bucket#3p-}" ;;
    *)    group=gem; label=${bucket#gemini-} ;;
  esac
  if [ "$remaining" != "-" ]; then
    # remaining_fraction -> used percentage
    used_pct=$(awk -v r="$remaining" 'BEGIN { printf "%.4f", (1 - r) * 100 }')
    # Hide an untouched third-party bucket instead of spending a whole line on it.
    if [ "$group" = tp ] && [ "$tp_force" = 0 ] \
      && [ "$(awk -v u="$used_pct" 'BEGIN { print (u < 0.05) ? 1 : 0 }')" = 1 ]; then
      continue
    fi
    pct=$(fmt_pct1 "$used_pct")
    seg="${ORG}${label}${RST} $(make_bar "$used_pct") ${pct}%"
    seg_slim="${ORG}${label}${RST} $(pct_color "$(to_int "$used_pct")")${pct}%${RST}"
    seg_plain="${label} .......... ${pct}%"
  elif [ "$amount" != "-" ]; then
    # buckets that report an absolute remainder instead of a fraction
    seg="${ORG}${label}${RST} $(fmt_num "$amount") left"
    seg_slim="$seg"
    seg_plain="${label} $(fmt_num "$amount") left"
  else
    continue
  fi
  if [ "$eta" != "-" ]; then
    seg="$seg ${DIM}~$(fmt_eta "$eta")${RST}"
    seg_slim="$seg_slim ${DIM}~$(fmt_eta "$eta")${RST}"
    seg_plain="$seg_plain ~$(fmt_eta "$eta")"
  fi
  if [ "$group" = tp ]; then
    tp="${tp:+$tp | }$seg"
    tp_slim="${tp_slim:+$tp_slim | }$seg_slim"
    tp_plain="${tp_plain:+$tp_plain | }$seg_plain"
  else
    gem="${gem:+$gem | }$seg"
    gem_slim="${gem_slim:+$gem_slim | }$seg_slim"
    gem_plain="${gem_plain:+$gem_plain | }$seg_plain"
  fi
done < <(
  echo "$input" | jq -r '
    (.quota // {}) | to_entries[]
    | select(.value.disabled != true)
    | [ .key,
        (if .value.remaining_fraction != null then (.value.remaining_fraction | tostring) else "-" end),
        (if .value.remaining_amount != null then (.value.remaining_amount | tostring) else "-" end),
        (.value.reset_in_seconds // "-" | tostring)
      ] | @tsv' 2>/dev/null
)

# Bars are the first thing to go when the terminal is too narrow for them.
too_wide() {
  [ "$width" -gt 0 ] 2>/dev/null && [ "$1" -gt "$width" ]
}

cost_int=$(to_int "$(awk -v c="$cost" 'BEGIN { printf "%d", c * 1000 }')")
if [ -n "$gem" ] || [ "$cost_int" -gt 0 ]; then
  cost_fmt=$(awk -v c="$cost" 'BEGIN { printf "%.2f", c }')
  too_wide $(( ${#gem_plain} + ${#cost_fmt} + 4 )) && gem=$gem_slim
  printf '%s$%s\n' "${gem:+$gem | }" "$cost_fmt"
fi

if [ -n "$tp" ]; then
  too_wide "${#tp_plain}" && tp=$tp_slim
  printf '%s\n' "$tp"
fi

exit 0
