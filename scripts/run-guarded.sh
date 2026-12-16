#!/bin/bash
set -eu
repo_root=$(git rev-parse --show-toplevel)
exec python3 /Users/nishiyama/.codex/unity-launcher/guard-workspace.py --repo-root "$repo_root" "$@"
