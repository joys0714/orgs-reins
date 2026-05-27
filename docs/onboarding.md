# Getting Started with Reins

A step-by-step guide to setting up Reins — the security layer that reviews every action your AI agent takes before it happens. By the end of this walkthrough (about five minutes), your agent will be running with guardrails in place.

**Who this is for:** Anyone rolling out AI agents at their organization — ops leads, PMs, compliance reviewers, or individual contributors using an AI agent at work. You don't need to be a developer.

---

## Before you begin

You need two things installed on the machine where your AI agent runs:

| Prerequisite | Why | How to check |
|---|---|---|
| **Node.js 18 or newer** | Reins is a Node.js package. Node.js is the runtime (the engine) that lets it run on your machine. | Open a terminal and type `node --version`. You should see `v18.x.x` or higher. |
| **npm** (comes with Node.js) | npm is the package manager that installs Reins. Think of it like an app store for command-line tools. | Type `npm --version`. Any version that ships with Node 18+ works. |

If you don't have Node.js, download it from [nodejs.org](https://nodejs.org). Choose the **LTS** (Long Term Support) version — that's the stable one recommended for most users.

> **Using Claude Code, OpenClaw, Hermes, or Replit Agent?** You likely already have Node.js installed — these runtimes require it. Run the checks above to confirm.

---

## Step 1: Install Reins

Open a terminal (on macOS: Terminal app; on Windows: PowerShell; on Linux: any terminal emulator) and run:

```bash
npm install -g @pegasi-ai/reins
```

**What this does:** Downloads and installs Reins globally (the `-g` flag) so it's available as a command anywhere on your machine, not just in one project folder.

**Verify it worked:**

```bash
reins --version
```

You should see a version number like `0.0.14`. If you get "command not found," see [Troubleshooting](#troubleshooting) at the bottom of this page.

<!-- TODO: screenshot of successful install output -->

---

## Step 2: Run the setup wizard

```bash
reins init
```

This launches an interactive wizard that walks you through configuration. Here's what each step asks and what to pick:

### Step 2a: Security level

The wizard asks you to choose a security level — this controls how Reins treats different kinds of agent actions:

| Level | What it means | Best for |
|---|---|---|
| **Permissive** | Reading files is allowed automatically. Writing files and running commands require your approval. Deleting files also requires approval. | Developers who want minimal friction but still want a safety net. |
| **Balanced** (recommended) | Reading files is allowed automatically. Writing files and running commands require your approval. Deleting files is blocked entirely. | Most teams. Good default for an org-wide rollout. |
| **Strict** | Everything requires approval or is blocked — even reading files. Deleting files is blocked. Running shell commands is blocked. | Regulated environments (SOC 2, HIPAA) where every action must be explicitly approved. |

**If you're unsure, pick Balanced.** You can change it later with `reins policy`.

### Step 2b: Modules to protect

The wizard asks which categories of agent actions Reins should monitor:

- **FileSystem** — reading, writing, and deleting files
- **Shell** — running terminal commands (like `bash` or `exec`)
- **Browser** — navigating web pages, clicking buttons, typing text

All three are selected by default. Unless you have a specific reason to exclude one, **keep all three selected**.

The wizard may also show **Gateway** (outbound messages like Slack or email) and **Network** (HTTP requests, API calls) if your agent runtime supports them.

### Step 2c: Policy creation

After you choose, the wizard creates a policy file — a small configuration file that stores your choices. It saves to:

```
~/.openclaw/reins/policy.json
```

(`~` means your home directory — `/Users/yourname` on macOS, `C:\Users\yourname` on Windows, `/home/yourname` on Linux.)

You don't need to edit this file by hand. The `reins policy` command gives you a friendlier way to view and change it later.

### Step 2d: Hook installation

The wizard installs "hooks" — small checkpoints that fire before and after every agent action. When your AI agent tries to do something (edit a file, run a command, browse a page), the hook runs first and checks the action against your policy.

- **PreToolUse hook** — fires *before* the action. This is the one that can block or pause.
- **PostToolUse hook** — fires *after* the action. This one logs what happened for the audit trail.

These hooks are registered in your Claude Code settings file (`.claude/settings.json`). The wizard handles this automatically.

### Step 2e: Connect to Reins Cloud (optional)

The wizard asks if you want to connect to **Reins Cloud** (hosted at app.pegasi.ai). This is optional but recommended for teams:

| Without Reins Cloud | With Reins Cloud |
|---|---|
| Policies are local to each machine. | Policies are managed centrally — an admin sets the rules, and every team member's agent follows them. |
| Audit logs stay on the local machine. | Audit logs are uploaded to a shared dashboard where admins can review all agent activity across the team. |
| Each user manages their own config. | Admins can set **immutable rules** (marked CRITICAL) that individual users cannot override. |

If you choose to connect, the wizard asks for your email and sets up an API key automatically. Your IT or security lead may have already created an org on Reins Cloud — ask them for the API key if so.

> **Tip:** You can always connect later by running `reins init` again, or by setting the `REINS_WATCHTOWER_API_KEY` environment variable.

### Step 2f: Initial security scan

The wizard runs `reins scan` — an automated check of your environment for common misconfigurations. It looks for things like:

- Exposed credentials or API keys in environment variables
- Overly permissive file permissions on sensitive directories
- Missing or misconfigured security settings

The scan results appear in the terminal. Any issues found are informational — Reins doesn't change anything on your machine; it just tells you what to review.

<!-- TODO: screenshot of reins init wizard completing -->

---

## Step 3: Verify everything is connected

After the wizard finishes, run:

```bash
reins status
```

This shows a dashboard of your current setup. Here's what to check:

| Section | What to look for |
|---|---|
| **Hooks** | Both "Project" and/or "Global" should show **installed**. At least one must be installed for Reins to work. |
| **Watchtower** | If you connected to Reins Cloud, this should show your email and "connected." If you skipped it, it will say "not connected" — that's fine for local-only use. |
| **Policy** | Shows where your policy rules come from and how many rules are active. |

<!-- TODO: screenshot of reins status output -->

If hooks show "not installed," run `reins init` again — the wizard will reinstall them.

---

## Step 4: See it in action

Start your AI agent as you normally would (open Claude Code, launch an OpenClaw session, etc.). Try asking the agent to do something that Reins would check — for example:

> "Create a new file called test.txt with the text 'hello world'"

If your security level is set to **Balanced** or **Strict**, Reins will intercept this action. You'll see a message from Reins in your agent's output asking for your approval before the file is written.

**What approval looks like:** The agent will pause and show you a message describing what it wants to do. You can approve or deny right there in the agent's interface. For high-risk actions (marked CRITICAL), Reins generates a one-time confirmation token (a short code like `CONFIRM-A3F2B1`) that you must type or paste to proceed.

> **Blocked entirely?** If an action is blocked (not just paused for approval), see the [When Blocked](./when-blocked.md) runbook for what to do next.

---

## Step 5: Check the audit log

Every action your agent takes — allowed, blocked, or approved — is recorded in an append-only audit log (a file that can only be added to, never edited or deleted). To see recent entries:

```bash
reins audit -n 10
```

This shows the last 10 decisions. Each entry includes:

- **Timestamp** — when the action happened
- **Module** — what category (FileSystem, Shell, Browser, etc.)
- **Decision** — ALLOWED, BLOCKED, or WARNED
- **Reason** — why Reins made that decision

The raw log file lives at `~/.openclaw/reins/decisions.jsonl`. If you're connected to Reins Cloud, these entries are also uploaded to the central dashboard for your admin to review.

---

## What's next

You're set up. Here are the most useful things to know going forward:

| I want to... | Run this |
|---|---|
| View or change my security rules | `reins policy` |
| See enforcement statistics (how many actions allowed vs. blocked) | `reins stats` |
| Pull the latest policies from Reins Cloud | `reins sync` |
| Re-run the environment security scan | `reins scan` |
| Temporarily turn off enforcement (for debugging only) | `reins disable` — then `reins enable` to resume |
| Update Reins to the latest version | `reins upgrade` |

**Other docs in this repo:**

- [When Blocked](./when-blocked.md) — what to do when your agent gets stopped by Reins
- [Glossary](./glossary.md) — every term used in these docs, defined in one sentence
- [Admin Rollout Guide](./admin-rollout.md) — for IT/security leads deploying Reins to a whole team

---

## Troubleshooting

### "command not found" after installing

This usually means npm's global install directory is not in your system's PATH (the list of places your terminal looks for commands). Try:

```bash
npx @pegasi-ai/reins --version
```

If that works, the install succeeded but the path isn't set up. The fix depends on your system:

- **macOS/Linux:** Add npm's global bin to your PATH. Run `npm config get prefix` to find the directory, then add `<that directory>/bin` to your shell profile (`~/.bashrc`, `~/.zshrc`, etc.).
- **Windows:** Restart your terminal. If that doesn't help, reinstall Node.js using the official installer — it sets up PATH automatically.

### Hooks not firing

If Reins is installed but your agent's actions aren't being checked:

1. Run `reins status` — confirm hooks show "installed."
2. Make sure you're running your agent in the same directory (or user account) where you ran `reins init`.
3. If using Claude Code: check that `.claude/settings.json` contains PreToolUse entries. Run `reins init` again to reinstall them.

### Can't connect to Reins Cloud

- Check your internet connection.
- If your organization uses a proxy or firewall, make sure `app.pegasi.ai` is allowed.
- You can set connection details manually via environment variables: `REINS_WATCHTOWER_API_KEY` and optionally `REINS_WATCHTOWER_BASE_URL`.
- Reins works fully offline — if Reins Cloud is unreachable, your local policies still enforce. It never "fails open" (allows everything if it can't connect).
