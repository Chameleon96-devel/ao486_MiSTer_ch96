#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
# Replace only the Cyclone V primitive wrapper with a clock/phase model.
sed '1,/^endmodule/d' rtl/ch96/gus_psram.sv > "$work/bridge.sv"
for retry in 0 1; do
    iverilog -g2012 -DMISTER_CHAMELEON96 -s tb_gus -Ptb_gus.RETRY=$retry -o "$work/gus" \
        tests/ch96/{tb_gus,gf1_driver}.sv rtl/soc/gus/{gf1,gus}.v "$work/bridge.sv" \
        template/sys/psram/{psram,psram_cal3,psram_dps,sim/aps6404l_model}.sv
    vvp "$work/gus"
done
printf '\x60define BUILD_DATE "000000"\n' > "$work/build_id.v"
iverilog -g2012 -i -DMISTER_CHAMELEON96 -DMISTER_FB -DMISTER_FB_PALETTE \
    -I"$work" -s tb_ddr -o "$work/ddr" tests/ch96/tb_ddr.sv \
    ao486.sv rtl/system.v rtl/cache/l2_cache.v
vvp "$work/ddr"
