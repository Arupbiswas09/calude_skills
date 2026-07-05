#!/usr/bin/env bash
# SessionStart hook: if the working directory looks like a real dev project
# (has package.json) but hasn't been bootstrapped yet (no HANDBOOK.md), emit a
# one-line nudge so the session knows to offer the start-project setup.
# Silent otherwise — never noisy in already-set-up or non-project dirs.
dir="${CLAUDE_PROJECT_DIR:-$PWD}"

# Only nudge for actual code projects.
[ -f "$dir/package.json" ] || [ -f "$dir/pyproject.toml" ] || [ -f "$dir/go.mod" ] || exit 0

# Already bootstrapped? stay quiet.
[ -f "$dir/HANDBOOK.md" ] && exit 0
[ -f "$dir/docs/HANDBOOK.md" ] && exit 0

echo "This project has no HANDBOOK.md yet. If we're starting real work here, run the start-project skill to bootstrap it (detect stack, wire in the right skills + standing rules, scaffold docs, install any missing skill). Offer this to the user before diving in."
exit 0
