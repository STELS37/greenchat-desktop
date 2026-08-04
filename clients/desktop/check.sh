#!/usr/bin/env bash
# Public GreenChat Desktop gate: compile the Tauri shell and run native routing/session tests.
# Windows packaging and SignPath workflow contracts are verified by scripts/build-windows-desktop.*.
# Cargo.lock follows current Tauri 2 dependencies and therefore requires rustup stable.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/src-tauri"
ROOT="$(cd "$HERE/../.." && pwd)"
RUSTUP="${RUSTUP_HOME_BIN:-$HOME/.cargo/bin/rustup}"

if [ ! -x "$RUSTUP" ]; then
  echo "SMOKE-CLIENTS: rustup unavailable at $RUSTUP; install rustup stable (system cargo is not accepted)" >&2
  exit 1
fi
if ! "$RUSTUP" run stable rustc --version >/dev/null 2>&1; then
  echo "SMOKE-CLIENTS: rustup stable is not installed; run 'rustup toolchain install stable --profile minimal'" >&2
  exit 1
fi

cd "$SRC"
echo "desktop: cargo check ($("$RUSTUP" run stable rustc --version))"
"$RUSTUP" run stable cargo check --quiet
echo "desktop: cargo test (deep-link routing)"
"$RUSTUP" run stable cargo test --quiet
echo "desktop: public Windows release contracts"
node "$ROOT/scripts/build-windows-desktop.mjs" --self-check
node --test "$ROOT/scripts/build-windows-desktop.test.mjs" "$ROOT/scripts/windows-release-candidate.test.mjs" "$ROOT/scripts/windows-release-inputs.test.mjs"

echo "DESKTOP-CHECK: OK"
