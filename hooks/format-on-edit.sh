#!/usr/bin/env bash
# PostToolUse hook: format the just-edited file with the PROJECT-LOCAL prettier,
# if one exists and the extension is supported. Silent no-op otherwise, so it is
# safe across every project (never touches files in repos without prettier).
input=$(cat)
file=$(printf '%s' "$input" | python3 -c 'import sys,json
try:
    d=json.load(sys.stdin); print(d.get("tool_input",{}).get("file_path",""))
except Exception:
    print("")' 2>/dev/null)

[ -z "$file" ] && exit 0
[ ! -f "$file" ] && exit 0

case "$file" in
  *.js|*.jsx|*.ts|*.tsx|*.mjs|*.cjs|*.json|*.css|*.scss|*.less|*.md|*.mdx|*.html|*.vue|*.svelte|*.yaml|*.yml) ;;
  *) exit 0 ;;
esac

# Walk up from the file's directory to find a project-local prettier binary.
dir=$(cd "$(dirname "$file")" 2>/dev/null && pwd) || exit 0
while [ -n "$dir" ] && [ "$dir" != "/" ]; do
  if [ -x "$dir/node_modules/.bin/prettier" ]; then
    "$dir/node_modules/.bin/prettier" --write --log-level silent "$file" 2>/dev/null
    exit 0
  fi
  dir=$(dirname "$dir")
done
exit 0
