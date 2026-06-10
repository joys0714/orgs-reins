# scripts/

Small, focused shell scripts that help a non-technical user (or the admin
helping them) confirm Reins is set up and working.

## `health-check.sh` — "is everything wired up?"

A read-only diagnostic. Run it any time. It makes no changes to your system.

```bash
bash scripts/health-check.sh
```

Each check prints a single line tagged `[ok]`, `[warn]`, `[fail]`, or
`[skip]`. The exit code at the end summarises the run:

| Exit code | Meaning |
|-----------|---------|
| `0` | Every critical check passed. Reins is wired up. |
| `1` | At least one critical check failed. The script tells you which one and what to do. |
| `2` | Everything critical passed, but at least one warning is worth reviewing. |

### What it actually checks

The script groups its checks into six sections. Every check is grounded in
a specific file in the upstream [`pegasi-ai/reins`](https://github.com/pegasi-ai/reins)
repository — there is a `# source:` comment above each one in the script so
a reviewer can verify what it's checking against.

1. **Prerequisites.** Node.js 18 or newer (Reins's [`package.json`](https://github.com/pegasi-ai/reins/blob/main/package.json)
   declares Node 18+ as required) and `npm`.
2. **Reins CLI.** Whether `reins` is on your `PATH`, and what version. The
   binary is shipped by the `@pegasi-ai/reins` npm package.
3. **Data directory.** Whether Reins's working directory exists. Defaults to
   `~/.openclaw/reins`, overridable with the `OPENCLAW_HOME` environment
   variable, with a fall back to the legacy `~/.openclaw/clawreins` path
   from before the project was renamed. See [`src/core/data-dir.ts`](https://github.com/pegasi-ai/reins/blob/main/src/core/data-dir.ts).
4. **Policy files.** Whether your local `policy.json` (your own persisted
   rules, written by [`src/storage/PolicyStore.ts`](https://github.com/pegasi-ai/reins/blob/main/src/storage/PolicyStore.ts))
   or the Watchtower-synced `policies.json` cache (written by
   [`src/cli/commands/sync.ts`](https://github.com/pegasi-ai/reins/blob/main/src/cli/commands/sync.ts))
   is present. If neither is, Reins falls back to its built-in defaults.
5. **Claude Code hooks.** Whether the global hook file at
   `~/.claude/settings.json` — and, if present, the project-level
   `.claude/settings.json` in your current directory — actually contains
   Reins-installed hooks. The script greps for the `"_reins": true` marker
   key that the hook installer sets ([`src/lib/hook-installer.ts`](https://github.com/pegasi-ai/reins/blob/main/src/lib/hook-installer.ts)).
6. **Watchtower (optional).** Whether the `REINS_WATCHTOWER_API_KEY`
   environment variable is set, or the saved `config.json` has API
   credentials, per [`src/storage/WatchtowerConfig.ts`](https://github.com/pegasi-ai/reins/blob/main/src/storage/WatchtowerConfig.ts).
   Connecting to Watchtower is optional — Reins still enforces local
   policy without it.
7. **Audit log.** Whether `decisions.jsonl` exists and how many entries it
   has. A missing file is not a failure; it just means no agent action has
   gone through Reins yet on this machine.

### JSON output

If you want to drop the result into another tool — a monitoring dashboard, an
admin rollout script, a Slack bot — pass `--json`:

```bash
bash scripts/health-check.sh --json
```

That prints a single line of JSON with the shape:

```json
{"overall":"ok|warn|fail","ok":N,"warn":N,"fail":N,"checks":[…]}
```

### What it deliberately does not do

- It does not install or repair anything. If something is wrong, it tells
  you which `reins` command to run.
- It does not contact `app.pegasi.ai`, run any agent actions, or write any
  files. It is safe to wire into automation that runs every minute.
- It does not validate the *contents* of your policy — only that a policy
  file exists. To inspect rules, run `reins policy` directly.

### When you see a failure

The most common ones, and what to do:

| Failure | Fix |
|---------|-----|
| `reins on PATH` | `npm install -g @pegasi-ai/reins`, then `reins init`. |
| `data dir present` | Run `reins init` — the wizard creates the directory. |
| `global hooks installed` | Run `reins init` and answer "yes" when it offers to install hooks globally. |

For anything else, see the [when-blocked runbook](../docs/when-blocked.md)
or run `reins status` directly for a richer view of the same state.
