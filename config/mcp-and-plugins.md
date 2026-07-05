# MCP servers, plugins & CLI tools — full setup reference

Everything here is set up automatically by `install.sh` / `install.ps1`. This file
is the source of truth if you want to do it by hand or understand what runs.

---

## 1. MCP servers (user scope → available in every project)

All are free, local, and connect directly to Claude Code. Node.js is required
(`npx` ships with it).

| Server | Command | Purpose |
|---|---|---|
| **memory** | `npx -y @modelcontextprotocol/server-memory` | Knowledge-graph memory. Stores entities/relations/observations so Claude retrieves only relevant context → fewer tokens. |
| **playwright** | `npx -y @playwright/mcp@latest` | Browser automation — navigate, assert DOM, screenshot, verify real flows. |
| **context7** | `npx -y @upstash/context7-mcp` | Version-accurate library docs on demand (Next.js/React/etc.) → kills stale-API guessing. |

Install commands:
```bash
claude mcp add memory     --scope user -e MEMORY_FILE_PATH="$HOME/.claude/memory-graph.json" -- npx -y @modelcontextprotocol/server-memory
claude mcp add playwright --scope user -- npx -y @playwright/mcp@latest
claude mcp add context7   --scope user -- npx -y @upstash/context7-mcp
```
Verify: `claude mcp list`

> **memory graph file**: set `MEMORY_FILE_PATH` to a stable path
> (`$HOME/.claude/memory-graph.json`). On Windows use
> `%USERPROFILE%\.claude\memory-graph.json`.

---

## 2. Plugins & marketplaces (installed via settings.json)

The installer merges these into `~/.claude/settings.json`. Claude Code installs
the plugins from their marketplaces on next start.

**Plugins**
- `vercel-plugin@vercel-vercel-plugin` — Next.js / Vercel / AI SDK expertise + skills
- `figma@claude-plugins-official` — official Figma MCP + design skills
- `engineering-skills@claude-code-skills` — 23 engineering skills
- `andrej-karpathy-skills@karpathy-skills` — LLM coding guidelines

**Marketplaces (extraKnownMarketplaces)**
- `claude-code-skills` → `https://github.com/alirezarezvani/claude-skills.git`
- `karpathy-skills` → `github:forrestchang/andrej-karpathy-skills`

Manual equivalent (if you prefer the CLI):
```bash
claude plugin marketplace add alirezarezvani/claude-skills
claude plugin marketplace add forrestchang/andrej-karpathy-skills
# vercel & figma marketplaces are official/built-in
```

---

## 3. CLI research tools (optional — clear with IT on a work machine)

These execute code / fetch the web. On a **corporate machine, check policy first**
(esp. `agent-reach`, which scrapes social platforms).

### agent-reach — internet research router (Python, via pipx)
```bash
pipx install agent-reach          # or: pipx install https://github.com/Panniantong/agent-reach/archive/main.zip
agent-reach doctor                # shows which channels are live
```
Keyless channels: Web (Jina Reader), GitHub, RSS, V2EX, Bilibili-search, plus
YouTube and Exa search once the two tools below are set up.

### mcporter + Exa (free web search, no API key)
```bash
npm install -g mcporter
mcporter config add exa https://mcp.exa.ai/mcp
# use: mcporter call 'exa.web_search_exa(query: "...", numResults: 5)'
```

### yt-dlp (YouTube transcripts/search) — needs a JS runtime
```bash
pipx install yt-dlp
mkdir -p "$HOME/Library/Application Support/yt-dlp"          # macOS path
printf '%s\n' '--js-runtimes node' >> "$HOME/Library/Application Support/yt-dlp/config"
# Windows config lives at %APPDATA%\yt-dlp\config
```

---

## 4. Requirements

- **Node.js 18+** (for `npx` MCP servers, mcporter) — https://nodejs.org
- **Claude Code CLI** — the `claude` command
- **Python 3.10+ & pipx** (only for the optional CLI research tools)
- **git** & **gh** (GitHub CLI) — for the skill-gap installer in `start-project`
