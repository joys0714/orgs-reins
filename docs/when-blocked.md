# When Reins blocks something — a runbook

You were doing your work, the AI agent tried to take a step, and something
called **Reins** stopped it. This page explains what just happened, how to
tell whether the block is right, and what to do next.

It is written for people who don't run agents from a terminal. If a term is
unfamiliar, check the [glossary](./glossary.md).

---

## What just happened

Reins is a security layer that sits between the AI agent and your machine. It
looks at each action the agent tries to take (running a command, editing a
file, calling an outside service) and compares it against a list of rules
your org has agreed to.

- If the rule says **allow**, the action goes through.
- If the rule says **warn**, the action goes through but is flagged for review.
- If the rule says **block**, the action is stopped and the agent is told
  not to retry.

You are reading this page because a rule said **block**.

Reins was designed to fail on the side of caution — the block is a normal,
expected outcome, not a bug. See the upstream project for the underlying
guarantees ([pegasi-ai/reins README][reins-readme]).

[reins-readme]: https://github.com/pegasi-ai/reins/blob/main/README.md

---

## What the block message looks like

When the block fires, you (or the agent's log) will see something in roughly
this shape, printed by Reins itself:

```
🪢 Reins: action blocked
  Severity: CRITICAL
  Reason:   Critically destructive command
  Tool:     Bash
  Action:   rm -rf /
  Rule:     rm\s+-rf\s+[\/~]

This action was blocked by Reins. Do not retry it.
Run `reins audit -n 5` to view the logged decision.
```

Every field is worth reading once — together they tell you why:

| Field    | What it tells you                                                        |
|----------|--------------------------------------------------------------------------|
| Severity | How dangerous Reins thinks this action is. See severity table below.     |
| Reason   | A one-line human description of the rule that fired.                     |
| Tool     | Which capability the agent was using (a shell, a file editor, an MCP call). |
| Action   | The actual command, file path, or tool name the agent tried.             |
| Rule     | The exact rule (usually a pattern) that matched.                         |

The exact wording above is taken directly from Reins's PreToolUse hook — see
[`src/hooks/pre-tool-use.ts` in pegasi-ai/reins][pre-tool-hook] for the source.

[pre-tool-hook]: https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts

---

## Severity, in plain language

Reins tags every block with a severity. Severity does not affect **whether**
something was blocked — anything blocked is blocked — but it tells you how
likely the block is to be right and how hard it is to override.

| Severity  | What it means                                                       | Can it be overridden locally?          |
|-----------|---------------------------------------------------------------------|----------------------------------------|
| CRITICAL  | Almost certainly destructive. Built into Reins as a safety floor.   | No — even admins usually can't.        |
| HIGH      | Very likely destructive or non-recoverable in this context.         | Sometimes — depends on your org policy.|
| MEDIUM    | Suspicious enough to pause on.                                      | Usually yes, with review.              |

Two kinds of rules can produce a block:

1. **Built-in rules** shipped with Reins itself (things like `rm -rf /`).
   These match commands your org will basically never want to run.
2. **Org / team policies** pulled from Watchtower (Reins's central dashboard,
   `app.pegasi.ai`). These are set by whoever administers Reins at your
   company. Watchtower rules marked CRITICAL are immutable — you cannot turn
   them off from your machine, and neither can anyone except an org admin
   ([source][policy-merge]).

[policy-merge]: https://github.com/pegasi-ai/reins/blob/main/skill/SKILL.md#policy-merge-order-highest-to-lowest-priority

---

## The three most common blocks you will actually see

### 1. The agent tried to delete or reset something in bulk

You will see this if the agent tried to run something like `rm -rf`, `DROP
TABLE`, `TRUNCATE`, a delete-without-where SQL statement, or `git push
--force`. These are all built-in patterns and, per the [Reins skill file][skill-what-gets-enforced],
they are blocked out of the box.

[skill-what-gets-enforced]: https://github.com/pegasi-ai/reins/blob/main/skill/SKILL.md#what-gets-enforced

**What to do:**
- Almost every time, the block is right. Recovering deleted data is expensive
  and slow; a stopped agent is not.
- Ask the agent to describe what it was trying to accomplish and suggest a
  narrower, non-destructive path (deleting *specific* rows, not a whole
  table; deleting a *specific* directory, not `/` or `~`).
- Do **not** rephrase the same command to try to slip past the block. Reins
  will re-evaluate and you may end up in a slower review loop with your org.

### 2. The agent tried to touch a protected file

Reins blocks writes to a fixed list of sensitive paths by default:
`~/.ssh`, `~/.gnupg`, `~/.env`, Reins's own data directory, `/etc/passwd`,
and `/etc/shadow` ([source][protected-paths]). Your org may add more via
Watchtower.

[protected-paths]: https://github.com/pegasi-ai/reins/blob/main/src/hooks/pre-tool-use.ts

**What to do:**
- If the agent was trying to configure something that legitimately lives in
  one of those paths (say, adding an SSH key), a human should do that
  themselves, once, rather than automating it.
- If you think a path was added to the org list by mistake, that's a
  conversation with your Reins admin — see [Escalating](#escalating) below.

### 3. An MCP call was blocked

MCP (Model Context Protocol) is how the agent talks to outside services —
your Notion, your Gmail, a database. Reins can block specific MCP tool calls
by name pattern. Common examples in the shipped defaults include Notion
page deletes, sending Gmail to unapproved domains, and database
DROP / TRUNCATE ([source][skill-mcp]).

[skill-mcp]: https://github.com/pegasi-ai/reins/blob/main/skill/SKILL.md#what-gets-enforced

**What to do:**
- Check whether the destination of the action was expected. Sending mail to a
  personal address, or deleting a page in a shared workspace, are the two
  cases most likely to be a real save.
- If the call is genuinely part of your job (say, you *do* need to email
  someone at a domain that isn't on the approved list), that's a Watchtower
  policy conversation with your admin — don't try to work around it
  locally.

---

## How to see exactly what fired

Two commands cover almost every question:

```bash
reins audit -n 5
```

Shows the last five decisions Reins made — what the action was, what rule
matched, and whether it was allowed, warned, or blocked. If the block just
happened, it will be at the top.

```bash
reins policy
```

Opens an interactive view of the rules currently in force on your machine,
including which came from your org (Watchtower) and which are local.

If the command isn't found, Reins isn't installed on this machine — see the
[onboarding doc](./onboarding.md).

Both of these commands come straight from Reins's CLI ([reference][cli-ref]).
The audit log itself is a plain append-only file at
`~/.openclaw/reins/decisions.jsonl` if you'd rather read it directly.

[cli-ref]: https://github.com/pegasi-ai/reins/blob/main/skill/SKILL.md#cli-reference

---

## "I think the block is wrong"

This does happen — a rule can be too broad, or your legitimate work can look
like something risky in a way the rule can't tell apart. Here's the ladder:

1. **Read the block once more.** Nine times out of ten, on a second read, you
   agree with the block. That's fine — walk the agent through a narrower
   action.
2. **Check `reins audit -n 5`** to see whether the same rule has been firing
   on other, clearly-legitimate work. If it has, that's a good signal the
   rule needs adjusting.
3. **If the rule is a local one**, `reins policy` will let you edit it. Only
   do this if you understand what you're loosening — narrow the pattern, don't
   remove the rule.
4. **If the rule came from Watchtower** (your org), you cannot edit it from
   your machine. Escalate.
5. **If the rule is CRITICAL**, it cannot be edited from your machine at all
   ([source][policy-merge]). Escalate. Do not attempt to disable Reins to get
   around it — see below.

---

## What NOT to do

- **Don't retry the same action.** Reins deliberately fails closed. Retrying
  doesn't get you around it; it just fills your audit log with the same block.
- **Don't rephrase the action to try to slip past the pattern.** The rule
  usually exists for a reason, and org policy commonly forbids this too.
- **Don't run `reins disable` unless your admin has explicitly asked you to
  for a specific troubleshooting session.** `reins disable` suspends *all*
  enforcement, which is almost never what you want, and every disable is
  logged. If you're on Watchtower, your admin will see it.
- **Don't uninstall Reins to keep working.** If a rule is genuinely wrong,
  the fix is a policy change, not stripping the guardrail. Uninstalling is
  usually flagged in the same audit trail.

---

## Escalating

If you've decided the block needs human review, contact the person listed as
your Reins admin. In most orgs that's whoever set Reins up on your machine
in the first place — often someone on the IT, security, or platform team.

When you reach out, include:

- The **Rule** line from the block message (the pattern that fired).
- The **Action** line (what the agent tried to do).
- One sentence on what you were actually trying to accomplish.
- The output of `reins audit -n 5`, if you can get it.

That's enough for your admin to decide whether to adjust the org policy in
Watchtower, tell you a safer way to do the same thing, or confirm the block
was correct.

---

## Related docs

- [onboarding.md](./onboarding.md) — first-time install and setup.
- [glossary.md](./glossary.md) — plain-language definitions of the terms
  used above (Watchtower, MCP, PreToolUse, audit log, etc.).
- [admin-rollout.md](./admin-rollout.md) — for the person who deploys Reins
  to a team, including how to set and change org policies.

---

## Where the specifics on this page come from

Every concrete rule, severity, path, and CLI command on this page is grounded
in the current Reins codebase. If you want to double-check any of it, the
authoritative sources are:

- Overall behavior and CLI: [`skill/SKILL.md`][skill-md]
- The pattern list that produced your block: [`src/hooks/pre-tool-use.ts`][pre-tool-hook]
- Policy layering and Watchtower merge order: [same skill file, "Policy merge order"][policy-merge]

If a Reins rule changes upstream and this page falls behind, please open an
issue on this repo so we can update it.

[skill-md]: https://github.com/pegasi-ai/reins/blob/main/skill/SKILL.md
