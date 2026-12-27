#!/usr/bin/env bash
# Markdown Editor 1.3

set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_ROOT"
exec swift run MarkdownEditor
