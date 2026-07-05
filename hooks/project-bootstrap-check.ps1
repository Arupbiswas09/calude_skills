# SessionStart hook (Windows/PowerShell): nudge to bootstrap an un-set-up project.
$ErrorActionPreference = 'SilentlyContinue'
$dir = $env:CLAUDE_PROJECT_DIR
if (-not $dir) { $dir = (Get-Location).Path }

$isProject = (Test-Path (Join-Path $dir 'package.json')) -or `
             (Test-Path (Join-Path $dir 'pyproject.toml')) -or `
             (Test-Path (Join-Path $dir 'go.mod'))
if (-not $isProject) { exit 0 }

if ((Test-Path (Join-Path $dir 'HANDBOOK.md')) -or (Test-Path (Join-Path $dir 'docs\HANDBOOK.md'))) { exit 0 }

Write-Output "This project has no HANDBOOK.md yet. If we're starting real work here, run the start-project skill to bootstrap it (detect stack, wire in the right skills + standing rules, scaffold docs, install any missing skill). Offer this to the user before diving in."
exit 0
