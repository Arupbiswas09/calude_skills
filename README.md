<div align="center">

<img src="assets/banner.svg" alt="claude_skills" width="100%" />

<br/>

![Skills](https://img.shields.io/badge/skills-94%2B-7c5cff?style=for-the-badge)
![MCP](https://img.shields.io/badge/MCP_servers-3-c04be0?style=for-the-badge)
![Setup](https://img.shields.io/badge/setup-one_command-ff8a3d?style=for-the-badge)
![License](https://img.shields.io/badge/license-MIT-22c55e?style=for-the-badge)
![Platforms](https://img.shields.io/badge/macOS_·_Linux_·_Windows-supported-38bdf8?style=for-the-badge)

**A clone-and-go superpower pack for [Claude Code](https://claude.com/claude-code).**
Hand this repo to Claude, say *"set everything up"*, and it installs 94+ skills,
3 MCP servers, auto-documentation, graph memory, and per-project bootstrapping —
on any machine, under any Claude login.

</div>

---

## ✨ TL;DR

```bash
git clone https://github.com/Arupbiswas09/calude_skills.git
cd calude_skills
```
Then either **hand it to Claude** — open Claude Code in this folder and say:

> *"Read `SETUP_FOR_CLAUDE.md` and set everything up."*

…or **run the installer yourself**:

```bash
# macOS / Linux
./install.sh                 # add --with-research for the web-research tools

# Windows / Azure Virtual Desktop (PowerShell)
./install.ps1                # add -WithResearch
```
Restart Claude Code. Done. Everything below is now available in **every** project.

---

## 🧠 What you get, in one picture

```mermaid
flowchart TD
    A([git clone this repo]) --> B{Setup}
    B -->|hand to Claude| C[SETUP_FOR_CLAUDE.md<br/>Claude runs the whole install]
    B -->|run yourself| D[install.sh / install.ps1]
    C --> E
    D --> E

    subgraph E [Installed at USER scope → every project, automatically]
      direction LR
      S[🧩 94+ Skills<br/>design · motion · 3D · web<br/>backend · system-design · azure · RN]
      M[🔌 3 MCP servers<br/>memory · playwright · context7]
      H[🪝 Hooks<br/>format-on-edit · bootstrap-nudge]
    end

    E --> F[🚀 Open any project → 'set up this project']
    F --> G[start-project skill:<br/>detect stack · wire skills · CLAUDE.md<br/>scaffold HANDBOOK.md · install missing skill]
    G --> H2[📖 Living docs + 🕸️ graph memory<br/>stay current as you build]
```

### The 3-layer system

| Layer | What it does | Automatic? |
|---|---|---|
| **1 · Global capabilities** | All skills + MCP servers live at *user scope*, so they're available in **every** project without per-project setup. | ✅ Always on |
| **2 · Auto-detect** | A `SessionStart` hook notices an un-bootstrapped project and nudges Claude to offer setup. | ✅ On open |
| **3 · One-command bootstrap** | `start-project` detects the stack, writes `CLAUDE.md` + standing rules, scaffolds `HANDBOOK.md`, and **finds & installs any missing skill** the stack needs. | ▶️ On request |

---

## 🧩 What's inside

```mermaid
mindmap
  root((claude_skills))
    Design
      frontend-design
      ui-ux-pro-max
      impeccable
      ui-design-a11y
    Motion
      gsap ×8
      motion-dev
      d3-motion
    3D_WebGL
      threejs
      r3f
      webgpu-tsl
    Web
      nextjs ×4
    Backend
      nestjs-starter
      payload-cms
    SystemDesign
      system-design +22 blocks
    Cloud
      azure ×6
      azure-devops ×5
      cloudflare ×10
    Mobile
      react-native ×15
    AI_Media
      higgsfield ×5
      seedance
    Workflow
      project-handbook
      start-project
      agent-reach
```

<details>
<summary><b>🎨 Design & UI</b></summary>

`frontend-design` · `ui-ux-pro-max` · `impeccable` · `ui-design-core` · `ui-design-a11y` · `d3-motion`
</details>

<details>
<summary><b>🎞️ Motion & Animation (GreenSock official ×8 + Motion.dev)</b></summary>

`gsap-core` · `gsap-timeline` · `gsap-scrolltrigger` · `gsap-plugins` · `gsap-react` · `gsap-frameworks` · `gsap-utils` · `gsap-performance` · `motion-dev-animations`
</details>

<details>
<summary><b>🧊 3D / WebGL</b></summary>

`threejs` · `r3f` (React Three Fiber) · `webgpu-threejs-tsl`
</details>

<details>
<summary><b>⚛️ Next.js & Web</b></summary>

`nextjs-core` · `nextjs-caching` · `nextjs-seo-performance` · `nextjs-react-best-practices`
</details>

<details>
<summary><b>🛠️ Backend</b></summary>

`nestjs-starter` · `payload-cms` *(custom)*
</details>

<details>
<summary><b>🏛️ System Design (23 skills)</b></summary>

`system-design` · `distributed-systems-design` · `requirements-scoping` · `back-of-the-envelope` · `api-design` · `caching` · `load-balancing` · `data-storage` · `consistency-coordination` · `messaging-streaming` · `service-decomposition` · `scaling-evolution` · `resilience-failure` · `observability` · `distributed-logging` · `distributed-search` · `content-delivery` · `dns` · `blob-store` · `sequencer` · `sharded-counters` · `task-scheduling` · `architecture-diagram`
</details>

<details>
<summary><b>☁️ Azure & DevOps (11)</b></summary>

`azure-app-service-deploy` · `azure-bicep-generator` · `azure-cost-analyzer` · `azure-key-vault-helper` · `azure-policy-author` · `kql-query-builder` · `boards-my-work` · `boards-work-item-summary` · `pipelines-build-summary` · `security-alert-review` · `work-iterations`
</details>

<details>
<summary><b>📱 React Native (Callstack + Margelo, 15)</b></summary>

`react-native-best-practices` · `react-navigation` · `react-native-testing` · `react-native-brownfield-migration` · `react-native-tv-best-practices` · `create-react-native-library` · `upgrading-react-native` · `build-nitro-modules` · `react-native-mmkv` · `react-native-nitro-fetch` · `react-native-vision-camera` · `rn-cpp` · `rn-kotlin` · `rn-swift` · `rn-library-api-design`
</details>

<details>
<summary><b>🌩️ Cloudflare (10)</b></summary>

`cloudflare` · `workers-best-practices` · `wrangler` · `durable-objects` · `sandbox-sdk` · `agents-sdk` · `turnstile-spin` · `cloudflare-email-service` · `cloudflare-one` · `cloudflare-one-migrations`
</details>

<details>
<summary><b>🎬 AI Media</b></summary>

`higgsfield-generate` · `higgsfield-product-photoshoot` · `higgsfield-marketplace-cards` · `higgsfield-soul-id` · `higgsfield-websites` · `seedance`
</details>

<details>
<summary><b>🧰 Workflow & Meta (custom)</b></summary>

`project-handbook` (living docs) · `start-project` (bootstrap) · `agent-reach` (web research) · `web-perf` · `blender-pro`
</details>

---

## 🔌 MCP servers, plugins & tools

Full command reference: **[`config/mcp-and-plugins.md`](config/mcp-and-plugins.md)**

| | What | Cost |
|---|---|---|
| 🕸️ **memory** | Knowledge-graph memory — Claude stores/retrieves only relevant context → fewer tokens | Free, local |
| 🎭 **playwright** | Browser automation — navigate, assert DOM, screenshot, verify real flows | Free, local |
| 📚 **context7** | Version-accurate library docs on demand → no stale-API guessing | Free |
| 🧩 **Plugins** | Vercel, Figma (official), engineering-skills, karpathy-guidelines | Free |
| 🔎 **agent-reach** *(optional)* | Web research router (Exa search, YouTube, GitHub, RSS…) | Free, `--with-research` |

---

## 🔑 Permissions — how to grant & reduce prompts

Claude Code asks before running tools. You can **Allow**, **Allow for session**, or **Deny**.

**Pre-approve safe commands** in `~/.claude/settings.json`:
```json
{ "permissions": { "allow": ["Bash(git status)", "Bash(npm run *)", "Read(*)"] } }
```
- Run **`/fewer-permission-prompts`** to auto-build a safe allowlist from your history.
- MCP servers may need one-time approval on first use — `claude mcp list` shows status.
- ⚠️ Avoid `--dangerously-skip-permissions` on a work machine.

---

## 🔒 Security & company machines — read this

- **No secrets in this repo.** The Figma token uses a placeholder; set real keys
  only in your local `settings.json` (git-ignored patterns included).
- **Public repo?** Keep company/confidential info out of it — your `memory-graph.json`
  is git-ignored for that reason. If you want to store personal/company memory
  here, **make the repo private first.**
- **On a corporate machine (e.g. Azure Virtual Desktop):** the `--with-research`
  tools (esp. `agent-reach`, which scrapes social platforms) may violate IT
  policy. **Clear them with IT before installing.** The skills themselves are
  pure text guidance and low-risk.

---

## 💻 Per-OS notes

| | macOS / Linux | Windows / AVD |
|---|---|---|
| Installer | `./install.sh` | `./install.ps1` |
| Skills path | `~/.claude/skills` | `%USERPROFILE%\.claude\skills` |
| Hooks | bash `.sh` | PowerShell `.ps1` |
| Requirements | Node 18+, `claude`, (Python+pipx for research) | same, via winget/choco |

**Same login, new machine?** Your Claude *login* syncs your account — but **not**
these files. Just `git clone` + run the installer on the new box. That's the whole
point of this repo: reproducible setup under any Claude Code ID.

---

## 🗂️ Repo layout

```
calude_skills/
├── README.md                 ← you are here
├── SETUP_FOR_CLAUDE.md       ← the runbook you hand to Claude
├── install.sh / install.ps1  ← one-command installers
├── skills/                   ← 94+ skill packs
├── hooks/                    ← format-on-edit + bootstrap-nudge (sh + ps1)
├── config/
│   ├── settings.template.json    ← merged into your settings (no secrets)
│   └── mcp-and-plugins.md         ← every MCP/plugin/tool command
└── memory/                   ← knowledge-graph guide + example seed
```

---

## 🙏 Acknowledgements

Skills aggregated from many excellent authors, under their original licenses:
**GreenSock** (GSAP), **Callstack** & **Margelo** (React Native), **Anthropic**
(frontend-design, memory server), **Cloudflare**, **Microsoft** (Azure DevOps,
Playwright), **Upstash** (Context7), **topoteretes**, **proyecto26** &
**ryanthedev** (system design), **BunsDev** (Three.js), and others. The
installers, hooks, docs, and `payload-cms` / `project-handbook` / `start-project`
skills are original. See individual `SKILL.md` files for provenance.

<div align="center"><sub>Built for Claude Code · MIT · Keep secrets out of public repos 🔐</sub></div>
