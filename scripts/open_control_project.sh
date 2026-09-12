#!/bin/sh
# Default: open the completed project corresponding to the delivered firmware.
# --working/--recreate operate on the separate development project.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
vivado="${VIVADO_BIN:-/tools/Xilinx/2025.2/Vivado/bin}/vivado"
mode=${1:---deployed}
case "$mode" in
    --deployed)
        frozen="$root/.cache/weighted-v-four-worktree"
        project="$frozen/build/control/project/bitnet_control.xpr"
        [ -f "$project" ] || {
            echo 'Completed deployed project is absent; see docs/vivado-handoff.md for rebuilding.' >&2
            exit 1
        }
        PYTHONPATH="$root" "$root/.venv/bin/python" - "$root" "$frozen" <<'PY'
import sys
from pathlib import Path
from tools.control_build import sources, verify
root, frozen = map(Path, sys.argv[1:])
receipt = verify(frozen)
if receipt['sources'] != sources(root):
    raise SystemExit('Working hardware sources differ from the deployed build; review before opening.')
print('Verified completed deployed build and matching working hardware sources.')
PY
        ;;
    --working|--recreate)
        project="$root/build/control/project/bitnet_control.xpr"
        if [ "$mode" = --recreate ] || [ ! -f "$project" ]; then
            mkdir -p "$root/build/logs"
            "$vivado" -mode batch -nojournal -notrace \
                -log "$root/build/logs/create-control-project.log" \
                -source "$root/scripts/create_control_project.tcl"
        fi
        ;;
    --help|-h)
        echo 'Usage: scripts/open_control_project.sh [--deployed|--working|--recreate]'
        echo 'Default: verified completed deployed project. --recreate regenerates only the development project.'
        exit 0
        ;;
    *) echo "Unknown option: $mode" >&2; exit 2 ;;
esac
exec "$vivado" -mode gui "$project"
