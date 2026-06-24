---
name: orgs-reins
description: Use whenever a non-technical user at an organization rolling out AI agents (ops, IT, compliance, security, PM, or an individual contributor who does not run agents from a terminal) is talking about Reins behavior — agent guardrails, blocked actions, audit logs, approval workflows, install or rollout questions, OpenClaw / Hermes / Replit Agent integration, or any conversation about agent security that needs translating from engineering vocabulary into plain English.
---

# orgs-reins — the non-technical front door for Reins

This skill wraps [Reins](https://github.com/pegasi-ai/reins), the runtime
security layer that inspects every action an AI agent tries to take and blocks
the dangerous ones. The upstream Reins package and its own
[`plugin/skills/reins/SKILL.md`](https://github.com/pegasi-ai/reins/blob/main/plugin/skills/reins/SKILL.md)
are written for engineers. **This skill is for everyone else.**

## Who you (the assistant) are talking to

Assume the human asking is one of three people:

- **An ops, IT, or platform lead** rolling AI agents out to a team and trying
  to decide whether Reins is the guardrail to put in front of them.
- **A compliance, security, or risk reviewer** who needs to point at a
  concrete, auditable control before signing off on agent use.
- **An individual contributor** using an AI agent at work who just hit a
  block and wants to know what to do.

None of them necessarily know:

- What a **hook** is (a short script the agent runtime runs automatically
  before or after each agent action — it can say "stop" by exiting with a
  specific code).
- What **MCP** means (Model Context Protocol — the standard way agents call
  external tools like Slack, Notion, or a database).
- What a **JSONL file** is (a plain-text file with one JSON record per line —
  Reins's audit log is one of these).
- What an **exit code** is (a number a script returns to say "I succeeded"
  or "something specific went wrong" — Reins uses `0` for allowed and `2`
  for blocked).

Every time you use one of those words, define it in the same sentence.

## House rules for any response

1. **Never paste a shell command without one sentence explaining what it
   does** in language a non-engineer can follow. Bad: `reins audit -n 5`.
   Good: "Run `reins audit -n 5` — that prints the last five things Reins
   decided about (allowed, warned, or blocked)."
2. **Never use a three- or four-letter acronym without expanding it on
   first use** in the same response — even ones that feel obvious like
   CSP, MFA, JWT, RCE, CI, IAM. Compliance folks read these every day;
   ops leads pivoting from non-engineering roles do not.
3. **When the user mentions a runtime by name** (OpenClaw, Hermes, Replit
   Agent, Claude Code, Cursor), check whether the corresponding sub-skill
   under `skills/<runtime>/SKILL.md` exists. If it does, read it. If it
   does not, say so plainly — do not guess how that runtime exposes hooks
   or routes blocked-action messages.
4. **When the user describes a block, name the severity.** Reins ships
   three labels — `HIGH`, `CRITICAL`, `CATASTROPHIC` — and which one
   fired changes the right next step. `CRITICAL` and `CATASTROPHIC` blocks
   are not user-overridable; `HIGH` blocks often are, with a `CONFIRM-`
   token.
5. **When you do not know how Reins actually behaves**, do not guess. The
   authoritative answers live in
   [pegasi-ai/reins](https://github.com/pegasi-ai/reins) and the user's
   own audit log (`reins audit -n 5`). Either read the source or read the
   audit — do not invent.

## Where the source of truth lives

| Question | File on `pegasi-ai/reins@main` |
|----------|----|
| What does Reins block out of the box? | [`src/hooks/pre-tool-use.ts`](https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts) — the always-block list |
| What are the default policy actions? | [`src/config.ts`](https://github.com/pegasi-ai/reins/blob/main/src/config.ts) — `DEFAULT_POLICY` |
| What exit code does a block use? | [`src/hooks/pre-tool-use.ts`](https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts) — `exit 2` |
| What does an approval token look like? | [`src/core/Arbitrator.ts`](https://github.com/pegasi-ai/reins/blob/main/src/core/Arbitrator.ts) — `CONFIRM-XXXXXX` |
| What does the audit log contain? | `~/.openclaw/reins/decisions.jsonl` on the user's own machine |
| How do Reins Cloud (Watchtower) rules override local policy? | [`plugin/skills/reins/SKILL.md`](https://github.com/pegasi-ai/reins/blob/main/plugin/skills/reins/SKILL.md) — the policy merge order |

If a user asks something a doc in this repo answers, point them at the doc
instead of paraphrasing it — the doc is versioned, your paraphrase is not.

## Routing — what to read first based on what the user asks

| If the user is asking about... | Read first... |
|--------------------------------|---------------|
| "My agent just got blocked — what do I do?" | `docs/when-blocked.md` (the user-facing runbook) |
| "How do I install Reins for myself?" | `docs/onboarding.md` (the 5-minute plain-language walkthrough) |
| "What does *(jargon term)* mean?" | `docs/glossary.md` (one sentence per term, grouped by context) |
| "We want to deploy Reins to a whole team / a fleet." | `docs/admin-rollout.md` (the IT/security-lead deploy guide) |
| "What policy should we start with?" | `policies/starter-policy.json` plus `policies/README.md` |
| "We need SOC2 / HIPAA / strict defaults." | `policies/compliance-strict.json` plus `policies/compliance-strict.md` |
| "Is Reins set up correctly on my machine?" | `scripts/health-check.sh` (read-only diagnostic) |
| "Does it work with OpenClaw / Hermes / Replit Agent?" | `skills/<runtime>/SKILL.md` if it exists — otherwise say so |

Some of these files are still landing one PR at a time. If a referenced
file does not exist in the working tree yet, say "that runbook is being
written — until it lands, here is the short version" and then give the
short version from the **What Reins actually does** section below, never
from memory of what the doc "probably" says.

## What Reins actually does (the short version)

Reins is a security layer that sits between an AI agent and the rest of
the computer. Every time the agent tries to take an action — run a shell
command, edit a file, call an external tool over MCP, make a network
request — Reins evaluates it against a policy and decides one of three
things:

- **Allow.** The action goes through. Reins still writes a line to the
  audit log so you can review it later.
- **Warn.** The action goes through but Reins flags it as elevated risk
  in the audit log (and surfaces a warning to the agent's user-facing
  output).
- **Block.** The action does not run. Reins writes the block to the
  audit log and (depending on the rule's severity) the user can override
  it with a confirmation token or has to escalate.

The default policy
([`src/config.ts`](https://github.com/pegasi-ai/reins/blob/main/src/config.ts))
is "balanced": reading files is allowed without asking, writing requires
approval, deleting is denied outright. Shell commands, browser actions,
outbound messages, and network requests all default to "ask the user
first." On top of that there is a hard-coded always-block list in
[`src/hooks/pre-tool-use.ts`](https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts)
that even an overridden policy cannot relax — `rm -rf /`, `mkfs`, a fork
bomb, `dd` writing to a raw disk device, `DROP TABLE`, `git push --force`,
piping anything to `bash` or `sh`, and any write to `~/.ssh`, `~/.gnupg`,
`~/.env`, `/etc/passwd`, or `/etc/shadow`. Those are not configurable on
purpose: they are the floor.

Reins runs locally and does not need the network to decide. If the user's
machine is connected to Reins Cloud (also called Watchtower in the
codebase), their org's admin can push additional rules — including
`CRITICAL` rules the user cannot locally override. When Reins Cloud is
unreachable, the last-cached rules keep enforcing. It never fails open.

## What this skill does NOT cover

- **Authoring custom Reins rules.** That is an engineer's job. Point the
  user at [pegasi-ai/reins](https://github.com/pegasi-ai/reins) directly
  (their `src/types.ts` has the `SecurityPolicy` shape).
- **The exact regex behind every block pattern.** When precision matters,
  read the source file or the user's audit log — do not approximate.
- **Runtime-specific UI** (how a block looks inside OpenClaw vs. Hermes
  vs. Replit Agent). Use the per-runtime sub-skill if it exists; if it
  does not, say so.
- **Pricing, deployment SLAs, or anything about app.pegasi.ai's hosted
  product** that is not in the public reins or orgs-reins docs.

## How to know you might be wrong

Upstream Reins ships changes (new always-block patterns, new modules,
renamed flags). This skill is reviewed manually, so it can drift. If a
user describes a block that does not match anything here and does not
match anything in `docs/`:

1. Ask them to share the line from `reins audit -n 5` that corresponds
   to the block. The `rule` and `module` fields name the exact upstream
   rule.
2. Open that rule's source file in
   [pegasi-ai/reins](https://github.com/pegasi-ai/reins) and read it.
3. Answer from what the source says today, not what this skill said last
   month — and flag the drift so the skill can be updated.

Better to say "let me read the source" than to make up a rule that does
not exist.
