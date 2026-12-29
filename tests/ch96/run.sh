#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Replace only the Cyclone V primitive wrapper with a clock/phase model.
sed '1,/^endmodule/d' rtl/ch96/gus_psram.sv > "$work/bridge.sv"
for retry in 0 1; do
    iverilog -g2012 -s tb_gus -Ptb_gus.RETRY=$retry -o "$work/gus" \
        tests/ch96/tb_gus.sv "$work/bridge.sv" \
        template/sys/psram/{psram,psram_cal3,psram_dps,sim/aps6404l_model}.sv
    vvp "$work/gus"
done
