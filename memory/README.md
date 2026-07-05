# Memory (knowledge graph)

The `memory` MCP server stores a knowledge graph at
`~/.claude/memory-graph.json` — entities, relations, and observations that Claude
retrieves on demand so it doesn't re-read history or make you re-explain context
(fewer tokens, more continuity).

## ⚠️ Keep private data OUT of this (public) repo
Your real memory graph is **personal / company-specific** and lives only on your
machine. Do **not** commit it here if this repo is public. `memory-graph.json`
is git-ignored for that reason.

## Seeding your graph (locally)
1. After install, the file starts empty at `~/.claude/memory-graph.json`.
2. Ask Claude to "seed the memory graph with my projects" — it will write
   entities/relations for you. Or edit the file directly.

Format: one JSON object per line.
```json
{"type":"entity","name":"My Project","entityType":"project","observations":["What it is","Key decision","Gotcha"]}
{"type":"entity","name":"Me","entityType":"person","observations":["Role","Preferences"]}
{"type":"relation","from":"Me","to":"My Project","relationType":"works on"}
```
See `memory-graph.seed.example.json` for a runnable, non-confidential example.
