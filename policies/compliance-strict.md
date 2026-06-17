# `compliance-strict.json`

A SOC2- / HIPAA-leaning preset for [Reins](https://github.com/pegasi-ai/reins). Default-deny on everything the agent could use to exfiltrate, mutate, or destroy regulated data, with a wide secret-paths denylist. Pair it with a Watchtower (Reins Cloud) org policy that *allowlists* the specific endpoints and tools your team actually needs.

Use this preset when the cost of a single mishandled file or outbound request — PHI in a screenshot, a `.env` printed to a log, a `curl` to an unapproved domain — is higher than the cost of every agent action stopping for human review.

If those tradeoffs don't apply to your team, [`starter-policy.json`](./starter-policy.json) is the more practical default.

## Audience

The IT, security, or compliance lead for an org with:

- SOC2 (Type II) controls in place around least-privilege and change management
- HIPAA Security Rule obligations around PHI access logging and minimum-necessary
- PCI DSS scope where cardholder data could be touched
- Internal policy that requires every agent action against production data to be human-approved

Not for individual developers running an agent on their own machine — that's what `starter-policy.json` is for.

## What the file actually says

The file is a complete `policy.json` you can drop into `~/.openclaw/reins/`. Reins's `PersistedPolicy` shape ([`src/storage/PolicyStore.ts`](https://github.com/pegasi-ai/reins/blob/main/src/storage/PolicyStore.ts)) is `version` + timestamps wrapping a `SecurityPolicy` ([`src/types.ts`](https://github.com/pegasi-ai/reins/blob/main/src/types.ts)).

### `defaultAction: "DENY"`

If an agent calls a method that isn't named in `modules`, Reins refuses. The built-in default is `ASK`; strict turns that into `DENY` so a new tool added by a future Reins release doesn't quietly slip through with a yes/no prompt.

### Module-by-module

| Module / method | Action | Why this preset chose it |
|---|---|---|
| `FileSystem.read` | `ASK` | The starter preset allows reads. Compliance-strict pauses, because a read of `customers.csv` or `patients.json` is a HIPAA "access" event that has to be logged with operator intent. |
| `FileSystem.write` | `ASK` + denyPaths | Writes pause for a human. Secret and system-config paths (next section) are denied outright even if a human says yes. |
| `FileSystem.delete` | `DENY` + denyPaths | Agent-driven deletion is off. Operators remove files themselves. |
| `Shell.bash` / `exec` / `spawn` | `DENY` | The agent does not get a shell. This is the single largest blast-radius capability Reins manages, and the strict posture is "never." If a workflow needs shell, an admin grants the specific command via a Watchtower rule. Mirrors the upstream `strict` preset's stance on `bash` and `exec` ([`src/cli/init.ts`](https://github.com/pegasi-ai/reins/blob/main/src/cli/init.ts)). |
| `Browser.navigate` / `click` / `type` / `evaluate` | `DENY` | Browser steering is off. Typing in particular is what submits credentials and confirms irreversible actions, so it goes first. |
| `Browser.screenshot` | `ASK` | Screenshots can capture PHI / PII on screen; the human approving the capture is also approving the storage of that capture. |
| `Gateway.sendMessage` | `DENY` | Outbound agent-to-customer messages are blocked. Customer-facing comms route through an approved, logged channel an admin operates. |
| `Network.fetch` / `request` | `DENY` | Outbound HTTP is the canonical exfil vector. Allowlist specific endpoints via a Watchtower org policy if a workflow needs them. |

### The denyPaths list (37 patterns)

Applied to every `FileSystem` method — `read`, `write`, `delete`. If the target matches any pattern, Reins's `Interceptor` rewrites the rule to `DENY` before the action runs (see [`src/core/Interceptor.ts`](https://github.com/pegasi-ai/reins/blob/main/src/core/Interceptor.ts), `applyPathPolicy`).

Grouped by what each pattern protects:

- **Reins's own hardcoded protected paths** (matches the always-block list in [`src/hooks/pre-tool-use.ts`](https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts) so the policy-level audit log records *which preset* denied the read/write, not only that the hook caught it):
  `~/.ssh/**`, `~/.gnupg/**`, `~/.env`, `~/.openclaw/reins/**`, `/etc/passwd`, `/etc/shadow`
- **System config and sudo**:
  `/etc/sudoers`, `/etc/sudoers.d/**`, `/etc/ssh/**`
- **Cloud-provider credentials**:
  `~/.aws/**`, `~/.azure/**`, `~/.config/gcloud/**`, `~/.kube/**`, `~/.docker/config.json`
- **Package-registry credentials**:
  `~/.npmrc`, `~/.pypirc`, `~/.cargo/credentials`, `~/.cargo/credentials.toml`
- **Shell history and `.netrc`** (often contains secrets and request URLs with tokens):
  `~/.bash_history`, `~/.zsh_history`, `~/.python_history`, `~/.netrc`
- **App secrets and generic secret directories** (matched anywhere in the tree):
  `**/.env`, `**/.env.*`, `**/secrets/**`, `**/credentials/**`, `**/private-keys/**`
- **Private keys and cert bundles** (by extension):
  `**/*.pem`, `**/*.key`, `**/*.p12`, `**/*.pfx`
- **SSH key files by canonical name** (in case they live outside `~/.ssh/`):
  `**/id_rsa`, `**/id_rsa.*`, `**/id_ed25519`, `**/id_ed25519.*`, `**/id_ecdsa`, `**/id_ecdsa.*`

Glob syntax follows Reins's `matchesGlob` in [`src/core/Interceptor.ts`](https://github.com/pegasi-ai/reins/blob/main/src/core/Interceptor.ts): `*` is any non-slash run of characters, `**` is any number of path segments, `?` is a single non-slash character, and a leading `~` is expanded to the user's home directory. `**/.env` matches `.env` at any depth, including paths like `apps/web/.env`.

## How to install it

This is byte-for-byte the same flow as `starter-policy.json`; the only difference is which file you copy.

1. Back up any existing policy:
   ```bash
   cp ~/.openclaw/reins/policy.json ~/.openclaw/reins/policy.json.bak
   ```
2. Copy the preset over:
   ```bash
   cp policies/compliance-strict.json ~/.openclaw/reins/policy.json
   ```
3. Verify it loaded:
   ```bash
   reins policy
   ```
   Confirm each module's `action` matches the table above.
4. Run the smoke test in the agent of your choice. Expect the agent to be blocked from running `Bash`, fetching any URL, or sending any message. That is the goal, not a misconfiguration.

A plain-language walkthrough of the install commands lives in `docs/onboarding.md` (forthcoming — see PR #4).

## Where this policy applies vs. where Watchtower applies

Reins enforces in two places, and they read different files:

- **The OpenClaw plugin (Interceptor)** reads `~/.openclaw/reins/policy.json` — the file this preset is — and evaluates every module/method call against it.
- **The Claude Code hooks** (`PreToolUse` / `PostToolUse`, [`src/hooks/pre-tool-use.ts`](https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts)) read `~/.openclaw/reins/policies.json` — a separate cache populated by `reins sync` from Watchtower. The shell-pattern denials, MCP-tool rules, and protected-path rewrites enforced by the Claude Code hook layer come from there.

So: installing this preset locks down the OpenClaw integration path. To get the same posture on the Claude Code hook path, push an equivalent rule set as a Watchtower org policy. The two layers compose — neither overrides the other.

Reins's hardcoded `DEFAULT_PROTECTED_PATHS` in the PreToolUse hook ([`src/hooks/pre-tool-use.ts`](https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts)) is always on regardless of policy, so even a deleted `policy.json` keeps the six baseline secret paths blocked at the hook layer.

## When you'll want to relax it

The preset is built for "default-deny, opt back in." The two safest ways to opt back in:

1. **Watchtower org policy** — Add `ALLOW` or `ASK` rules for the specific module/method combinations and domains your workflow needs. CRITICAL rules from Watchtower are immutable per the merge order in [`skill/SKILL.md`](https://github.com/pegasi-ai/reins/blob/main/skill/SKILL.md); the rest layer on top of this local file.
2. **Per-workflow `allowPaths`** — If an agent needs to write to a specific directory (say, `/workspace/reports/**`), add an `allowPaths` entry to `FileSystem.write` and keep this file's `denyPaths`. The Interceptor checks `denyPaths` before `allowPaths`, so the secret-path denylist still wins.

Avoid relaxing this file directly by flipping `DENY` to `ASK`. The audit trail reads more cleanly when "Reins blocked because policy was strict; an admin added the specific exception" rather than "a local edit weakened the strict posture and we can't tell when."

## Verifying changes

After any edit to `~/.openclaw/reins/policy.json`:

- `reins policy` re-prints the loaded rules — confirm your change parsed.
- `reins audit -n 20` shows the last 20 decisions including which rule fired.
- `python3 -m json.tool ~/.openclaw/reins/policy.json` catches JSON syntax errors before Reins tries to load it.

## Non-goals

- **Centralized policy distribution.** That's what Watchtower is for; this file is a starting point an admin pushes once.
- **Custom shell allowlists.** Strict denies shell; if you need specific commands, add them via Watchtower `shell_rules` rather than rewriting this preset.
- **A network allowlist.** Outbound HTTP is deny-by-default here. Allowlist specific endpoints with a Watchtower org policy that sets `Network.fetch` / `Network.request` to `ALLOW` with a fixed `allowPaths` list of URL globs.

## Glossary

- **action** — what Reins does when the agent tries a method. One of `ALLOW` (just run it), `ASK` (pause for a human yes/no), `DENY` (refuse outright).
- **module / method** — Reins groups what an agent can do by the kind of thing it touches. `FileSystem.write` is "the agent is trying to write a file"; `Shell.bash` is "the agent is trying to run a shell command."
- **denyPaths** — a list of file-path or URL patterns. If the target matches any pattern, Reins refuses, regardless of what the rule's `action` says.
- **allowPaths** — the inverse: if set, the target *must* match one of these patterns or the call is refused. `denyPaths` is checked first, so a denylisted target is still refused.
- **PHI / PII** — Protected Health Information (under HIPAA) / Personally Identifiable Information (broader). Both are categories of regulated data that need access logging and minimum-necessary handling.
- **Watchtower** — the centralized policy and audit service at `app.pegasi.ai`. Org admins push rules from there; they merge with this local file at enforcement time.
