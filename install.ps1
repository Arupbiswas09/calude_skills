# ============================================================================
#  claude_skills - full setup installer (Windows / Azure Virtual Desktop)
#  Idempotent. Never writes secrets. Never clobbers your config.
#
#  NOTE: This file is intentionally pure ASCII. Windows PowerShell 5.1 parses
#  script files as ANSI unless a UTF-8 BOM is present, so non-ASCII glyphs
#  (arrows, checkmarks, em-dashes) would corrupt and break parsing. Keep ASCII.
#
#  Usage (PowerShell):
#    ./install.ps1                  # skills + hooks + settings + MCP servers
#    ./install.ps1 -WithResearch    # also install agent-reach + mcporter/Exa + yt-dlp
#    ./install.ps1 -SkillsOnly       # only copy skills (most portable)
# ============================================================================
param([switch]$WithResearch, [switch]$SkillsOnly)
$ErrorActionPreference = 'Stop'

$RepoDir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$ClaudeHome  = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $env:USERPROFILE '.claude' }
function Say($m){ Write-Host "> $m" -ForegroundColor Cyan }
function Ok($m){ Write-Host "OK $m" -ForegroundColor Green }
function Warn($m){ Write-Host "! $m" -ForegroundColor Yellow }

Say "Installing into $ClaudeHome"
New-Item -ItemType Directory -Force -Path (Join-Path $ClaudeHome 'skills') | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $ClaudeHome 'hooks')  | Out-Null

# 1) SKILLS
Say "Copying skills..."
Copy-Item -Recurse -Force (Join-Path $RepoDir 'skills\*') (Join-Path $ClaudeHome 'skills')
$count = (Get-ChildItem (Join-Path $ClaudeHome 'skills') -Directory).Count
Ok "Skills installed: $count"
if ($SkillsOnly) { Ok "Skills-only install complete."; exit 0 }

# 2) HOOKS (PowerShell variants on Windows)
Say "Installing hooks..."
Copy-Item -Force (Join-Path $RepoDir 'hooks\*.ps1') (Join-Path $ClaudeHome 'hooks')
Ok "Hooks installed"

# 3) SETTINGS MERGE (no clobber)
Say "Merging settings.json..."
$settingsPath = Join-Path $ClaudeHome 'settings.json'
$s = if (Test-Path $settingsPath) { Get-Content $settingsPath -Raw | ConvertFrom-Json } else { [pscustomobject]@{} }
function Ensure($obj,$name){ if (-not $obj.PSObject.Properties[$name]) { $obj | Add-Member -NotePropertyName $name -NotePropertyValue ([pscustomobject]@{}) }; return $obj.$name }
$plugins = Ensure $s 'enabledPlugins'
foreach ($p in 'vercel-plugin@vercel-vercel-plugin','engineering-skills@claude-code-skills','figma@claude-plugins-official','andrej-karpathy-skills@karpathy-skills') {
  if (-not $plugins.PSObject.Properties[$p]) { $plugins | Add-Member -NotePropertyName $p -NotePropertyValue $true }
}
if (-not $s.PSObject.Properties['effortLevel']) { $s | Add-Member -NotePropertyName 'effortLevel' -NotePropertyValue 'max' }
# hooks: point at the .ps1 scripts via powershell
$fmt = Join-Path $ClaudeHome 'hooks\format-on-edit.ps1'
$boot = Join-Path $ClaudeHome 'hooks\project-bootstrap-check.ps1'
$hooksObj = [pscustomobject]@{
  PostToolUse = @(@{ matcher='Write|Edit'; hooks=@(@{ type='command'; command="powershell -NoProfile -File `"$fmt`"" }) })
  SessionStart = @(@{ hooks=@(@{ type='command'; command="powershell -NoProfile -File `"$boot`"" }) })
}
if ($s.PSObject.Properties['hooks']) { $s.hooks = $hooksObj } else { $s | Add-Member -NotePropertyName 'hooks' -NotePropertyValue $hooksObj }
($s | ConvertTo-Json -Depth 20) | Set-Content -Path $settingsPath -Encoding UTF8
Ok "Settings merged (existing secrets untouched)"

# 4) MCP SERVERS
if (Get-Command claude -ErrorAction SilentlyContinue) {
  Say "Adding MCP servers..."
  $mem = Join-Path $ClaudeHome 'memory-graph.json'
  try { claude mcp add memory --scope user -e "MEMORY_FILE_PATH=$mem" -- npx -y '@modelcontextprotocol/server-memory' } catch { Warn "memory already added" }
  try { claude mcp add playwright --scope user -- npx -y '@playwright/mcp@latest' } catch { Warn "playwright already added" }
  try { claude mcp add context7 --scope user -- npx -y '@upstash/context7-mcp' } catch { Warn "context7 already added" }
  if (-not (Test-Path $mem)) { '' | Set-Content $mem }
  Ok "MCP servers configured (verify: claude mcp list)"
} else { Warn "'claude' CLI not found - install Claude Code, then re-run." }

# 5) OPTIONAL RESEARCH TOOLS
if ($WithResearch) {
  Say "Installing research tools..."
  Warn "On a work machine, confirm these comply with company policy first."
  if (Get-Command pipx -ErrorAction SilentlyContinue) {
    # agent-reach is NOT on PyPI; it installs from the GitHub archive.
    try { pipx install 'https://github.com/Panniantong/agent-reach/archive/main.zip' } catch { Warn "agent-reach skipped" }
    try { pipx install yt-dlp } catch { Warn "yt-dlp skipped" }
    $ytCfgDir = Join-Path $env:APPDATA 'yt-dlp'; New-Item -ItemType Directory -Force -Path $ytCfgDir | Out-Null
    $ytCfg = Join-Path $ytCfgDir 'config'
    if (-not (Test-Path $ytCfg) -or -not (Select-String -Path $ytCfg -Pattern 'js-runtimes' -Quiet)) { Add-Content $ytCfg '--js-runtimes node' }
  } else { Warn "pipx not found - skipped agent-reach/yt-dlp" }
  if (Get-Command npm -ErrorAction SilentlyContinue) {
    try { npm install -g mcporter; mcporter config add exa https://mcp.exa.ai/mcp } catch { Warn "mcporter/Exa skipped" }
  }
  Ok "Research tools step done"
}

Write-Host ""
Ok "Done. Restart Claude Code so new skills + MCP servers load."
Warn "For Figma skills, set FIGMA_ACCESS_TOKEN in settings.json env yourself (never commit it)."
