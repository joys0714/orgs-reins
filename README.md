# orgs-reins

An organization integration skill that wraps [Reins](https://github.com/pegasi-ai/reins) for non-technical users at orgs running AI agents through OpenClaw, Hermes, Replit Agent, and similar runtimes.

## What this is

Reins is a security control layer for AI agents — it inspects every action an agent tries to take and blocks the dangerous ones (think: deleting files, exfiltrating secrets, running unreviewed shell commands). See [pegasi-ai/reins](https://github.com/pegasi-ai/reins) for the underlying engine.

**orgs-reins** is the on-ramp for the people who *don't* run agents from a terminal: ops leads, compliance reviewers, PMs rolling agents out to a team. It packages Reins with:

- A guided onboarding skill so a first-time user can get protected in five minutes.
- Per-runtime sub-skills (OpenClaw, Hermes, Replit Agent) that explain how blocks show up in *that* product and what to do when one happens.
- Starter policies — sane defaults plus a stricter compliance preset.
- Plain-language docs: a "got blocked, now what?" runbook, a glossary, and an admin rollout guide.

## Who it's for

- **Ops / IT leads** rolling AI agents out to a team and needing guardrails before that rollout.
- **Compliance and security reviewers** who need to point at a concrete, auditable control before signing off.
- **Individual contributors** using an AI agent at work who want to know what's protected and what to do when something gets blocked.

If you're an engineer who wants to write your own policies, you probably want [pegasi-ai/reins](https://github.com/pegasi-ai/reins) directly.

## Status

Early-stage scaffold. The full structure (skills, policies, docs, install scripts) is being built out one focused PR at a time. Check the PR list to see what's in flight.

### What's here today

- [`policies/starter-policy.json`](./policies/starter-policy.json) — sane org defaults (ASK on writes, DENY on deletes, secrets paths off-limits). See [`policies/README.md`](./policies/README.md) for what it does and how to install it.

## License

Apache 2.0 — see [LICENSE](./LICENSE). Matches the upstream license on Reins.
