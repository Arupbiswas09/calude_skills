# SETUP_FOR_CLAUDE.md — Agent runbook

**You are Claude Code. The user cloned this repo and asked you to "set everything
up."** Follow this runbook end to end. Do the work; don't just describe it. Be
safe: never commit secrets, never clobber the user's existing config, and confirm
company-policy-sensitive steps before running them.

---

## Step 0 — Detect the environment
- OS: macOS/Linux → use `install.sh`. Windows → use `install.ps1`.
- Confirm `claude` CLI, `node`/`npx`, `python3`, `git` exist. Note any missing.
- Find the repo root (this file's directory).

## Step 1 — Explain the plan, then get consent for anything risky
Tell the user, in 3–4 lines, what you'll install:
1. **Skills** (94 skill packs) → `~/.claude/skills/` — pure guidance, zero risk.
2. **Hooks** (format-on-edit, project-bootstrap nudge) → `~/.claude/hooks/`.
3. **Settings merge** (plugins, marketplaces, hooks) — merged, not clobbered.
4. **MCP servers** (memory, playwright, context7) — free, local, `npx`-based.
5. **Optional research tools** (agent-reach, mcporter/Exa, yt-dlp) — **only with
   the `--with-research` flag** and only after the user confirms it's allowed on
   this machine (agent-reach scrapes social sites — flag this on work devices).

Proceed with 1–4 by default. Ask before 5.

## Step 2 — Run the installer
```bash
# macOS/Linux
chmod +x install.sh && ./install.sh                 # add --with-research if approved
```
```powershell
# Windows / AVD
./install.ps1                                        # add -WithResearch if approved
```
If the user prefers, or the installer can't run, do the steps by hand using
`config/mcp-and-plugins.md` (it has every exact command).

## Step 3 — Secrets (never commit, never guess)
- The `env` block in `config/settings.template.json` has **placeholders** for the
  Figma token. Do NOT write a real token into any committed file.
- If the user needs Figma skills, tell them to set `FIGMA_ACCESS_TOKEN` in their
  local `~/.claude/settings.json` `env` themselves. Confirm it's absent from git.

## Step 4 — Permissions (how Claude Code asks, and how to reduce prompts)
Explain to the user:
- Claude Code asks permission before running tools/commands. They can **Allow**,
  **Allow for session**, or **Deny** each prompt.
- To pre-approve safe commands, add an `allow` list under `permissions` in
  `~/.claude/settings.json`, e.g.:
  ```json
  { "permissions": { "allow": ["Bash(git status)", "Bash(npm run *)", "Read(*)"] } }
  ```
- The **`/fewer-permission-prompts`** skill scans history and auto-builds a safe
  allowlist — offer to run it.
- Do **not** recommend `--dangerously-skip-permissions` on a work machine.
- MCP servers may need one-time approval on first use; `claude mcp list` shows
  connection status.

## Step 5 — Verify (prove it worked)
- `claude mcp list` → `memory`, `playwright`, `context7` show **Connected**.
- Skill count: `ls ~/.claude/skills | wc -l` (macOS/Linux) ≈ 94+.
- Tell the user to **restart Claude Code** so skills + MCP servers load, then
  confirm a couple of skills appear (e.g. `frontend-design`, `payload-cms`).

## Step 6 — First-run niceties (offer, don't force)
- Run the **`start-project`** skill on the user's current project to scaffold
  `CLAUDE.md` + `HANDBOOK.md` and wire in stack-relevant skills.
- Seed the **memory** graph with the user's projects (ask first — keep company
  details out of any public repo).

## Guardrails (always)
- Public repo? Never add secrets or confidential/company info. Recommend the repo
  be **private** if the user wants to store personal/company memory in it.
- Merge, don't overwrite: preserve existing `settings.json` keys, `env`, and hooks.
- Idempotent: re-running is safe.
- If something's missing (Node, pipx, claude), tell the user the one command to
  fix it rather than failing silently.

## Done
Summarize: what was installed, MCP status, skill count, anything skipped and why,
and the single next action (restart Claude Code).
