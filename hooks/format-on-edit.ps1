# PostToolUse hook (Windows/PowerShell): format the just-edited file with the
# PROJECT-LOCAL prettier, if one exists and the extension is supported.
# Silent no-op otherwise. Safe across every project.
$ErrorActionPreference = 'SilentlyContinue'
$input_json = [Console]::In.ReadToEnd()
try { $data = $input_json | ConvertFrom-Json } catch { exit 0 }
$file = $data.tool_input.file_path
if (-not $file -or -not (Test-Path $file)) { exit 0 }

$ext = [System.IO.Path]::GetExtension($file).ToLower()
$ok = @('.js','.jsx','.ts','.tsx','.mjs','.cjs','.json','.css','.scss','.less','.md','.mdx','.html','.vue','.svelte','.yaml','.yml')
if ($ok -notcontains $ext) { exit 0 }

# Walk up to find a project-local prettier
$dir = Split-Path -Parent (Resolve-Path $file)
while ($dir) {
  $bin = Join-Path $dir 'node_modules\.bin\prettier.cmd'
  if (Test-Path $bin) { & $bin --write --log-level silent $file 2>$null; exit 0 }
  $parent = Split-Path -Parent $dir
  if ($parent -eq $dir) { break }
  $dir = $parent
}
exit 0
