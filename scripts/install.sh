#!/usr/bin/env bash
#
# scripts/install.sh — friendly installer for Reins.
#
# What it does, in plain language:
#   1. Confirms you have Node.js 18 or newer (Reins requires it — see
#      https://github.com/pegasi-ai/reins/blob/main/package.json, "engines").
#   2. Confirms you have npm (the tool Node uses to install packages).
#   3. Installs the Reins command-line tool:
#        npm install -g @pegasi-ai/reins
#      The `-g` (global) flag makes the `reins` command available from any
#      folder, not just this one.
#   4. Runs the setup wizard: `reins init`.
#      By default the wizard is interactive — it asks a handful of questions,
#      creates a policy file at ~/.openclaw/reins/policy.json, and wires the
#      pre-tool-use hook into Claude Code / OpenClaw.
#   5. Prints a one-screen summary of what got installed and where.
#
# What it deliberately does NOT do:
#   - Modify any policy after `reins init` has created it. If you want a
#     stricter starter, copy policies/starter-policy.json or
#     policies/compliance-strict.json into ~/.openclaw/reins/policy.json after
#     this script finishes. Both live in this repo.
#   - Connect to Reins Cloud unless you pass --sync-toolshield. The wizard
#     handles that; this script just forwards the flag.
#   - Uninstall anything. If something goes wrong mid-run this script exits
#     with a non-zero code and tells you the exact next command to try; it
#     never rolls back on your behalf.
#
# Usage:
#   scripts/install.sh                # interactive wizard, default preset
#   scripts/install.sh -y             # skip the "about to install" prompt
#   scripts/install.sh --preset balanced --non-interactive
#   scripts/install.sh --dry-run      # show every command without running it
#   scripts/install.sh --skip-install # just run `reins init`
#   scripts/install.sh --skip-init    # just install the CLI
#   scripts/install.sh -h             # print this help
#
# Preset choices (passed through to `reins init --security-level`):
#   permissive   reads allowed, writes/deletes ask, shell asks
#   balanced     reads allowed, writes ask, deletes denied, shell asks (recommended default)
#   strict       reads ask, writes ask, deletes denied, shell denied
#
#   Grounded in src/cli/init.ts in pegasi-ai/reins:
#   https://github.com/pegasi-ai/reins/blob/main/src/cli/init.ts
#
# Exit codes:
#   0  success
#   1  a prerequisite check failed (Node too old, npm missing, etc.)
#   2  the npm install step failed
#   3  the `reins init` step failed
#   4  invalid command-line arguments
#
# When something fails this script prints the exact next command to try,
# never just "install failed."
#
# Read-only until the point where it actually installs. You can safely run
# it with --dry-run to preview.

set -u

readonly MIN_NODE_MAJOR=18
readonly PKG="@pegasi-ai/reins"

# -----------------------------------------------------------------------------
# Argument parsing
# -----------------------------------------------------------------------------

assume_yes=0
dry_run=0
skip_install=0
skip_init=0
preset=""
modules=""
non_interactive=0
sync_toolshield=0
extra_init_args=()

print_help() {
  sed -n '2,55p' "$0" | sed 's/^# \{0,1\}//'
}

while (($#)); do
  case "$1" in
    -h|--help)
      print_help
      exit 0
      ;;
    -y|--yes)
      assume_yes=1
      shift
      ;;
    --dry-run)
      dry_run=1
      shift
      ;;
    --skip-install)
      skip_install=1
      shift
      ;;
    --skip-init)
      skip_init=1
      shift
      ;;
    --preset)
      shift
      if [ $# -eq 0 ]; then
        echo "error: --preset requires a value (permissive, balanced, or strict)" >&2
        exit 4
      fi
      preset="$1"
      shift
      ;;
    --preset=*)
      preset="${1#--preset=}"
      shift
      ;;
    --modules)
      shift
      if [ $# -eq 0 ]; then
        echo "error: --modules requires a comma-separated list" >&2
        exit 4
      fi
      modules="$1"
      shift
      ;;
    --modules=*)
      modules="${1#--modules=}"
      shift
      ;;
    --non-interactive)
      non_interactive=1
      shift
      ;;
    --sync-toolshield)
      sync_toolshield=1
      shift
      ;;
    --)
      shift
      extra_init_args+=("$@")
      break
      ;;
    -*)
      echo "error: unknown option: $1" >&2
      echo "run '$0 --help' for the flag list" >&2
      exit 4
      ;;
    *)
      echo "error: unexpected argument: $1" >&2
      exit 4
      ;;
  esac
done

case "$preset" in
  ""|permissive|balanced|strict) ;;
  *)
    echo "error: --preset must be one of: permissive, balanced, strict (got: $preset)" >&2
    exit 4
    ;;
esac

# -----------------------------------------------------------------------------
# Small helpers
# -----------------------------------------------------------------------------

say()  { printf '%s\n' "$*"; }
step() { printf '\n[%s] %s\n' "$1" "$2"; }
warn() { printf 'warn: %s\n' "$*" >&2; }
die()  { printf 'error: %s\n' "$*" >&2; exit "${2:-1}"; }

run() {
  # Print the command, then either execute or (in dry-run) note it was skipped.
  printf '    $ %s\n' "$*"
  if [ "$dry_run" -eq 1 ]; then
    printf '      (dry-run: not executed)\n'
    return 0
  fi
  "$@"
}

confirm() {
  local prompt="$1"
  if [ "$assume_yes" -eq 1 ] || [ "$dry_run" -eq 1 ]; then
    say "$prompt (auto-yes)"
    return 0
  fi
  # If stdin is not a terminal we cannot prompt safely — require -y.
  if [ ! -t 0 ]; then
    die "cannot prompt for confirmation (stdin is not a terminal). Re-run with -y to accept, or --dry-run to preview." 4
  fi
  local reply=""
  printf '%s [y/N] ' "$prompt"
  read -r reply
  case "$reply" in
    y|Y|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

# -----------------------------------------------------------------------------
# Prerequisite checks
# -----------------------------------------------------------------------------

step 1 "Checking prerequisites"

if ! command -v node >/dev/null 2>&1; then
  say "  node: not found"
  die "Node.js is not installed. Install it from https://nodejs.org (LTS is fine), then re-run this script."
fi

node_version_raw="$(node --version 2>/dev/null || true)"
# node --version prints like "v20.11.0"; strip leading v and take the major.
node_major="${node_version_raw#v}"
node_major="${node_major%%.*}"
case "$node_major" in
  ''|*[!0-9]*)
    die "could not parse node version (got: $node_version_raw). Install Node.js ${MIN_NODE_MAJOR}+ from https://nodejs.org and re-run."
    ;;
esac

if [ "$node_major" -lt "$MIN_NODE_MAJOR" ]; then
  say "  node: $node_version_raw (too old)"
  die "Reins requires Node.js ${MIN_NODE_MAJOR} or newer (see the \"engines\" block in pegasi-ai/reins package.json). Upgrade Node.js and re-run."
fi
say "  node: $node_version_raw (ok)"

if ! command -v npm >/dev/null 2>&1; then
  die "npm is not installed. It normally ships alongside Node.js — reinstall Node.js from https://nodejs.org, then re-run."
fi
say "  npm:  $(npm --version 2>/dev/null || echo unknown) (ok)"

# Warn if `reins` is already on PATH — we can still upgrade, but say so.
already_installed=0
if command -v reins >/dev/null 2>&1; then
  already_installed=1
  say "  reins: already installed at $(command -v reins)"
fi

# -----------------------------------------------------------------------------
# Confirmation summary
# -----------------------------------------------------------------------------

step 2 "About to run"

if [ "$skip_install" -eq 1 ]; then
  say "  - skip installing $PKG (--skip-install)"
else
  if [ "$already_installed" -eq 1 ]; then
    say "  - upgrade $PKG (npm install -g)"
  else
    say "  - install $PKG (npm install -g)"
  fi
fi

if [ "$skip_init" -eq 1 ]; then
  say "  - skip running 'reins init' (--skip-init)"
else
  init_args=()
  [ "$non_interactive" -eq 1 ]  && init_args+=("--non-interactive")
  [ -n "$preset" ]              && init_args+=("--security-level" "$preset")
  [ -n "$modules" ]             && init_args+=("--modules" "$modules")
  [ "$sync_toolshield" -eq 1 ]  && init_args+=("--sync-toolshield")
  init_args+=("${extra_init_args[@]+"${extra_init_args[@]}"}")
  if [ "${#init_args[@]}" -eq 0 ]; then
    say "  - run 'reins init' (interactive wizard)"
  else
    say "  - run 'reins init ${init_args[*]}'"
  fi
fi

if [ "$dry_run" -eq 1 ]; then
  say ""
  say "  (dry-run — no changes will be made)"
fi

if ! confirm "Proceed?"; then
  say "aborted by user."
  exit 0
fi

# -----------------------------------------------------------------------------
# Install
# -----------------------------------------------------------------------------

if [ "$skip_install" -eq 0 ]; then
  step 3 "Installing $PKG"
  if ! run npm install -g "$PKG"; then
    say ""
    say "The npm install step failed. Common causes:"
    say "  - permissions: try 'sudo npm install -g $PKG', or configure npm to install"
    say "    globals into a user-owned directory (see 'npm help prefix')."
    say "  - proxy: if you are behind a corporate proxy, set the npm proxy first:"
    say "      npm config set proxy http://your-proxy:port"
    say "  - registry: if your org uses a private mirror, run: npm config get registry"
    exit 2
  fi
else
  step 3 "Skipping install (--skip-install)"
fi

# -----------------------------------------------------------------------------
# Wizard
# -----------------------------------------------------------------------------

if [ "$skip_init" -eq 0 ]; then
  step 4 "Running 'reins init'"

  # Rebuild the flag list here so a dry-run above did not consume it.
  init_args=()
  [ "$non_interactive" -eq 1 ]  && init_args+=("--non-interactive")
  [ -n "$preset" ]              && init_args+=("--security-level" "$preset")
  [ -n "$modules" ]             && init_args+=("--modules" "$modules")
  [ "$sync_toolshield" -eq 1 ]  && init_args+=("--sync-toolshield")
  init_args+=("${extra_init_args[@]+"${extra_init_args[@]}"}")

  if ! run reins init "${init_args[@]+"${init_args[@]}"}"; then
    say ""
    say "'reins init' exited non-zero."
    say "  - Re-run it directly to see the interactive prompts:  reins init"
    say "  - Or run 'reins status' to see whether it partly completed."
    say "  - See docs/when-blocked.md in this repo for what to do next."
    exit 3
  fi
else
  step 4 "Skipping wizard (--skip-init)"
fi

# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------

step 5 "Done"
say ""
say "  Verify with:  reins status"
say "  Health check: bash scripts/health-check.sh   (once PR #6 lands)"
say "  Policy file:  ~/.openclaw/reins/policy.json"
say "  Audit log:    ~/.openclaw/reins/decisions.jsonl"
say ""
say "  If an agent action gets blocked, see docs/when-blocked.md."
say ""
