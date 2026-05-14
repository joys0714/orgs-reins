# Starter policies

Drop-in security policies you can hand to a fresh install of [Reins](https://github.com/pegasi-ai/reins). Each file is a complete `policy.json` that Reins will load from `~/.openclaw/reins/policy.json` on next run.

## What's here

| File | When to pick it |
|---|---|
| [`starter-policy.json`](./starter-policy.json) | Most orgs starting out. Mirrors Reins's built-in defaults and pins down the protected-paths list so secrets can't be written or deleted by an agent. |

More presets (e.g. a stricter `compliance-strict.json` for SOC2- or HIPAA-leaning environments) are tracked in the [target structure](../README.md) and will land in follow-up PRs.

## How to install one

1. Locate your Reins data directory. On most systems that's `~/.openclaw/reins/`. (If `reins init` has been run, it's there.)
2. Back up the existing file if you have one:
   ```bash
   cp ~/.openclaw/reins/policy.json ~/.openclaw/reins/policy.json.bak
   ```
3. Copy the starter over:
   ```bash
   cp policies/starter-policy.json ~/.openclaw/reins/policy.json
   ```
4. Verify it loaded:
   ```bash
   reins policy
   ```
   You should see each module (FileSystem, Shell, Browser, Gateway, Network) listed with its `action` for every method.

A non-technical-friendly walkthrough of these commands will live in `docs/onboarding.md` (forthcoming).

## What `starter-policy.json` does, in plain language

This policy is conservative by design. The short version:

- **Reading files is fine.** An agent can read source code, configs, logs without prompting.
- **Writing files asks first.** Any edit, create, or overwrite pauses for human approval.
- **Deleting files is blocked.** Not "ask" — blocked. Override has to be an explicit policy edit, not a click-through.
- **Running shell, browser, or network actions asks first.** Each one stops to ask a human.
- **Six paths are off-limits.** Even if a human approves a write or delete, the action is denied if the target is in this list:
  - `~/.ssh/**` — SSH private keys
  - `~/.gnupg/**` — GPG keyring
  - `~/.env` — environment-secrets file in the home directory
  - `~/.openclaw/reins/**` — Reins's own audit log and config (an agent can't tamper with the thing watching it)
  - `/etc/passwd` and `/etc/shadow` — system account database

The exact six match the [protected-paths list in Reins's own skill file](https://github.com/pegasi-ai/reins/blob/main/plugin/skills/reins/SKILL.md#what-gets-enforced), so an agent running this policy behaves the same way Reins's docs say it should.

## Schema reference

The file shape is defined by Reins's `SecurityPolicy` and `PersistedPolicy` types:

- [`src/types.ts`](https://github.com/pegasi-ai/reins/blob/main/src/types.ts) — `SecurityPolicy`, `SecurityRule`, valid `action` values (`ALLOW` / `DENY` / `ASK`)
- [`src/storage/PolicyStore.ts`](https://github.com/pegasi-ai/reins/blob/main/src/storage/PolicyStore.ts) — `PersistedPolicy` adds `version`, `createdAt`, `updatedAt`
- [`src/config.ts`](https://github.com/pegasi-ai/reins/blob/main/src/config.ts) — the upstream `DEFAULT_POLICY` this file mirrors
- [`src/core/Interceptor.ts`](https://github.com/pegasi-ai/reins/blob/main/src/core/Interceptor.ts) — how `denyPaths` and `allowPaths` are matched (glob: `*`, `**`, `?`; `~` is expanded to the user's home directory)

If you're editing the policy by hand, validate after with `reins policy` — Reins prints the loaded rule set so you can confirm your edits parsed correctly.

## Glossary

- **action** — what Reins does when an agent tries this method. One of `ALLOW` (just run it), `ASK` (pause for a human yes/no), `DENY` (refuse outright).
- **module / method** — Reins groups what an agent can do by the kind of thing it touches. `FileSystem.write` is "the agent is trying to write a file"; `Shell.bash` is "the agent is trying to run a shell command."
- **denyPaths** — a list of file-path patterns that get refused even if the method's `action` is `ALLOW` or `ASK`. A reverse-allowlist for the things you most want to protect.
- **policy.json** — the file Reins reads to decide what to allow, ask, or deny. Lives at `~/.openclaw/reins/policy.json`.
