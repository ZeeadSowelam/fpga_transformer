#!/bin/sh
# Open the control design in the Vivado GUI so synthesis can be run and watched
# interactively. The project is regenerated from create_control_project.tcl
# unless it already exists, so the GUI never drifts from the batch build.
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
vivado="${VIVADO_BIN:-/tools/Xilinx/2025.2/Vivado/bin}/vivado"
project="$root/build/control/project/bitnet_control.xpr"

if [ "$1" = "--recreate" ] || [ ! -f "$project" ]; then
    mkdir -p "$root/build/logs"
    echo "Creating $project"
    "$vivado" -mode batch -nojournal -notrace \
        -log "$root/build/logs/create-control-project.log" \
        -source "$root/scripts/create_control_project.tcl"
fi

exec "$vivado" -mode gui "$project"
