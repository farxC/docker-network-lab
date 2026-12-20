#!/bin/sh

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

cleanup() {
  "$ROOT_DIR/scripts/cleanup.sh" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

"$ROOT_DIR/scripts/setup.sh"
"$ROOT_DIR/scripts/verify.sh"
