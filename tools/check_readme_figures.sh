#!/usr/bin/env bash
#
# tools/check_readme_figures.sh — README paper-example figure parity gate.
#
# Regenerates the docs/figures/ paper-example gallery via
# build_paper_examples into a temp directory, then pixel-diffs every
# produced PNG against the committed file under docs/figures/.
#
# Errors if any figure has SUBSTANTIVE drift (mean |Δ| >= 0.5 in [0,255]
# space), differs by more than two pixels in size, or is missing in the
# regen output.
#
# CI does NOT run MATLAB. This script must be run locally before pushing
# changes that touch the README figure dependency set (see project
# CLAUDE.md "README figure parity" section).
#
# Usage:
#   tools/check_readme_figures.sh
#   tools/check_readme_figures.sh --matlab-path /Applications/MATLAB_R2024b.app
#   MATLAB_BIN=/Applications/MATLAB_R2024b.app/bin/matlab tools/check_readme_figures.sh
#
# Exit codes:
#   0  no SUBSTANTIVE drift (figures match current code output)
#   1  SUBSTANTIVE drift detected, or MATLAB errored
#   2  MATLAB binary not found / configuration problem

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=tools/resolve_latest_matlab.sh
source "$SCRIPT_DIR/resolve_latest_matlab.sh"
if [[ -z "${MATLAB_BIN:-}" ]]; then
    MATLAB_BIN="$(resolve_latest_matlab_bin)" || MATLAB_BIN="/Applications/MATLAB_R2026a.app/bin/matlab"
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        --matlab-path)
            MATLAB_BIN="$2/bin/matlab"
            shift 2
            ;;
        -h|--help)
            grep '^#' "$0" | head -25
            exit 0
            ;;
        *)
            echo "Unknown argument: $1" >&2
            exit 2
            ;;
    esac
done

if [[ ! -x "$MATLAB_BIN" ]]; then
    echo "ERROR: MATLAB binary not found at $MATLAB_BIN" >&2
    echo "Override with --matlab-path /Applications/MATLAB_R2024b.app or MATLAB_BIN=..." >&2
    exit 2
fi

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO_ROOT"

echo "Checking nSTAT README figure parity from $REPO_ROOT"
echo "MATLAB: $MATLAB_BIN"
echo "(this regenerates ~27 PNGs; allow ~5-10 minutes)"
echo

MATLAB_CMD="addpath(genpath(pwd)); report = check_readme_figures('FailOnDrift', true);"

# -nodisplay: eight figures change in size or layout with the display that
# MATLAB finds, so the same code could fail this check on another day. The
# committed gallery is drawn without a display too.
#
# The report decides, because the exit code cannot be trusted here. After a
# figure has been saved with -nodisplay, R2026a on macOS returns 0 even after
# an error or exit(1), so a failed check counted as passed.
LOG="$(mktemp)"
trap 'rm -f "$LOG"' EXIT
"$MATLAB_BIN" -nodisplay -batch "$MATLAB_CMD" 2>&1 | tee "$LOG"
if ! grep -Eq '^ *PASSED +: true' "$LOG"; then
    echo "FAIL: the paper figures do not match docs/figures (see the report above)." >&2
    exit 1
fi
