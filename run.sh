#!/usr/bin/env bash
# Vidar Editor

set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_ROOT"
exec swift run VidarEditor
