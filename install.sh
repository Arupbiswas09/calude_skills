#!/usr/bin/env bash
# ============================================================================
#  claude_skills — full setup installer (macOS / Linux)
#  Idempotent. Safe to re-run. Never writes secrets. Never clobbers your config.
#
#  Usage:
#    ./install.sh                 # skills + hooks + settings + MCP servers
#    ./install.sh --with-research # also install agent-reach + mcporter/Exa + yt-dlp
#    ./install.sh --skills-only   # only copy skills (most portable, zero deps)
# ============================================================================
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_HOME="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
WITH_RESEARCH=0; SKILLS_ONLY=0
for a in "$@"; do
  case "$a" in
    --with-research) WITH_RESEARCH=1 ;;
    --skills-only)   SKILLS_ONLY=1 ;;
  esac
done

say() { printf '\033[1;36m▸ %s\033[0m\n' "$1"; }
ok()  { printf '\033[1;32m✔ %s\033[0m\n' "$1"; }
warn(){ printf '\033[1;33m! %s\033[0m\n' "$1"; }

say "Installing into $CLAUDE_HOME"
mkdir -p "$CLAUDE_HOME/skills" "$CLAUDE_HOME/hooks"

# 1) SKILLS -------------------------------------------------------------------
say "Copying skills…"
cp -R "$REPO_DIR/skills/." "$CLAUDE_HOME/skills/"
ok "Skills installed: $(ls "$CLAUDE_HOME/skills" | wc -l | tr -d ' ')"

if [ "$SKILLS_ONLY" -eq 1 ]; then ok "Skills-only install complete."; exit 0; fi

# 2) HOOKS --------------------------------------------------------------------
say "Installing hooks…"
cp "$REPO_DIR/hooks/"*.sh "$CLAUDE_HOME/hooks/"
chmod +x "$CLAUDE_HOME/hooks/"*.sh
ok "Hooks installed"

# 3) SETTINGS MERGE (no clobber, no fake secrets) -----------------------------
say "Merging settings.json…"
python3 - "$CLAUDE_HOME" <<'PY'
import json, os, sys
home = sys.argv[1]
path = os.path.join(home, "settings.json")
try:
    with open(path) as f: s = json.load(f)
except Exception:
    s = {}

# plugins & marketplaces (add keys, keep existing)
s.setdefault("enabledPlugins", {}).update({
    "vercel-plugin@vercel-vercel-plugin": True,
    "engineering-skills@claude-code-skills": True,
    "figma@claude-plugins-official": True,
    "andrej-karpathy-skills@karpathy-skills": True,
})
s.setdefault("extraKnownMarketplaces", {}).update({
    "claude-code-skills": {"source": {"source": "git", "url": "https://github.com/alirezarezvani/claude-skills.git"}},
    "karpathy-skills": {"source": {"source": "github", "repo": "forrestchang/andrej-karpathy-skills"}},
})
# preferences only if unset (don't override yours)
s.setdefault("effortLevel", "max")

# hooks (merge our two, dedupe by command)
hooks = s.setdefault("hooks", {})
def add_hook(event, matcher, cmd):
    arr = hooks.setdefault(event, [])
    for grp in arr:
        for h in grp.get("hooks", []):
            if h.get("command") == cmd: return
    entry = {"hooks": [{"type": "command", "command": cmd}]}
    if matcher: entry["matcher"] = matcher
    arr.append(entry)

add_hook("PostToolUse", "Write|Edit", f"{home}/hooks/format-on-edit.sh")
add_hook("SessionStart", None, f"{home}/hooks/project-bootstrap-check.sh")

with open(path, "w") as f: json.dump(s, f, indent=2)
print("settings.json merged (existing env/secrets untouched)")
PY
ok "Settings merged"

# 4) MCP SERVERS --------------------------------------------------------------
if command -v claude >/dev/null 2>&1; then
  say "Adding MCP servers…"
  claude mcp add memory     --scope user -e MEMORY_FILE_PATH="$CLAUDE_HOME/memory-graph.json" -- npx -y @modelcontextprotocol/server-memory 2>/dev/null || warn "memory already added"
  claude mcp add playwright --scope user -- npx -y @playwright/mcp@latest 2>/dev/null || warn "playwright already added"
  claude mcp add context7   --scope user -- npx -y @upstash/context7-mcp 2>/dev/null || warn "context7 already added"
  [ -f "$CLAUDE_HOME/memory-graph.json" ] || printf '' > "$CLAUDE_HOME/memory-graph.json"
  ok "MCP servers configured (run 'claude mcp list' to verify)"
else
  warn "'claude' CLI not found — skipping MCP setup. Install Claude Code, then re-run."
fi

# 5) OPTIONAL RESEARCH TOOLS --------------------------------------------------
if [ "$WITH_RESEARCH" -eq 1 ]; then
  say "Installing research tools (agent-reach, mcporter+Exa, yt-dlp)…"
  warn "On a work machine, confirm these comply with company policy first."
  command -v pipx >/dev/null 2>&1 || { command -v brew >/dev/null 2>&1 && brew install pipx && pipx ensurepath; }
  if command -v pipx >/dev/null 2>&1; then
    pipx install agent-reach 2>/dev/null || pipx install https://github.com/Panniantong/agent-reach/archive/main.zip 2>/dev/null || warn "agent-reach install skipped"
    pipx install yt-dlp 2>/dev/null || warn "yt-dlp install skipped"
    mkdir -p "$HOME/Library/Application Support/yt-dlp" 2>/dev/null || true
    CFG="$HOME/Library/Application Support/yt-dlp/config"
    grep -qxF -- '--js-runtimes node' "$CFG" 2>/dev/null || printf '%s\n' '--js-runtimes node' >> "$CFG" 2>/dev/null || true
  else warn "pipx unavailable — skipped agent-reach/yt-dlp"; fi
  if command -v npm >/dev/null 2>&1; then
    npm install -g mcporter 2>/dev/null && mcporter config add exa https://mcp.exa.ai/mcp 2>/dev/null || warn "mcporter/Exa skipped"
  fi
  ok "Research tools step done"
fi

echo
ok "Done. Restart Claude Code so new skills + MCP servers load."
echo "   Skills:  $CLAUDE_HOME/skills   ($(ls "$CLAUDE_HOME/skills" | wc -l | tr -d ' ') installed)"
echo "   Verify:  claude mcp list"
warn "If you use Figma skills, set FIGMA_ACCESS_TOKEN in settings.json env yourself (never commit it)."
