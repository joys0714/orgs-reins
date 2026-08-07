---
description: Use when a teammate is running Reins alongside an agent runtime called "Hermes" and needs to understand what Reins can and cannot enforce for that runtime today. As of this doc, Reins has NO first-party Hermes integration — the word "Hermes" does not appear anywhere in `pegasi-ai/reins`. Load this whenever Hermes is mentioned alongside Reins, "the Hermes agent," a Hermes-based rollout, or "does Reins protect our Hermes users?" so the operator hears the honest coverage picture before promising anyone that Hermes is covered.
---

# Reins on Hermes

**Bottom line first, so no one has to scroll:** Reins does not currently ship a Hermes-specific integration. Nothing in the `pegasi-ai/reins` codebase — not `README.md`, not `openclaw.plugin.json`, not the `reins init` wizard, not `plugin/skills/reins/SKILL.md` — mentions Hermes. That does not mean Reins can never protect a Hermes-based rollout; it means the coverage today comes entirely from a single indirect channel (MCP, defined below) and everything else is a compensating control that Hermes itself has to provide.

This sub-skill is for the non-technical operator who has been told "we use Hermes, we're rolling out Reins, are our Hermes users covered?" The honest, useful answer is *"partially, through MCP, and only if the Hermes runtime routes tool calls through an MCP server that Reins is watching."* The rest of this doc explains exactly what that means, what it does not cover, and how to avoid over-promising coverage to a compliance reviewer.

If you're new to Reins itself (what a block message looks like, how the audit log works, what `reins policy` does), read the top-level `SKILL.md` first — this doc assumes you already know the basics.

## First, confirm which "Hermes" you mean

The word "Hermes" is common in developer tooling — there is more than one product using it, and Reins is not integrated with any of them today. Before writing an internal doc that says "we run Hermes," pin down which of the following the team means:

- An in-house or partner agent runtime your org calls "Hermes."
- A public LLM- or agent-adjacent project that happens to use the name.
- A messaging or ops product with "Hermes" in the name.

**Why this matters:** each has a different tool-call surface, a different hook API (if any), and a different compliance posture. A doc that says "Reins works with Hermes" without saying which Hermes will mislead the reader.

If you cannot get a clear answer from the person asking, that is itself the answer to give the compliance reviewer: *"we haven't yet confirmed which Hermes runtime is in scope, so we have not validated Reins coverage for it."* Do not fill in the blank yourself.

## What Reins integrates with today (for comparison)

To be able to answer "does Reins cover Hermes?" honestly, it helps to know what Reins does cover, straight from the repo:

- **Claude Code** — via `PreToolUse` and `PostToolUse` hooks, wired up by `reins init` writing entries into `.claude/settings.json`. Every `Bash`, `Edit`, `MultiEdit`, `Write`, and MCP tool call passes through Reins first.
- **OpenClaw** — via a plugin (`openclaw.plugin.json`) registered in `~/.openclaw/openclaw.json` under `plugins.entries.reins`. Reins uses OpenClaw's `before_tool_call`, `message_received`, and `before_message_write` hooks. Approvals go out on WhatsApp or Telegram through the OpenClaw gateway.
- **Any MCP-compatible agent** — as long as the agent's MCP tool calls flow through a hook point Reins controls (see below).

Everything else, including Hermes, is *not on this list*.

## The MCP path — the one integration surface that might already cover Hermes

Model Context Protocol (MCP) is the open standard that lets an agent call external tools — Notion, Gmail, a database, a custom internal API — over a shared wire format. Reins evaluates MCP tool calls against your MCP policy rules exactly the same way it evaluates a `Bash` command: pre-tool-use, synchronous, allow / warn / ask / deny.

So the honest way to think about Reins-and-Hermes coverage today is:

- **If your Hermes runtime makes tool calls by talking to an MCP server that Reins is watching**, those tool calls are enforceable. A Hermes-driven Notion delete or Gmail send is subject to the same MCP rules that block those actions in an OpenClaw or Claude Code session.
- **If your Hermes runtime does its work by running shell commands, editing files, or calling APIs directly (not through MCP)**, Reins does not see any of it. There is no Hermes-side hook Reins can register into.

Two caveats to teach carefully:

- **Enforcement happens where Reins is running**, not inside the Hermes runtime. The MCP server has to be somewhere Reins can hook into — typically the same machine or environment where the `@pegasi-ai/reins` CLI and its MCP interceptor live. If the MCP server is a third-party hosted service with no Reins presence, Reins is not in the loop.
- **The audit trail lives with the MCP server**, not with Hermes. Look at `~/.openclaw/reins/decisions.jsonl` on the machine hosting the MCP interceptor for a record of what Hermes tried and what Reins decided.

TODO — the exact operator ergonomics for connecting Reins to a shared MCP server used by a non-integrated runtime like Hermes are not yet documented in `pegasi-ai/reins`. Ask the Reins team for a runbook before telling a Hermes-heavy team they are covered on the MCP surface.

## What Reins currently does NOT do for Hermes

Say this out loud when you brief your team, so no one thinks they've got coverage they don't. As of this doc, none of the following exist:

- **No block on shell commands run by the Hermes runtime.** If Hermes has a "run this command" tool that executes in its own environment, Reins cannot see or stop it.
- **No block on file edits made by the Hermes runtime.** Protected paths like `~/.ssh`, `~/.gnupg`, `~/.env`, `/etc/passwd`, `/etc/shadow` — Reins enforces these for Claude Code and OpenClaw file-tool calls, not for a Hermes runtime that writes files directly.
- **No approval flow for Hermes actions.** The `!approve` / `!deny` WhatsApp / Telegram flow depends on OpenClaw hooks (`before_tool_call`, `message_received`, `before_message_write`) — Hermes does not register with those.
- **No `reins audit` entries for Hermes-side actions.** The audit log only contains decisions Reins made, and Reins never saw the action.
- **No `reins init` step for Hermes.** The wizard offers Claude Code and OpenClaw. Hermes is not on the menu.
- **No Reins skill loaded automatically into a Hermes conversation.** The skill installer targets `~/.claude/skills/reins/` — a Claude Code path — not any Hermes-side location.

If a compliance reviewer asks *"will Reins prevent our Hermes agent from `rm -rf`-ing a project directory or exfiltrating an API key?"* the truthful answer today is **no, not directly.** What can protect against that is a combination of (a) not putting real secrets somewhere Hermes can read, (b) whatever native controls the Hermes runtime provides, and (c) routing any auditable outbound tool call through an MCP surface Reins is on.

## Compensating controls to lean on

Because Reins does not cover the Hermes runtime surface, you need to lean on controls that Hermes itself (or your infrastructure) provides. None of the below are Reins features — they are things your ops team must enforce independently.

1. **Route every auditable outbound tool call through your org's shared MCP server.** That is the one surface where Reins genuinely enforces. If a workflow touches Notion, Gmail, a database, an internal API — insist it goes over MCP, not over a Hermes-native connector.
2. **Give the Hermes runtime the least-privileged credentials you can.** Assume anything the Hermes environment can read, the Hermes agent can read. Read-only tokens, short-lived credentials, and scoped API keys bound the blast radius even without Reins in the shell path.
3. **Use whatever native controls the Hermes runtime ships.** Per-action confirmation prompts, tool-use allowlists, human-in-the-loop review — if Hermes has them, turn them on. They are not Reins, but they are the enforcement layer that applies inside the Hermes runtime.
4. **Never assume "installed Reins on my laptop" covers Hermes.** A user who has run `reins init` locally has protected their Claude Code and OpenClaw sessions. Their Hermes usage is on a separate track.
5. **Log where you can, even if Reins is not in the loop.** If Hermes exposes its own activity or audit log, ingest it into whatever central log store you use. That log is not `~/.openclaw/reins/decisions.jsonl`, and combining the two is a manual step today.

## What a real Reins-and-Hermes integration would need

This section is for the person who asks *"OK, so what would it take to close the gap?"* The answer, looking at how OpenClaw and Claude Code plug in today:

- **A hook point in Hermes analogous to OpenClaw's `before_tool_call`** — a synchronous callback that fires before any tool the agent tries to use, and that can return ALLOW / WARN / ASK / DENY back to the runtime. Without this, Reins has no place to enforce a policy from.
- **A plugin manifest analogous to `openclaw.plugin.json`** — telling Hermes what hooks Reins wants to subscribe to and what configuration Reins needs (approval channel, default action).
- **A `reins init` wizard step for Hermes** — that (a) checks whether Hermes is installed, (b) writes plugin config into whatever config file Hermes uses, and (c) tells the operator to restart the Hermes runtime for the plugin to load. Nothing like this exists in `src/cli/init.ts` today.
- **A skill install path for Hermes** — if Hermes has a skill or prompt-extension mechanism, `reins init` would need to know how to install the Reins skill there. The current installer only knows about `~/.claude/skills/reins/`.
- **A channel-context mechanism** — so that approvals prompted by a Hermes-side action can be routed back to the right human on WhatsApp / Telegram. Today this exists only for OpenClaw, via `ChannelContextStore` and `message_received`.

If a customer or teammate asks for any of the above, that is genuine product feedback for Reins — file it upstream (say, an issue against `pegasi-ai/reins`), don't invent a workaround that assumes the integration exists.

## Rollout advice specific to Hermes

If you're the ops or security lead answering *"should we let the team use Hermes under our Reins security posture?"* here is the short, honest checklist:

1. **Say the coverage gap out loud.** In every rollout doc, in every all-hands, in every FAQ: *"Reins does not currently have a Hermes-specific integration. Coverage of Hermes-driven actions is limited to any MCP tool calls that route through a Reins-watched MCP server."* Do not soften this — a soft version will get misquoted.
2. **Confirm which Hermes.** As covered above. If the team can't tell you, treat it as unvalidated.
3. **Decide which workflows are Hermes-eligible.** Anything that would need a Reins BLOCK on a shell command or a file write to be safe should not run under Hermes today. Push those workflows to Claude Code or OpenClaw, where Reins has real coverage.
4. **Insist on MCP for auditable outbound tool calls.** That is the one hook Reins has, so use it. If a workflow can't be routed through MCP, that workflow doesn't have a Reins audit trail from Hermes.
5. **Watch Reins releases.** If a future `pegasi-ai/reins` release starts shipping a Hermes plugin, an `openclaw.plugin.json`-style manifest for Hermes, or a `reins init` step for Hermes, treat that as the moment to rewrite this whole document. Until then, the picture is what it is.

## When to say "you should not use Hermes for this yet"

Some workflows simply are not a good fit under today's Reins-plus-Hermes posture:

- Anything that touches production credentials for a system without an MCP layer between Hermes and that system.
- Anything under a compliance regime (SOC 2 in-scope, HIPAA, PCI) where a per-action deterministic audit trail is required — Hermes's own audit may or may not be enough; Reins won't fill the gap today.
- Anything where "the agent must not delete X" is a hard requirement and X is reachable from inside the Hermes runtime.

For those, either push the workflow to a runtime where Reins does have coverage (Claude Code, OpenClaw) or gate Hermes access to users and scopes that never touch those systems.

## What this sub-skill does not cover

- **How to configure Hermes itself.** This doc will not guess at Hermes's product surface. Confirm which Hermes is in scope with the Reins team, and then defer to that project's own docs for its controls.
- **How to run an MCP server.** That's an engineering task, not an ops one. The `@pegasi-ai/reins` engineers can help scope it.
- **OpenClaw or Replit Agent integration.** Those have their own sub-skills — `skills/openclaw/SKILL.md` and `skills/replit-agent/SKILL.md` — with their runtime-specific block, approval, and audit-log details.

## Grounding

Every claim in this doc about what Reins does (and does not) integrate with today comes from these files in `pegasi-ai/reins`:

- `README.md` — the "Works with Claude Code PreToolUse and PostToolUse hooks, OpenClaw, and any MCP-compatible agent" line. Hermes is not mentioned.
- `plugin/skills/reins/SKILL.md` — the enforcement surfaces (Shell, FileSystem, MCP rules), the block-message shape, and the audit-log location.
- `openclaw.plugin.json` — the plugin manifest shape (`hooks: ["before_tool_call"]`, `configSchema`) that a real runtime integration takes.
- `src/plugin/index.ts` — the hook registration (`before_tool_call`, `message_received`, `before_message_write`) and approval-command wiring (`!approve` / `!deny`) — the pattern a Hermes plugin would need to follow.
- `src/cli/init.ts` — the `reins init` wizard, which supports Claude Code and OpenClaw as install targets and has no branch for Hermes.

A repository-wide search of `pegasi-ai/reins` for `hermes` (case-insensitive) returns zero matches. If a future release adds Hermes anywhere — a plugin manifest, an `init` step, a skill install path — treat that release as the source of truth and rewrite this doc. Until then, the honest posture is the one above.
