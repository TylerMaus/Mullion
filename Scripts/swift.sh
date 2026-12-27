#!/bin/bash
# Keep SwiftPM and Clang caches with this checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
export TMPDIR="$PWD/.build/tmp"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$TMPDIR"
subcommand="$1"
shift
exec swift "$subcommand" --cache-path "$PWD/.build/cache" \
    --config-path "$PWD/.build/config" --security-path "$PWD/.build/security" \
    --manifest-cache local "$@"
