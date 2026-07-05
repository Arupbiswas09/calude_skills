---
name: start-project
description: >
  Bootstraps a project so all of your global capabilities are wired in and the
  right standing rules are active. Use when opening/starting/setting up a project,
  or when the user says "start project", "set up this project", "bootstrap",
  "get this project ready", "onboard this repo", or a SessionStart nudge reports
  the project is not bootstrapped. Detects the stack, writes/merges a project
  CLAUDE.md that points to the relevant already-installed skills + MCP servers,
  scaffolds HANDBOOK.md, and finds+installs any extra skill the stack needs.
---

# Start Project — one-command project bootstrap

your skills and MCP servers are installed at **user scope**, so they are ALREADY
available in every project. This skill does the per-project setup that scope
alone can't: detect the stack, turn on the right standing rules, scaffold docs,
and fill skill gaps. Run it once per project (idempotent — safe to re-run).

## What's globally available (remind the project of these)

**MCP servers** (all projects): `memory` (knowledge graph), `playwright` (browser
verify/DOM/screenshot), `context7` (version-accurate library docs).
**Research**: `agent-reach` CLI — keyless channels: web/Jina, Exa search
(`mcporter call 'exa.web_search_exa(...)'`), YouTube, GitHub, RSS.
**Key skills** by area: frontend-design, ui-ux-pro-max, impeccable, gsap-* (×8),
motion-dev-animations, threejs/r3f/webgpu-threejs-tsl, dataviz; nextjs-* (×4),
payload-cms, nestjs-starter; system-design (+22 building blocks); azure-* ; RN
(callstack + margelo sets); project-handbook.

## Steps

### 1. Detect the stack
Look at (don't guess): `package.json` (deps + scripts), `next.config.*`,
`payload.config.*`, `app.json`/`metro.config` (React Native), `*.bicep` / azure
configs, `.git` remotes (GitHub vs GitLab — watch for the deploy-split trap).
Summarize what this project is in one line.

### 2. Map stack → relevant skills (so they get used)
| If the project has… | Lean on these skills |
|---|---|
| Next.js | nextjs-core, nextjs-caching, nextjs-seo-performance, nextjs-react-best-practices, vercel-plugin:* |
| Payload CMS | payload-cms |
| React / any UI | frontend-design, ui-ux-pro-max, impeccable |
| Animation / motion | gsap-* , motion-dev-animations, ui-motion |
| 3D / WebGL | threejs, r3f, webgpu-threejs-tsl |
| NestJS / backend | nestjs-starter, system-design building blocks (api-design, data-storage, caching, resilience-failure, observability) |
| React Native / Expo | react-native-best-practices, react-navigation, react-native-testing, + margelo native-module skills |
| Azure | azure-app-service-deploy, azure-bicep-generator, azure-key-vault-helper, kql-query-builder |
| Charts / analytics | dataviz |

### 3. Write or merge the project CLAUDE.md
Create `CLAUDE.md` at project root (merge if it exists — never clobber). Include:
- **One-line what-this-is** (from step 1).
- **Stack + the relevant skills** to use (from step 2).
- **Standing rules:**
  - After building/changing a feature, update `HANDBOOK.md` + add a changelog
    line (project-handbook skill).
  - Verify UI/behaviour changes with the `playwright` MCP (drive the real flow,
    don't just typecheck).
  - Check library APIs via `context7` instead of guessing.
  - Token efficiency: no broad scans, no re-reads, tight tool calls.
  - Record durable project facts to the `memory` graph.
  - If this repo deploys from a *different* remote than it's edited in
    (GitHub-vs-GitLab split), FLAG before assuming an edit reaches prod.
- Any project-specific gotchas discovered in step 1.

### 4. Scaffold the handbook
If no `HANDBOOK.md`, create it via the **project-handbook** skill (read enough
code to fill sections 1–7 honestly; mark unknowns `TODO: confirm`).

### 5. Fill skill gaps (the "link the extra skill we need" part)
If the stack needs a capability with no matching skill in `~/.claude/skills/`:
1. Search GitHub (`gh search repos`), judge by CONTENT quality not stars.
2. Vet: real frontmatter, substantive body, genuine authorship — reject AI-slop
   / re-vendored copies / mislabeled repos.
3. Install to `~/.claude/skills/<name>/` (author frontmatter if missing; rename to
   avoid collisions). Report what was added and why.
If nothing genuine exists, say so and offer to author a custom skill instead.

### 6. Seed memory
Add this project as an entity in the `memory` graph (name, what it is, stack,
repo/deploy facts) so future sessions start with context.

## Output
End with a short summary: what the project is, which skills apply, what was
created (CLAUDE.md / HANDBOOK.md), any skills installed, and anything flagged.
Keep it tight — no wall of text.
