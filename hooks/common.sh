#!/usr/bin/env bash
# Shared helpers for the quality-check hooks.
#
# Design rule for every hook in this directory: FAIL OPEN. A hook that cannot do
# its job (no jq, unreadable transcript, not a git repo, bad config) must exit 0
# silently and let the user's work continue. A quality gate is never allowed to
# become the reason someone cannot get work done.

set -u

# PROJECT_DIR is the project these hooks are running against - where the git
# repo, its state, and any per-project override live. PLUGIN_ROOT is where this
# plugin's own files (skills/, the bundled default config) live, which is a
# different place once this ships as a plugin installed into someone else's
# project. The fallback lets these scripts still work run by hand, or under the
# older standalone (non-plugin) layout.
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$PWD}"
PLUGIN_ROOT="${CLAUDE_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." >/dev/null 2>&1 && pwd)}"
PLUGIN_ROOT="${PLUGIN_ROOT:-$PROJECT_DIR}"
STATE_DIR="$PROJECT_DIR/.claude/state"

# The bundled config ships with the plugin; a project can override it without
# forking the plugin by dropping its own copy at .claude/quality-check.config.json.
CONFIG_FILE="$PROJECT_DIR/.claude/quality-check.config.json"
[ -f "$CONFIG_FILE" ] || CONFIG_FILE="$PLUGIN_ROOT/hooks/quality-check.config.json"

# No jq -> we cannot parse hook input at all. Fail open.
command -v jq >/dev/null 2>&1 || exit 0

# Hooks are fed their JSON on stdin. Helper scripts run by hand set
# HOOK_NO_STDIN=1 so sourcing this file never blocks on a terminal.
if [ "${HOOK_NO_STDIN:-0}" = "1" ]; then HOOK_INPUT="{}"; else HOOK_INPUT="$(cat)"; fi

# jq_in <filter> [default] - read a field out of the hook's stdin JSON.
jq_in() {
  local out
  out="$(printf '%s' "$HOOK_INPUT" | jq -r "$1 // empty" 2>/dev/null)" || out=""
  [ -n "$out" ] && printf '%s' "$out" || printf '%s' "${2-}"
}

# jq_cfg <filter> [default] - read a field out of quality-check.config.json.
# Uses `select(. != null)` rather than `// empty`: jq's `//` treats a literal
# `false` value the same as missing/null, which would make a config field that
# defaults to true impossible to turn off. `select` only filters true nulls.
jq_cfg() {
  local out
  [ -f "$CONFIG_FILE" ] || { printf '%s' "${2-}"; return; }
  out="$(jq -r "($1) | select(. != null)" "$CONFIG_FILE" 2>/dev/null)" || out=""
  [ -n "$out" ] && printf '%s' "$out" || printf '%s' "${2-}"
}

# mode_of <gate-name> <default> - "off" | "warn" | "block".
# QUALITY_CHECK_MODE in the environment overrides every gate, for a quick escape
# hatch without editing committed config.
mode_of() {
  if [ -n "${QUALITY_CHECK_MODE:-}" ]; then printf '%s' "$QUALITY_CHECK_MODE"; return; fi
  jq_cfg ".mode.$1" "$2"
}

# json_str <text> - JSON-encode a string (quotes included).
json_str() { printf '%s' "$1" | jq -Rs .; }

# warn <text> - non-blocking advisory, to both readers: systemMessage shows it to
# the user, additionalContext puts it in Claude's context. Claude Code reads
# additionalContext only inside hookSpecificOutput, next to the event's name; at
# the top level it is dropped without an error, and the gate then warns nobody but
# the user. On PreToolUse the tool call still goes ahead. On Stop, Claude gets one
# more turn to act on it, so every Stop hook that warns must exit early when
# `stop_hook_active` is true and speak once per state - never a loop.
warn() {
  local event
  event="$(jq_in '.hook_event_name')"
  [ -n "$event" ] || notify_user "$1"   # run by hand, no event to answer to
  jq -nc --arg m "$1" --arg e "$event" \
    '{systemMessage: $m, hookSpecificOutput: {hookEventName: $e, additionalContext: $m}}'
  exit 0
}

# notify_user <text> - a notice for the user alone; Claude does not see it.
notify_user() {
  jq -nc --arg m "$1" '{systemMessage: $m}'
  exit 0
}

# git_repo_root - echoes the repo root, or nothing if this is not a git repo.
git_repo_root() { git -C "$PROJECT_DIR" rev-parse --show-toplevel 2>/dev/null || true; }

# last_line_matching <transcript> <ere-pattern> - 1-based line number of the
# LAST line matching pattern in the transcript, or empty if none matched (or
# the transcript can't be read).
last_line_matching() {
  grep -nE "$2" "$1" 2>/dev/null | tail -n 1 | cut -d: -f1
}

# last_user_message_line <transcript> - 1-based line number of the last
# GENUINE user message. Tool results are also recorded as type "user" in the
# transcript, so they're excluded - otherwise every tool call would look like
# the start of a fresh request. So are entries Claude Code writes itself, marked
# `"isMeta":true`: invoking a skill adds its SKILL.md that way, after the Skill
# call, and counting it would hide the very read the skill gate looks for.
last_user_message_line() {
  grep -n '"type":"user"' "$1" 2>/dev/null | grep -v 'tool_result' | grep -v '"isMeta":true' \
    | tail -n 1 | cut -d: -f1
}

# transcript_tail_from <transcript> <line-number-or-empty> - the transcript
# content from that line to the end. An empty line number means "the whole
# transcript" (caller had nothing to anchor to).
transcript_tail_from() {
  local transcript="$1" from="${2:-1}"
  tail -n "+$from" "$transcript" 2>/dev/null
}

# resolve_skill <skill-name> - path to that skill's SKILL.md, or nothing.
# Checks the kit's plugins first (kit_roots), then falls back to a project that vendored the skill
# locally (`.claude/skills/` or `skills/` inside the project itself) - e.g. a
# project-local override of one skill, or the older standalone layout.
# kit_roots - the root of every plugin in this kit that this project has: this
# one, then its stack plugins (adk-backend, adk-desktop, adk-architecture). They
# ship separately, so a technical skill a workflow gate names usually lives in a
# sibling plugin, not here. Two layouts:
#   repository / --plugin-dir   <kit>/plugins/<plugin>/
#   installed from marketplace  <cache>/<marketplace>/<plugin>/<version>/; which
#                               siblings count comes from Claude Code's install
#                               registry: installed for the user, or for this
#                               project. The cache alone is not proof - an
#                               uninstalled version stays there, marked
#                               `.orphaned_at`, which is the fallback check when
#                               there is no registry.
# An installed copy of this plugin carries the whole repository, `plugins/`
# included, so there only the siblings count: a stack plugin the user did not
# install must not have its skills demanded by a gate.
kit_roots() {
  local d registry marketplace
  printf '%s\n' "$PLUGIN_ROOT"
  if [[ "$PLUGIN_ROOT" != */plugins/cache/* ]]; then
    for d in "$PLUGIN_ROOT"/plugins/*/; do
      [ -d "$d" ] && printf '%s\n' "${d%/}"
    done
    return
  fi
  marketplace="$(basename "$(dirname "$(dirname "$PLUGIN_ROOT")")")"
  registry="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/plugins/installed_plugins.json"
  if [ -f "$registry" ]; then
    jq -r --arg m "@$marketplace" --arg p "$PROJECT_DIR" '
      .plugins // {} | to_entries[]
      | select((.key | startswith("adk-")) and (.key | endswith($m)))
      | .value[] | select(.scope == "user" or .projectPath == $p) | .installPath' \
      "$registry" 2>/dev/null | sort -u | while read -r d; do [ -d "$d" ] && (cd "$d" && pwd); done
    return
  fi
  for d in "$PLUGIN_ROOT"/../../adk-*/; do
    [ -d "$d" ] || continue
    d="$(ls -d "$d"*/ 2>/dev/null | sort -V | while read -r v; do [ -e "$v.orphaned_at" ] || echo "$v"; done | tail -n 1)"
    [ -n "$d" ] && (cd "$d" && pwd)
  done
}

resolve_skill() {
  local name="$1" root
  while read -r root; do
    [ -f "$root/skills/$name/SKILL.md" ] && { printf '%s' "$root/skills/$name/SKILL.md"; return; }
  done < <(kit_roots)
  for root in "$PROJECT_DIR/.claude/skills" "$PROJECT_DIR/skills"; do
    [ -f "$root/$name/SKILL.md" ] && { printf '%s' "$root/$name/SKILL.md"; return; }
  done
}

# resolve_agent <agent-name> - path to that Task subagent's .md file, or nothing
# if it isn't installed anywhere this session can reach. Same search order as
# resolve_skill, for the same reason: a gate that names an agent the session
# cannot actually dispatch must no-op rather than block on it forever.
resolve_agent() {
  local name="$1" root
  while read -r root; do
    [ -f "$root/agents/$name.md" ] && { printf '%s' "$root/agents/$name.md"; return; }
  done < <(kit_roots)
  for root in "$PROJECT_DIR/.claude/agents" "$PROJECT_DIR/agents"; do
    [ -f "$root/$name.md" ] && { printf '%s' "$root/$name.md"; return; }
  done
}

# skill_ref_pattern <name|alternation> - ERE matching a transcript line where the
# skill was actually READ or INVOKED, not merely mentioned.
#
# The bare path `<skill>/SKILL.md` is NOT sufficient, which is the whole point of
# this helper: skills/README.md links every skill as `./<name>/SKILL.md`, so any
# turn that reads that file (or a plan doc, or a commit message quoting a path)
# would otherwise look like a read of the skill itself. One real transcript had
# 16 such lines for a single skill. Anchoring to the `file_path` argument of a
# tool call, or to the Skill tool's `skill` argument, matches only real use.
#
# The `skill` value carries the plugin namespace once this kit is installed as a
# plugin - `"skill":"adk-adlc:bug-fix"`, not `"skill":"bug-fix"` -
# so the prefix is optional here. Without it, the installed plugin's gates never
# saw a workflow start: the checkpoint gate silently never fired.
skill_ref_pattern() {
  printf '"file_path"[[:space:]]*:[[:space:]]*"[^"]*/(%s)/SKILL\\.md"|"skill"[[:space:]]*:[[:space:]]*"([^":]*:)?(%s)"' "$1" "$1"
}

# last_code_edit_line <transcript> - 1-based line number of the last Edit / Write
# / MultiEdit / NotebookEdit tool call on a CODE file (code_ext), or empty. Keys
# before file_path are skipped whatever their order, so the match does not
# depend on the order the model emitted the tool input in. Edits made through
# Bash (sed -i, a redirect) do not appear here - a known blind spot.
last_code_edit_line() {
  local ext
  ext="$(code_ext)"
  grep -n -oE '"name":"(Edit|Write|MultiEdit|NotebookEdit)","input":\{("[a-z_]+":("([^"\\]|\\.)*"|true|false|[0-9]+),)*"(file_path|notebook_path)":"[^"]*"' "$1" 2>/dev/null \
    | sed -E 's/^([0-9]+):.*"(file_path|notebook_path)":"([^"]*)"$/\1 \3/' \
    | while read -r n p; do printf '%s\n' "$p" | grep -Eq "$ext" && echo "$n"; done \
    | tail -n 1
}

# project_opted_in - true when this project chose the kit: its own settings
# enable the plugin (installed from any marketplace name; the core's earlier
# names - `agentic-development-kit` before 0.7, `adk-sdlc` in 0.7 - still count,
# so an upgraded repository stays opted in until its settings are updated), or it carries the
# kit's config at .claude/quality-check.config.json, which project-setup writes.
# A plugin installed at user scope is present in every repository on the machine;
# what it injects into a session belongs only in the repositories that asked.
project_opted_in() {
  [ -f "$PROJECT_DIR/.claude/quality-check.config.json" ] && return 0
  local f
  for f in "$PROJECT_DIR/.claude/settings.json" "$PROJECT_DIR/.claude/settings.local.json"; do
    [ -f "$f" ] || continue
    jq -e '(.enabledPlugins // {}) | to_entries
           | any((.key | startswith("adk-adlc@") or startswith("adk-sdlc@") or startswith("agentic-development-kit@")) and .value == true)' "$f" >/dev/null 2>&1 \
      && return 0
  done
  return 1
}

# code_ext - the regex deciding what counts as a code file, for the Stop gate and
# the checkpoint gate alike. Single definition on purpose: it used to be a literal
# duplicated in two scripts, both narrower than the shipped config, so the same
# change counted as code or not depending on whether the config file was found.
code_ext() {
  jq_cfg '.code_extensions' '\.(java|kt|kts|rs|ts|tsx|js|jsx|py|go|rb|php|cs|sql|sh|bash|yaml|yml|tf|gradle|xml|toml)$'
}

mkdir -p "$STATE_DIR" 2>/dev/null || true

# prune_state - drop session-scoped markers left behind by finished sessions.
# `reviewed` and `warned` are deliberately untouched: they track the state of the
# working tree, not a session, and deleting them would silently demand a re-review.
#
# Called ONLY from session-context.sh, once per session. It lives here rather than
# running at source time because common.sh is sourced by every hook - at source
# time this ran three times per file edit to do work that is worth doing once.
prune_state() {
  find "$STATE_DIR" -maxdepth 1 -type f \
    \( -name '*.blocks' -o -name '*.skillgate.*' -o -name '*.checkpointgate' \) \
    -mtime +7 -delete 2>/dev/null || true
  # review-gate's once-per-review locks are directories (mkdir is the atomic part).
  find "$STATE_DIR" -maxdepth 1 -type d -name '*.reviewgate.*' -mtime +7 \
    -exec rmdir {} + 2>/dev/null || true
}

# code_change_hash - a stable fingerprint of the working tree's uncommitted CODE
# changes (tracked edits and untracked new files alike), or nothing when there
# are none. Documentation-only work therefore never trips the quality gate.
#
# The fingerprint, not a boolean, is what gets recorded as "reviewed": once the
# code changes again, the old review no longer vouches for it.
code_change_hash() {
  local root ext files sum
  root="$(git_repo_root)"; [ -n "$root" ] || return 0
  ext="$(code_ext)"

  files="$(git -C "$root" status --porcelain --untracked-files=all 2>/dev/null \
           | sed 's/^...//' | sed 's/.* -> //' | grep -E "$ext" || true)"
  [ -n "$files" ] || return 0

  if command -v sha256sum >/dev/null 2>&1; then sum=sha256sum
  elif command -v shasum >/dev/null 2>&1; then sum="shasum -a 256"
  else return 0; fi

  { printf '%s\n' "$files"
    printf '%s\n' "$files" | while IFS= read -r f; do
      [ -f "$root/$f" ] && cat "$root/$f"
    done
  } | $sum | cut -d' ' -f1
}

# unit_prompt - the calling subagent's dispatch prompt: the first user message of its own
# transcript, <session dir>/<session_id>/subagents/agent-<agent_id>.jsonl, next to the
# session's. Empty when the layout is not found.
unit_prompt() {
  local id transcript sub
  id="$(jq_in '.agent_id')"; transcript="$(jq_in '.transcript_path')"
  [ -n "$id" ] && [ -n "$transcript" ] || return 0
  sub="$(dirname "$transcript")/$(jq_in '.session_id')/subagents/agent-$id.jsonl"
  [ -f "$sub" ] || sub="$(find "$(dirname "$transcript")" -name "agent-$id.jsonl" 2>/dev/null | head -n 1)"
  [ -n "$sub" ] && [ -f "$sub" ] || return 0
  jq -r 'select(.type == "user") | .message.content
         | if type == "string" then . else (map(select(.type == "text") | .text) | join("\n")) end' "$sub" 2>/dev/null \
    | head -n 400
}

# prompt_label <label> - the value after the first `<label>:` line of the unit's prompt (markdown
# bullets, bold or backticks around the label allowed).
prompt_label() {
  unit_prompt | sed -n "s/^[[:space:]\`*-]*$1[\`*]*:[[:space:]]*//p" | head -n 1
}

# unit_lane - the unit's lane, one path per line: its prompt's `lane: [...]` JSON array.
unit_lane() { prompt_label lane | jq -r '.[]? // empty' 2>/dev/null; }

# in_lane <repo-relative path> <lane> - true when a lane entry is the path, or a directory
# (ending in /) above it.
in_lane() {
  local entry
  while IFS= read -r entry; do
    entry="${entry#./}"
    [ -n "$entry" ] || continue
    case "$entry" in
      */) case "$1" in "$entry"*) return 0 ;; esac ;;
      *) [ "$1" = "$entry" ] && return 0 ;;
    esac
  done <<LANE
$2
LANE
  return 1
}
