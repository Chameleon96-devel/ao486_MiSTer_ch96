# C0 = 900 / 18 MHz at power-up and in the fastest mode. The FPU
# runs at C0/2 there. Its fastest full-speed setting is 900 / 22 MHz.
set ch96_fpu_period 24.444
source ao486.sdc

# The sample RAM has its own fixed PLL, independent of CPU speed changes.
# Only toggle handshakes with stable payloads cross between these domains.
set_clock_groups -asynchronous -group [get_clocks {*|pll_psram|altera_pll_i|*|divclk}]
# Capture phase is swept by psram_cal3. Pad register placement is checked post-fit.
set_false_path -from [get_clocks {*|pll_psram|altera_pll_i|*|counter[1].output_counter|divclk}]
set_multicycle_path -from [get_registers {*|emu:emu|reset*}] -setup 2
set_multicycle_path -from [get_registers {*|emu:emu|reset*}] -hold 1
