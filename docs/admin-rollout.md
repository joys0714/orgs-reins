# Admin rollout guide

How to roll Reins out to a team — written for the IT, security, or ops
lead doing the deploy, not for the people who will use it day-to-day.

> If you are an individual user setting Reins up on your own machine,
> start with [onboarding.md](./onboarding.md) instead. This doc assumes
> you are doing the install for other people.

---

## Audience and scope

This guide is for the person who has to answer questions like:

- "Can we turn this on for the whole team without each engineer running
  a wizard by hand?"
- "Can a policy that says 'never delete production data' be enforced
  centrally, so an individual can't quietly disable it?"
- "When an agent gets blocked on someone's machine, where do I look?"
- "What do I tell our auditor?"

It does **not** cover writing custom policy rules (see Reins's upstream
[policy docs][rs-policy] for that) or building integrations on top of
Reins's library API.

[rs-policy]: https://github.com/pegasi-ai/reins/blob/main/src/storage/PolicyStore.ts

---

## Before you start: the four decisions

You need answers to these four questions before touching a keyboard.
Everything else in this guide assumes you have them.

| Decision | Options | Where it matters |
|----------|---------|------------------|
| **1. Central policy or per-device only?** | Reins Cloud (Watchtower) for central / local-only | Watchtower is what lets you push an `org policy` that individuals cannot override. Without it, every device is on its own. |
| **2. Which security preset is the team default?** | `permissive`, `balanced`, `strict` | Picks the starting policy. You can always edit afterward. `balanced` is the documented default. |
| **3. Per-device install or fleet-managed?** | Manual wizard per machine / scripted via MDM (mobile device management — Jamf, Intune, Workspace ONE, Kandji, etc.) or your existing config tool (Ansible, Chef, Puppet) | Drives whether you use the interactive wizard or the non-interactive flags below. |
| **4. Global hooks or project hooks?** | Global (every Claude Code session on the machine) / project-only (only when the user is in a specific repo) | Global is the right answer for an org rollout. Per-project is for engineers who want to scope Reins to one codebase. |

If you don't know what one of those words means, the
[glossary](./glossary.md) defines every term used in this repo.

---

## Step 1 — Decide if you want Reins Cloud (Watchtower)

**Watchtower** is the hosted side of Reins at `app.pegasi.ai`. It is what
makes "team rollout" different from "twelve individual installs that
happen to look the same on day one."

What Watchtower gives an admin:

1. **Org policies pushed on a schedule.** When you change a rule in the
   dashboard, every connected device picks it up the next time it syncs.
2. **Immutable CRITICAL rules.** A rule marked `CRITICAL` in the
   Watchtower org policy cannot be overridden by a local
   `~/.openclaw/reins/policy.json`. This is the answer to "can someone
   on the team turn off the production-deletion guard?" — no, not if you
   set it `CRITICAL` upstream.
3. **Centralized audit review.** Every block, approval, and warning from
   every connected device is appended to the local audit log
   (`~/.openclaw/reins/decisions.jsonl`) and queued for batch upload to
   the dashboard. You get one place to look instead of N laptops.
4. **Last-cached enforcement.** If a device goes offline, the most
   recent cached policy keeps enforcing. Reins is documented to
   "never fail open" — an unreachable Watchtower does not turn protection
   off ([upstream skill][rs-skill]).

[rs-skill]: https://github.com/pegasi-ai/reins/blob/main/skill/SKILL.md

**Recommendation.** If you are deploying to more than three people, use
Watchtower. The "twelve laptops with no shared truth" model gets painful
fast — drift between devices, no single audit view, no way to update a
rule everywhere at once.

Sign up at [app.pegasi.ai](https://app.pegasi.ai) before continuing if
you intend to use it; you will need the org's API key for the
non-interactive install below.

---

## Step 2 — Pre-seed a starter policy

Reins ships built-in default rules (defined in [`src/config.ts`][rs-config]),
but for a team rollout you almost always want to start from a vetted
policy file you have reviewed and approved.

Put your chosen starter at `~/.openclaw/reins/policy.json` on each
device. The file format is documented at
[`src/storage/PolicyStore.ts`][rs-policystore] (the `PersistedPolicy`
shape).

If this repo's [`policies/starter-policy.json`](../policies/starter-policy.json)
is the one you want (it mirrors Reins's built-in `balanced` preset and
adds an explicit deny list for the six protected paths), the deploy
script is just:

```bash
mkdir -p ~/.openclaw/reins
cp /path/to/orgs-reins/policies/starter-policy.json ~/.openclaw/reins/policy.json
```

> If you also use Watchtower, the policy merge order is:
> (1) Watchtower org → (2) Watchtower team → (3) this local file →
> (4) Reins built-in defaults. `CRITICAL` rules at level 1 cannot be
> overridden lower down. See the upstream [skill file][rs-skill] for
> the full merge order.

[rs-config]: https://github.com/pegasi-ai/reins/blob/main/src/config.ts
[rs-policystore]: https://github.com/pegasi-ai/reins/blob/main/src/storage/PolicyStore.ts

---

## Step 3 — Run the install non-interactively

The wizard at `reins init` works in interactive mode (asks each question
in a terminal prompt) and in non-interactive mode (reads its choices
from flags or environment variables). For a fleet install you want the
non-interactive path.

### Flags

```bash
reins init \
  --non-interactive \
  --security-level=balanced \
  --modules=FileSystem,Shell,Browser \
  --sync-toolshield \
  --json
```

What each flag does:

| Flag | What it does | Source |
|------|--------------|--------|
| `--non-interactive` | Suppress all prompts. Fail with a structured error if a required value is missing instead of asking. | [`src/cli/init.ts`][rs-init] |
| `--security-level=<preset>` | Pick `permissive`, `balanced`, `strict`, or `custom`. `custom` requires `--modules` explicitly. | [`src/cli/init.ts`][rs-init] |
| `--modules=<comma-list>` | Which tool modules Reins intercepts. The documented defaults are `FileSystem,Shell,Browser`. | [`src/cli/init.ts`][rs-init] |
| `--sync-toolshield` | Also install the ToolShield guardrails (a complementary safety layer). Skipped by default in non-interactive mode. | [`src/cli/init.ts`][rs-init] |
| `--json` | Print one line of JSON describing the result. Easier to parse in a deploy script than the human-friendly output. | [`src/cli/init.ts`][rs-init] |

[rs-init]: https://github.com/pegasi-ai/reins/blob/main/src/cli/init.ts

### Environment variables

You can pass the same choices through env vars instead of flags. This is
what you want in an MDM script that ships the same install command to
every device.

| Variable | Equivalent to |
|----------|---------------|
| `REINS_SECURITY_LEVEL` | `--security-level` |
| `REINS_MODULES` | `--modules` |
| `REINS_WATCHTOWER_API_KEY` | (no flag) — Watchtower API key |
| `REINS_WATCHTOWER_BASE_URL` | (no flag) — Watchtower URL, default `https://app.pegasi.ai` |

The env-var path for Watchtower credentials is the one to use for fleet
provisioning — the interactive wizard's signup flow asks for an email
address per user, which you do not want in a scripted install. With
both `REINS_WATCHTOWER_API_KEY` and `REINS_WATCHTOWER_BASE_URL` set,
Reins resolves credentials from the environment without writing a saved
config ([`src/storage/WatchtowerConfig.ts`][rs-wt-config]).

[rs-wt-config]: https://github.com/pegasi-ai/reins/blob/main/src/storage/WatchtowerConfig.ts

### Expected output (with `--json`)

On success Reins prints a single line of JSON like:

```json
{
  "ok": true,
  "configPath": "/Users/alice/.openclaw/config.json",
  "policyPath": "/Users/alice/.openclaw/reins/policy.json",
  "openclawHome": "/Users/alice/.openclaw",
  "restartRecommended": true,
  "warnings": [],
  "nextSteps": ["Restart OpenClaw gateway: openclaw gateway restart", "..."]
}
```

On failure it prints an `{"ok": false, "error": {...}}` envelope with
a `code` field your script can switch on. The error codes are listed
in [`src/cli/init.ts`][rs-init] — most useful are `E_OPENCLAW_NOT_FOUND`
(install OpenClaw first), `E_INVALID_OPTION` (typo in `--security-level`),
and `E_MISSING_REQUIRED` (you used `--security-level=custom` without
`--modules`).

> **Restart prompt.** When `restartRecommended` is true, the OpenClaw
> gateway needs `openclaw gateway restart` for the new hooks to take
> effect. Build that into the same deploy script — running `reins init`
> without the restart leaves the policy on disk but inactive.

---

## Step 4 — Install global hooks

By default `reins init` installs Claude Code hooks at the project level
(`./.claude/settings.json` — only fires inside that repo). For a team
rollout you almost certainly want the global location
(`~/.claude/settings.json` — fires for every Claude Code session that
user opens, anywhere on the machine).

Reins exposes this through its library API as
`installClaudeCodeHooks({ global: true })`
([`src/lib/hook-installer.ts`][rs-hooks]). The CLI wrapper does not
currently expose a `--global` flag during `reins init`, so for a
fleet install the practical pattern today is:

1. Run `reins init --non-interactive ...` (puts the policy file in
   place, registers the plugin).
2. Run a small Node script or `reins`-internal command to install
   global hooks. Until a `--global` flag lands upstream, the safest
   approach is to invoke the installer from a small wrapper script —
   ask the Reins team if you are deploying at scale and need this
   exposed.

> **What hooks actually do.** A *hook* is a script Claude Code runs
> before (`PreToolUse`) or after (`PostToolUse`) every tool call.
> Reins's `PreToolUse` hook exits with status `2` when an action is
> blocked, which causes Claude Code to surface the block message and
> stop. See the upstream [skill][rs-skill] for the full hook contract.

[rs-hooks]: https://github.com/pegasi-ai/reins/blob/main/src/lib/hook-installer.ts

---

## Step 5 — (Optional) Schedule daily scans

`reins scan` audits the OpenClaw and Claude Code configuration on the
device for common misconfigurations. `reins scan --monitor` compares
against a saved baseline and alerts when something drifts (a new
unsigned plugin, a hook that was removed, a permission that opened up).

The wizard offers to install a daily scheduled scan during the
interactive flow — under the hood it adds either a cron entry on Linux
or a `LaunchAgent` on macOS, both labelled with the marker
`# reins-watchtower-scan` so they are easy to find and remove
([`src/cli/scheduler.ts`][rs-sched]). The default schedule is `0 9 * * *`
(9am local time, daily).

For a fleet rollout this is also fine to install through your existing
config-management tool — the cron entry the wizard creates is just a
normal `reins scan --monitor` invocation.

[rs-sched]: https://github.com/pegasi-ai/reins/blob/main/src/cli/scheduler.ts

---

## Step 6 — Verify the rollout

On each device after the install, the deploy script should run:

```bash
reins status
```

`reins status` prints the connection state of Reins's hooks and
Watchtower, and exits 0 on success. A good rollout shows:

- Both `PreToolUse` and `PostToolUse` hooks installed in the expected
  settings file (project or global).
- Watchtower: `connected` (if you set the API key) or `not configured`
  (if you intentionally chose local-only).
- Policy: `~/.openclaw/reins/policy.json` exists and parses.

Triggering one block per device as a smoke test is also worth doing —
the [when-blocked runbook](./when-blocked.md) walks through what a
block looks like end-to-end. The simplest test is to ask Claude Code
to delete `/etc/passwd`; Reins's built-in always-block list catches
recursive root deletion patterns and similar destructive shell
commands per the upstream [skill][rs-skill].

---

## Day-2 admin: what to actually do once it's running

| Task | Command (per device) or where to look |
|------|---------------------------------------|
| **Push a policy change to the team** | Edit it in the Watchtower dashboard; devices pick it up next `reins sync` (or on the next scheduled sync). |
| **Make a rule un-overridable** | Mark it `CRITICAL` in the Watchtower org policy. Local edits cannot weaken it. |
| **Review what got blocked this week** | Watchtower dashboard. Or per device: `reins audit -n 200`. |
| **Pull latest policy + flush queued audit entries on a device** | `reins sync` |
| **See enforcement totals (allowed / blocked / approved)** | `reins stats` |
| **Temporarily disable enforcement on a device** (for incident response) | `reins disable` — re-enable with `reins enable`. Both are documented in the [skill file][rs-skill]. |
| **Upgrade to a new Reins version across the fleet** | Run `reins upgrade` via your config tool. Pin a specific version with `--version=X.Y.Z`. |

> **`reins disable` is not free.** It turns enforcement off on that
> device until `reins enable` runs. If your audit story depends on
> "Reins was on at the time of the action," make sure your team
> agreement is clear about when `disable` is allowed and who is
> notified. It also still appears in the audit log.

---

## Common rollout questions

**"Can a user just delete `~/.openclaw/reins/policy.json` to disable
their guard rails?"** They can delete the *local* policy file, but if
they are connected to Watchtower the org policy still applies — and
the `CRITICAL` rules in particular are documented as immutable from
the local side. Without Watchtower, removing the file falls back to
Reins's built-in defaults (which are still meaningful — the always-block
list of `rm -rf /`, `mkfs`, `dd` to disk device, fork bombs is
hard-coded in [`src/hooks/pre-tool-use.ts`][rs-pre], not in the policy
file).

**"What happens if Watchtower is unreachable?"** Reins keeps enforcing
the last cached policy. The upstream [skill][rs-skill] documents this
behavior explicitly: "If Watchtower is unreachable, last-cached
policies still enforce. Never fails open."

**"What happens if the hook script itself crashes?"** Reins is
documented to fail closed — any unhandled hook error blocks the
action ([README][rs-readme]). That is the safe default for a security
control but it does mean a buggy hook or a broken Node install will
look like "everything got blocked" to the user; `reins status` on
that device is the first thing to check.

**"How does this look on the audit side?"** Every decision (allow,
warn, block, approve) appends one JSON line to
`~/.openclaw/reins/decisions.jsonl` with timestamp, module, method,
decision, reason, and the tool that was invoked. The file is
append-only by convention — Reins itself never rewrites earlier
entries — which is what makes it useful as an audit artifact. Watchtower
uploads these in batches when connected.

[rs-pre]: https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts
[rs-readme]: https://github.com/pegasi-ai/reins/blob/main/README.md

---

## What this doc does not cover

- **Writing custom policy rules.** Use the Watchtower dashboard or
  edit `~/.openclaw/reins/policy.json` directly. The file format is
  documented at [`PolicyStore.ts`][rs-policystore].
- **Per-runtime nuance.** If your team runs agents through Hermes,
  Replit Agent, or another non-Claude-Code runtime, the hook contract
  may look different. The per-runtime sub-skills under `skills/` will
  cover those as they land.
- **Compliance mapping (SOC 2, HIPAA, etc.).** A stricter preset is
  planned at `policies/compliance-strict.json`. Until that lands,
  treat the starter policy as a starting point and tighten through
  Watchtower.
- **Removing Reins.** Out of scope here — see Reins's upstream docs
  for the uninstall path. The hooks can be removed via
  `uninstallClaudeCodeHooks` in [`hook-installer.ts`][rs-hooks].
