---
description: OpenClaw-specific guidance for non-technical users protected by Reins — explains how OpenClaw agent blocks look, how out-of-band approvals over WhatsApp or Telegram work, and how to unstick a stuck approval. Use whenever the user is running an agent through OpenClaw (the Pegasi agent gateway) and Reins interrupts, blocks, or asks for a confirmation token.
---

# Reins on OpenClaw

This sub-skill customizes Reins guidance for people whose AI agent runs on **OpenClaw** — Pegasi's agent gateway. If your teammate is running the same agent through Claude Code or Replit Agent instead, load the sibling skill for that runtime; the block *reasons* are the same, but *where the approval lands* and *how you respond* differ.

Load this skill any time the user mentions OpenClaw, the `openclaw` CLI, "the gateway", a WhatsApp/Telegram approval message, or a `/approve CONFIRM-*` command.

## Where OpenClaw fits

OpenClaw runs your agent as a long-lived service (a "gateway") that talks to channels like WhatsApp, Telegram, and TUI. Reins installs as an **OpenClaw plugin** (a small piece of code the gateway loads on startup) and inspects every tool call the agent tries to make.

- OpenClaw home lives at `~/.openclaw/` (override with `OPENCLAW_HOME`).
- The gateway config is `~/.openclaw/openclaw.json`.
- Reins registers itself into `openclaw.json` under `plugins.entries.reins` when you run `reins init` — the entry has `{ enabled: true, config: { defaultAction } }`.
- The plugin is installed with `openclaw plugins install --link <path>` (a symlink install so upgrades flow through `npm`).

*(Sources: `src/plugin/config-manager.ts` for paths and registration shape; `src/cli/init.ts` for the setup wizard; `openclaw.plugin.json` for the plugin manifest.)*

## The one thing that's different on OpenClaw

Most agent runtimes only have one place to talk to you — the terminal window. OpenClaw is different: it can send approval prompts **out of band** to WhatsApp or Telegram, so a block that happens in the middle of the night on a server can still reach a human's phone.

That's why an OpenClaw block often ends up feeling like this:

1. The agent tries to do something destructive (say, delete 4,382 emails).
2. Reins sees it, marks it CATASTROPHIC, and blocks it *before* the tool runs.
3. You (the human) get a message on WhatsApp or Telegram:
   > 🛡️ Reins: approval needed
   > Action: Gmail.deleteMessages (target: 4382 items)
   > `/approve CONFIRM-AB12CD` to allow
   > `/deny CONFIRM-AB12CD` to block
4. You reply with `/approve CONFIRM-AB12CD` (allow it) or `/deny CONFIRM-AB12CD` (kill it).
5. The gateway processes your reply *before the LLM sees anything*, so the agent can never fake its own approval.

The token — the `CONFIRM-AB12CD` part — is a one-time code. It expires after **2 minutes**. If it expires, the agent has to try the action again to get a fresh token.

*(Sources: `src/plugin/oob-notifier.ts` builds the approval message; `src/plugin/approval-commands.ts` handles `/approve` and `/deny`; the 2-minute TTL is documented in that file's user-facing error message.)*

## Setup, in plain language

To get Reins running on OpenClaw for the first time:

1. **Install Reins.** From a terminal: `npm install -g @pegasi-ai/reins`. This puts a small program called `reins` on your machine.
2. **Run the setup wizard.** `reins init`. It will:
   - Look for OpenClaw at `~/.openclaw/` and stop with a clear error if it isn't there.
   - Ask which tool categories to protect (FileSystem, Shell, Browser, Network, Gateway). The defaults are safe — press Enter to accept.
   - Save a policy file at `~/.openclaw/reins/policy.json`.
   - Add Reins to `~/.openclaw/openclaw.json` under `plugins.entries.reins`.
   - Optionally connect to **Reins Cloud** (`app.pegasi.ai`) so your admin can push org-wide rules that override local ones.
3. **Restart the gateway.** OpenClaw only loads plugins at boot. Run `openclaw gateway restart` (the exact command the wizard prints) — otherwise Reins won't actually be intercepting anything yet.
4. **Sanity-check.** `reins status` prints whether the plugin is registered and whether Reins Cloud is connected. See also `scripts/health-check.sh` in this repo for a full diagnostic.

If you want approvals delivered to a phone even when the block happens on a machine no human is watching, configure a **fallback channel** in your OpenClaw config under `plugins.entries.reins.config.fallbackChannel` — for example:

```json
{
  "channelId": "whatsapp",
  "to": "+15551234567"
}
```

Without a fallback, blocks that happen in a session with no channel context (like a headless TUI job) will still be *blocked* — the audit log records everything — but no one will get a phone notification about it. *(Source: `src/plugin/oob-notifier.ts` — no-fallback path logs a warning and returns.)*

## What OpenClaw blocks feel like — three flavors

### 1. Silent block, no approval needed

Some actions are **DENY, no override** — for example, `rm -rf /` or writes into `~/.ssh`. The gateway shows the agent the block message; you don't get a WhatsApp ping because there's nothing to approve. The agent should stop, tell you what was blocked, and suggest a safer path.

Your job as a human: nothing, unless the agent is *supposed* to be doing something like this (very rare). If it is, an admin needs to loosen the policy — see the runbook `docs/when-blocked.md`.

### 2. ASK — approval needed, delivered to your channel

The common case. Reins sees a high-impact action, marks it `HIGH`, and blocks the tool while sending you the "approval needed" message shown above. You have **2 minutes** to reply.

Reply on the same channel with `/approve <TOKEN>` or `/deny <TOKEN>` — copy the token exactly from the message. Case doesn't matter (the command handler upper-cases it), but the dash and prefix do.

If nothing happens after you reply, see the "Approval didn't go through" section below.

### 3. CATASTROPHIC — explicit token required, no YES/NO shortcut

Reserved for things like bulk deletes over ~50 items or actions the irreversibility scorer rates ≥80/100. You *must* type the full `/approve CONFIRM-XXXXXX` — a plain "yes" won't work, on purpose. If the token has already expired, the agent has to try again to mint a new one; you can't back-fill an old approval.

*(Sources: severity buckets and thresholds live in `src/plugin/tool-interceptor.ts` — see `FORCE_ASK_IRREVERSIBILITY_THRESHOLD = 55` and `EXPLICIT_CONFIRM_IRREVERSIBILITY_THRESHOLD = 80`.)*

## When things go sideways

### "I got the WhatsApp message but `/approve` didn't work"

Most common causes:

- **Token expired.** The 2-minute TTL is short on purpose. Ask the agent to retry.
- **You aren't an authorized sender.** OpenClaw checks `isAuthorizedSender` on the command. If you're messaging from a phone number OpenClaw doesn't recognize as the operator, it will reply "Not authorized." Fix: add your number to the gateway's authorized senders (this is an OpenClaw config, not a Reins config — see OpenClaw's docs).
- **Typo in the token.** The reply parser is case-insensitive but whitespace-strict on the dash and prefix. `CONFIRM-AB12CD` works; `CONFIRM AB12CD` does not.

### "The agent got blocked and now it's stuck"

Reins never fails open, so a hook error blocks the action. Look at the audit log:

```bash
reins audit -n 10
```

The log lives at `~/.openclaw/reins/decisions.jsonl` — one JSON line per decision. If you see repeated `BLOCKED` entries with the same tool and target, the agent is retrying an action a policy won't allow. That's working as intended: tell the agent to try a different approach, or if the block is genuinely wrong, follow `docs/when-blocked.md` to escalate.

### "I approved but it seems to be happening again for every step"

Reins ASKs *per action*, not *per session*. If the agent is bulk-writing 40 files and each triggers ASK, you'll get 40 prompts. This is deliberate — one blanket approval would defeat the point — but if the volume is unreasonable, the underlying action probably needs a different tool, or the policy needs to move that specific pattern from ASK to ALLOW. Bring it to your admin.

### "Cooldown escalation" — Reins is being extra strict

If a session racks up multiple denials in a short window, Reins tightens up: it will `forceAsk` on more actions and demand explicit token confirmation earlier. This is the trust rate limiter kicking in. It resets after the cooldown window elapses; there's no manual reset command.

*(Source: `src/plugin/tool-interceptor.ts` — the `escalationState.level >= 1` and `>= 2` branches.)*

## Where to look, in one table

| Question | Look here |
|---|---|
| Was the plugin registered? | `~/.openclaw/openclaw.json` → `plugins.entries.reins` |
| What policy is enforced right now? | `reins policy` (interactive) or `~/.openclaw/reins/policy.json` |
| What did Reins actually block? | `reins audit -n 20` or `~/.openclaw/reins/decisions.jsonl` |
| Is the gateway seeing hooks fire? | Restart the gateway, then `reins status` |
| Is Reins Cloud connected? | `reins status` — look for the Cloud line |
| Where do approval messages go? | `plugins.entries.reins.config.fallbackChannel` in `openclaw.json`, unless the current session already has a channel context |

## What this skill will *not* do

- **Guess at OpenClaw commands not documented in Reins itself.** The wizard prints `openclaw gateway restart` and `openclaw plugins install --link <path>` because those are the two OpenClaw commands Reins depends on. For anything else about the gateway (channel setup, authorized-sender lists, TUI configuration), point the user at OpenClaw's own docs — don't invent a flag.
- **Approve on the user's behalf.** Ever. The whole point of out-of-band approval is that the human, not the agent, holds the token.
- **Change policy without an admin.** If a block is wrong, the fix is a policy edit in `~/.openclaw/reins/policy.json` or an org-level rule in Reins Cloud. This skill will help you gather the audit-log evidence for that conversation; it won't edit the policy for you.

## Related material

- Top-level entry: `SKILL.md` in this repo — jargon glossary, house rules.
- First-run walkthrough: `skills/reins-onboarding/SKILL.md`.
- When a block happens and you don't know what to do: `docs/when-blocked.md`.
- Sibling runtime skills (same block reasons, different landing pad): `skills/hermes/SKILL.md`, `skills/replit-agent/SKILL.md`.
