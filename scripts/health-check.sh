#!/usr/bin/env bash
#
# health-check.sh — is Reins wired up correctly on this machine?
#
# Safe to run any time. Read-only: makes no changes to your system or to any
# Reins file. Prints one line per check, ending in a summary line and exit code:
#
#   exit 0  — everything critical is in place
#   exit 1  — at least one critical check failed
#   exit 2  — passed, but with warnings worth reviewing
#
# Every check below is grounded in a specific file in pegasi-ai/reins. See the
# `# source:` comment above each check for the upstream reference.
#
# Usage:
#   bash scripts/health-check.sh
#   bash scripts/health-check.sh --json    # machine-readable single-line JSON

set -u

# ── output helpers ──────────────────────────────────────────────────────────

JSON_MODE=0
for arg in "$@"; do
  case "$arg" in
    --json) JSON_MODE=1 ;;
    -h|--help)
      sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
  esac
done

if [ -t 1 ] && [ "$JSON_MODE" -eq 0 ]; then
  C_OK="\033[32m"; C_WARN="\033[33m"; C_FAIL="\033[31m"; C_DIM="\033[2m"; C_RST="\033[0m"
else
  C_OK=""; C_WARN=""; C_FAIL=""; C_DIM=""; C_RST=""
fi

FAIL_COUNT=0
WARN_COUNT=0
OK_COUNT=0
JSON_ENTRIES=""

emit() {
  # emit <status> <label> <detail>
  local status="$1" label="$2" detail="$3"
  if [ "$JSON_MODE" -eq 1 ]; then
    # crude JSON-escape: backslash, double-quote, control chars
    local esc_detail
    esc_detail=$(printf '%s' "$detail" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr -d '\n\r\t')
    if [ -n "$JSON_ENTRIES" ]; then JSON_ENTRIES="$JSON_ENTRIES,"; fi
    JSON_ENTRIES="$JSON_ENTRIES{\"check\":\"$label\",\"status\":\"$status\",\"detail\":\"$esc_detail\"}"
  else
    case "$status" in
      ok)   printf "  ${C_OK}[ok]${C_RST}    %-32s ${C_DIM}%s${C_RST}\n"   "$label" "$detail" ;;
      warn) printf "  ${C_WARN}[warn]${C_RST}  %-32s %s\n"                 "$label" "$detail" ;;
      fail) printf "  ${C_FAIL}[fail]${C_RST}  %-32s %s\n"                 "$label" "$detail" ;;
      skip) printf "  ${C_DIM}[skip]${C_RST}  %-32s %s\n"                  "$label" "$detail" ;;
    esac
  fi
  case "$status" in
    ok)   OK_COUNT=$((OK_COUNT+1)) ;;
    warn) WARN_COUNT=$((WARN_COUNT+1)) ;;
    fail) FAIL_COUNT=$((FAIL_COUNT+1)) ;;
  esac
}

section() {
  [ "$JSON_MODE" -eq 1 ] && return
  printf "\n%s\n" "$1"
}

# ── resolve where Reins keeps its data ──────────────────────────────────────
# source: pegasi-ai/reins src/core/data-dir.ts
#   - $OPENCLAW_HOME overrides ~/.openclaw
#   - data dir is $OPENCLAW_HOME/reins, with a legacy fallback to
#     $OPENCLAW_HOME/clawreins for installs from before the rename

OPENCLAW_HOME_RESOLVED="${OPENCLAW_HOME:-$HOME/.openclaw}"
REINS_DATA_DIR_NEW="$OPENCLAW_HOME_RESOLVED/reins"
REINS_DATA_DIR_LEGACY="$OPENCLAW_HOME_RESOLVED/clawreins"

if [ -d "$REINS_DATA_DIR_NEW" ]; then
  REINS_DATA_DIR="$REINS_DATA_DIR_NEW"
  REINS_DATA_DIR_KIND="reins"
elif [ -d "$REINS_DATA_DIR_LEGACY" ]; then
  REINS_DATA_DIR="$REINS_DATA_DIR_LEGACY"
  REINS_DATA_DIR_KIND="legacy"
else
  REINS_DATA_DIR="$REINS_DATA_DIR_NEW"
  REINS_DATA_DIR_KIND="missing"
fi

# ── header ─────────────────────────────────────────────────────────────────

if [ "$JSON_MODE" -eq 0 ]; then
  printf "\n🪢  Reins health check\n"
  printf "${C_DIM}    data dir: %s${C_RST}\n" "$REINS_DATA_DIR"
fi

# ── 1. prerequisites ───────────────────────────────────────────────────────
# source: pegasi-ai/reins package.json — engines.node >= 18

section "Prerequisites"

if command -v node >/dev/null 2>&1; then
  NODE_VERSION=$(node --version 2>/dev/null | sed 's/^v//')
  NODE_MAJOR=$(printf '%s' "$NODE_VERSION" | cut -d. -f1)
  if [ -n "$NODE_MAJOR" ] && [ "$NODE_MAJOR" -ge 18 ] 2>/dev/null; then
    emit ok "node 18+" "v$NODE_VERSION"
  else
    emit fail "node 18+" "found v$NODE_VERSION — Reins requires Node 18 or newer"
  fi
else
  emit fail "node 18+" "not installed — install from https://nodejs.org"
fi

if command -v npm >/dev/null 2>&1; then
  emit ok "npm available" "$(npm --version 2>/dev/null)"
else
  emit fail "npm available" "not installed — ships with Node.js"
fi

# ── 2. reins CLI ───────────────────────────────────────────────────────────
# source: pegasi-ai/reins src/cli/index.ts

section "Reins CLI"

if command -v reins >/dev/null 2>&1; then
  REINS_VERSION=$(reins --version 2>/dev/null | tr -d '\n')
  emit ok "reins on PATH" "${REINS_VERSION:-version unknown}"
else
  emit fail "reins on PATH" "install with: npm install -g @pegasi-ai/reins"
fi

# ── 3. data directory ──────────────────────────────────────────────────────
# source: pegasi-ai/reins src/core/data-dir.ts

section "Data directory"

case "$REINS_DATA_DIR_KIND" in
  reins)
    emit ok "data dir present" "$REINS_DATA_DIR"
    ;;
  legacy)
    emit warn "data dir present" \
      "using legacy path $REINS_DATA_DIR — newer installs use $REINS_DATA_DIR_NEW"
    ;;
  missing)
    emit fail "data dir present" \
      "$REINS_DATA_DIR_NEW not found — run: reins init"
    ;;
esac

# ── 4. policy files ────────────────────────────────────────────────────────
# source:
#   - src/storage/PolicyStore.ts — local persisted policy lives at policy.json
#   - src/cli/commands/sync.ts   — Watchtower-synced rules cache to policies.json
# Either being present is enough; both is normal for a Watchtower-connected install.

section "Policy"

POLICY_LOCAL="$REINS_DATA_DIR/policy.json"
POLICY_SYNCED="$REINS_DATA_DIR/policies.json"

if [ -f "$POLICY_LOCAL" ]; then
  emit ok "local policy.json" "$POLICY_LOCAL"
elif [ -f "$POLICY_SYNCED" ]; then
  emit warn "local policy.json" \
    "missing — using built-in defaults plus Watchtower policies.json"
else
  emit warn "local policy.json" \
    "missing — Reins will fall back to its built-in DEFAULT_POLICY"
fi

if [ -f "$POLICY_SYNCED" ]; then
  emit ok "Watchtower policies.json" "$POLICY_SYNCED"
else
  emit skip "Watchtower policies.json" \
    "not present — only required if you sync from app.pegasi.ai"
fi

# ── 5. Claude Code hooks ───────────────────────────────────────────────────
# source: src/lib/hook-installer.ts
#   - global hooks live at ~/.claude/settings.json
#   - project hooks live at ./.claude/settings.json
#   - Reins-installed hooks are tagged with the JSON marker key "_reins": true
# We grep for the marker rather than parsing JSON to keep this script
# dependency-free. A `true` value on the same line is the success signal.

section "Claude Code hooks"

GLOBAL_SETTINGS="$HOME/.claude/settings.json"
PROJECT_SETTINGS="$PWD/.claude/settings.json"

check_hooks_file() {
  local label="$1" path="$2" requirement="$3"
  if [ ! -f "$path" ]; then
    case "$requirement" in
      required) emit fail "$label" "missing $path — run: reins init" ;;
      optional) emit skip "$label" "no $path (project-level hooks not installed here)" ;;
    esac
    return
  fi
  if grep -q '"_reins"[[:space:]]*:[[:space:]]*true' "$path" 2>/dev/null; then
    emit ok "$label" "$path"
  else
    case "$requirement" in
      required) emit fail "$label" "no Reins hooks in $path — run: reins init" ;;
      optional) emit warn "$label" "$path exists but has no Reins hooks" ;;
    esac
  fi
}

check_hooks_file "global hooks installed"  "$GLOBAL_SETTINGS"  required
check_hooks_file "project hooks installed" "$PROJECT_SETTINGS" optional

# ── 6. Watchtower connection ───────────────────────────────────────────────
# source: src/storage/WatchtowerConfig.ts
#   - resolveWatchtowerCredentials() first reads REINS_WATCHTOWER_{API_KEY,BASE_URL}
#     (with CLAWREINS_* legacy fallbacks), then falls back to config.json
# Optional check: Reins works without Watchtower; this just flags the state.

section "Watchtower (optional)"

WATCHTOWER_CONFIG="$REINS_DATA_DIR/config.json"

if [ -n "${REINS_WATCHTOWER_API_KEY:-}${CLAWREINS_WATCHTOWER_API_KEY:-}" ]; then
  emit ok "credentials" "REINS_WATCHTOWER_API_KEY set in environment"
elif [ -f "$WATCHTOWER_CONFIG" ]; then
  if grep -q '"apiKey"' "$WATCHTOWER_CONFIG" 2>/dev/null; then
    emit ok "credentials" "$WATCHTOWER_CONFIG"
  else
    emit warn "credentials" "$WATCHTOWER_CONFIG present but has no apiKey field"
  fi
else
  emit skip "credentials" \
    "not connected — Reins still enforces local policy; connect during: reins init"
fi

# ── 7. audit log ───────────────────────────────────────────────────────────
# source: src/storage/DecisionLog.ts and src/hooks/post-tool-use.ts
# Decisions are appended to decisions.jsonl on every tool call. A missing file
# just means no actions have run through Reins yet — not a failure.

section "Audit log"

DECISIONS_LOG="$REINS_DATA_DIR/decisions.jsonl"

if [ -f "$DECISIONS_LOG" ]; then
  # Use wc with stdin redirect to avoid the filename appearing in the output.
  LINE_COUNT=$(wc -l < "$DECISIONS_LOG" 2>/dev/null | tr -d ' ')
  emit ok "decisions.jsonl" "$DECISIONS_LOG (${LINE_COUNT:-0} entries)"
else
  emit skip "decisions.jsonl" \
    "no audit entries yet — the file appears on the first hook fire"
fi

# ── summary ────────────────────────────────────────────────────────────────

if [ "$JSON_MODE" -eq 1 ]; then
  if [ "$FAIL_COUNT" -gt 0 ]; then OVERALL="fail"
  elif [ "$WARN_COUNT" -gt 0 ]; then OVERALL="warn"
  else OVERALL="ok"
  fi
  printf '{"overall":"%s","ok":%d,"warn":%d,"fail":%d,"checks":[%s]}\n' \
    "$OVERALL" "$OK_COUNT" "$WARN_COUNT" "$FAIL_COUNT" "$JSON_ENTRIES"
else
  printf "\nSummary: ${C_OK}%d ok${C_RST}, ${C_WARN}%d warn${C_RST}, ${C_FAIL}%d fail${C_RST}\n" \
    "$OK_COUNT" "$WARN_COUNT" "$FAIL_COUNT"
  if [ "$FAIL_COUNT" -gt 0 ]; then
    printf "\n%sSome critical checks failed.%s See docs/when-blocked.md for the\n" "$C_FAIL" "$C_RST"
    printf "blocked-action runbook, or re-run %sreins init%s to repair the install.\n\n" "$C_DIM" "$C_RST"
  elif [ "$WARN_COUNT" -gt 0 ]; then
    printf "\nLooks usable, with %d warning(s) above worth reviewing.\n\n" "$WARN_COUNT"
  else
    printf "\nAll checks passed. Reins is wired up.\n\n"
  fi
fi

if [ "$FAIL_COUNT" -gt 0 ]; then exit 1; fi
if [ "$WARN_COUNT" -gt 0 ]; then exit 2; fi
exit 0
