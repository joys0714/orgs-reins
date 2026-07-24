---
description: Use when a teammate is running Reins with the OpenClaw agent runtime and needs to understand how Reins is installed into OpenClaw, how blocks show up in an OpenClaw conversation, where the approval prompt actually lands (WhatsApp / Telegram), and where to look when something feels wrong. Load whenever OpenClaw is mentioned alongside Reins, block messages, approvals, `!approve` / `!deny`, `openclaw.json`, `~/.openclaw/`, or "the agent got stuck waiting for approval."
---

# Reins on OpenClaw

OpenClaw is a runtime that hosts a Claude-powered agent and talks to the user over WhatsApp, Telegram, and other chat channels. Reins is the security layer that sits **inside** OpenClaw as a plugin — every tool call the agent tries to make goes through Reins first, and Reins either lets it through, warns, or holds it for approval.

This sub-skill is for the non-technical operator: what to click when someone at your org says "the OpenClaw agent won't do the thing," or "I got a weird message from the agent asking me to approve something."

If you're new to Reins itself (what it does, what a block message looks like in general), read the top-level `SKILL.md` first — this doc assumes you already know the basics and only covers the OpenClaw-specific pieces.

## The 30-second picture

1. Your OpenClaw agent tries to do something — send a message, delete a file, run a shell command.
2. Before OpenClaw actually runs it, Reins is called (via a hook called `before_tool_call`).
3. Reins checks the action against your policy:
   - **Allow** → the action runs, you never see anything.
   - **Warn** → the action runs, but a note is written to the audit log.
   - **Ask** → the action pauses. Reins pings a designated human on WhatsApp or Telegram. Nothing happens until the human replies `!approve` or `!deny`.
   - **Block** → the action is refused. The agent tells the user (in whatever channel the conversation is happening on) that Reins stopped it, and why.

All of this happens without a network round trip to the cloud in the hot path — the policy is cached locally. If the cloud is unreachable, the last-cached policy still enforces. Reins never fails open.

## How Reins gets into OpenClaw (the install picture)

You don't have to run these commands — this is here so you can answer "how did this get here?" if someone asks.

Reins is published as an npm package called `@pegasi-ai/reins`. When someone runs:

```
npm install -g @pegasi-ai/reins
reins init
```

…the `reins init` wizard does five things that touch OpenClaw:

1. **Chooses a security level** — permissive, balanced (the default), or strict. This just picks the starting policy; it can be edited later with `reins policy`.
2. **Picks which tool modules to protect** — Shell, FileSystem, Browser, Network. Everyone should keep all of them on unless there's a specific reason not to.
3. **Registers the Reins plugin with OpenClaw** — this writes an entry into OpenClaw's config file at `~/.openclaw/openclaw.json` under `plugins.entries.reins`. That's the switch that tells OpenClaw "load Reins on next start."
4. **Prompts for a fallback approval channel** — the WhatsApp number or Telegram chat ID that Reins will DM when it needs a human to approve something. (See "Where approvals actually show up" below.)
5. **Suggests restarting the OpenClaw gateway** — with `openclaw gateway restart`. Reins doesn't turn on until the gateway is restarted, because OpenClaw only reads its plugin config at startup.

There's also a step you may see in the install log:

> Install with: `openclaw plugins install --link <path>`

That step is only needed if Reins was installed in a mode where OpenClaw can't discover the plugin on its own (usually only during development). For a normal `npm i -g @pegasi-ai/reins` install, `reins init` handles it for you.

## What Reins actually hooks into

Under the hood, Reins asks OpenClaw for three hook points. You don't need to know them to use Reins, but they show up in the audit log and support conversations:

| Hook | When it fires | What Reins does with it |
|---|---|---|
| `before_tool_call` | Every time the agent tries to use a tool (bash, file write, MCP call, browser action). | Runs the policy. This is the one that can block or hold for approval. |
| `message_received` | Every inbound chat message from the user. | Remembers which chat / phone number this conversation belongs to, so approval DMs can be routed back correctly. |
| `before_message_write` | Just before the agent's message is written to the transcript. | Connects the current session to a chat channel, so `!approve` replies get matched to the right pending action. |

If you see errors that mention any of these hooks — `before_tool_call` refused to register, `message_received: missing fields` — the fix is almost always "restart the OpenClaw gateway" and then check `reins status`.

## Where approvals actually show up

This is the piece most non-technical operators find surprising the first time.

When Reins holds an action for approval, the approval prompt does **not** appear in the OpenClaw web UI or in the agent's chat with the user. It gets sent as a direct message to the human you configured as the fallback approver — over WhatsApp or Telegram, whichever `fallbackChannel` you picked during `reins init`.

The message looks roughly like:

> Reins is holding an action. Reply `!approve <TOKEN>` to allow it or `!deny <TOKEN>` to refuse.
> Module: `Shell` · Method: `bash` · Session: `<session key>`

The token is generated per pending action. You approve or deny by replying to the DM with `!approve <TOKEN>` or `!deny <TOKEN>`. Reins catches the reply **before the agent sees it** — the agent's LLM never gets a chance to read `!approve` as an instruction from you.

Once you reply:

- **`!approve <TOKEN>`** — the pending action runs. Reins logs the approval to the audit trail.
- **`!deny <TOKEN>`** — the pending action is refused. The agent gets the same block message it would have gotten if the rule were `DENY` outright.

If you never reply, the action stays pending until the session ends. The agent will surface a message to the user (in the original conversation) saying it's waiting on approval.

### "Why didn't I get a WhatsApp / Telegram message?"

Most common causes, in order:

1. **`fallbackChannel` isn't configured.** Check `~/.openclaw/openclaw.json` — under `plugins.entries.reins.config`, there should be a `fallbackChannel` object with `channelId` (`"whatsapp"` or `"telegram"`) and `to` (the phone number or chat ID). If it's missing, re-run `reins init` and answer the fallback-channel prompt this time.
2. **OpenClaw's WhatsApp / Telegram connector isn't set up.** Reins uses OpenClaw's own send functions — it can't message anyone that OpenClaw itself can't reach. If OpenClaw has never been able to send you a message on that channel, Reins won't either. Fix the OpenClaw side first.
3. **The gateway hasn't been restarted since install.** `openclaw gateway restart`, then try again.
4. **The action was allowed outright, not held.** Check `reins audit -n 20` — if the decision was `ALLOWED`, no approval prompt would have been sent.

## What a block looks like inside the OpenClaw chat

When Reins blocks an action outright (as opposed to holding it for approval), the agent will surface a message in whatever chat channel the user is in — the same WhatsApp thread, Telegram chat, or web UI they were already talking to the agent on.

The message follows a fixed shape:

> Reins blocked this action [`SEVERITY`]: `<description>`
> Rule: `<the rule that fired>`
>
> `<one sentence explaining what the rule protects against>`
>
> Alternatives: `<a safer way to do the thing>`

Example, from a user who asked their OpenClaw agent to clean up their downloads folder:

> Reins blocked this action [CRITICAL]: Critically destructive command
> Rule: `rm -rf /` matches recursive root deletion pattern
>
> This would delete every file on the system. To remove a specific directory safely,
> use an explicit path: `rm -rf /path/to/specific/dir`.
> Run `reins audit -n 5` to see the logged decision.

The important thing for non-technical operators: this message is not the agent freelancing. It's Reins. If a user shows you a message that starts with "Reins blocked this action" — you can trust that Reins actually blocked something, and the audit log will have the exact rule that fired.

## Where to look when something feels wrong

Everything Reins does on an OpenClaw machine lives under `~/.openclaw/` — the OpenClaw home directory. You almost never need to open these files directly, but the paths help support engineers help you faster:

| File / directory | What's in it |
|---|---|
| `~/.openclaw/openclaw.json` | OpenClaw's main config, including `plugins.entries.reins.config` (whether Reins is enabled, `defaultAction`, `fallbackChannel`). |
| `~/.openclaw/reins/policy.json` | The active security policy — what's blocked, what's warned, what's asked. Editable via `reins policy`. |
| `~/.openclaw/reins/decisions.jsonl` | Append-only audit log. Every decision Reins made — allowed, warned, blocked, approved, denied. One JSON object per line. |
| `~/.openclaw/reins/config.json` | Reins-specific settings (Reins Cloud connection info, API key). |

Useful commands, in order of "how often you'll want them":

- `reins status` — is the plugin loaded? Is the fallback channel configured? Is Reins Cloud connected?
- `reins audit -n 20` — the last 20 decisions with reasons. Best first stop when someone says "the agent got blocked and I don't know why."
- `reins policy` — opens an editor to inspect and change what's allowed / asked / blocked. Any CRITICAL rules pushed down from Reins Cloud org policy are marked read-only.
- `reins stats` — running counts of allowed / warned / blocked / approved. Good for weekly reviews.
- `reins disable` / `reins enable` — the emergency off / back-on switch. `disable` requires confirmation and is logged. Use sparingly.

## OpenClaw-specific rollout advice

If you're rolling Reins out to a team of OpenClaw users at your org, three things trip people up:

1. **Set up the fallback channel before you tell users to install.** If you skip this, the first `ASK` action they hit will hang forever with no visible reason. Pick a WhatsApp number or Telegram chat that's monitored during working hours — ideally a small on-call rotation, not one person's personal number.
2. **Restart the gateway.** Users will run `reins init`, see "Reins registered in OpenClaw config," and assume it's live. It isn't, until `openclaw gateway restart`. Put this in your rollout checklist as its own step.
3. **Practice a block in a safe way.** Have the agent try to run `rm -rf /` in a test conversation. It should be blocked immediately with the message shape shown above. If it isn't, Reins is registered but not enforcing — usually a "didn't restart the gateway" issue, sometimes a policy override that made `rm -rf /` an ASK instead of a BLOCK.

## What this sub-skill does not cover

- **The Reins policy language itself.** Rule structure lives in `~/.openclaw/reins/policy.json` and is edited via `reins policy`. See the top-level `SKILL.md` for the merge order (org → team → local → defaults).
- **Reins Cloud (`app.pegasi.ai`) setup.** Covered in the top-level onboarding.
- **Other runtimes.** Hermes and Replit Agent get their own sub-skills; how the plugin loads and where the approval DM lands is different for each.

## Grounding

Every claim about OpenClaw integration in this doc comes from these files in `pegasi-ai/reins`:

- `openclaw.plugin.json` — plugin manifest, `configSchema` for `defaultAction` and `fallbackChannel`.
- `src/plugin/index.ts` — hook registration (`before_tool_call`, `message_received`, `before_message_write`), approval command wiring (`!approve` / `!deny`), OpenClaw plugin API surface.
- `src/plugin/config-manager.ts` — where the plugin config is written in `openclaw.json` (`plugins.entries.<pluginId>`).
- `src/cli/init.ts` — the `reins init` wizard steps referenced in "How Reins gets into OpenClaw."
- `plugin/skills/reins/SKILL.md` — the block message shape, audit log location, CLI reference.

If Reins changes any of the above upstream and this doc doesn't get updated, treat the upstream file as the source of truth and open an issue against `joys0714/orgs-reins`.
