# The board SDC supplies clocks, audio clock groups and reset hierarchy.
if {![info exists ch96_fpu_period]} {
    derive_pll_clocks
    derive_clock_uncertainty
    set fpu_period 21.111
} else {
    set fpu_period $ch96_fpu_period
}

set clk_sys   {*|pll|pll_inst|altera_pll_i|*[0].*|divclk}
set clk_uart1 {*|pll|pll_inst|altera_pll_i|*[1].*|divclk}
set clk_mpu   {*|pll|pll_inst|altera_pll_i|*[2].*|divclk}
set clk_audio {pll_audio|pll_audio_inst|altera_pll_i|*[0].*|divclk}
set clk_vga   {*|pll|pll_inst|altera_pll_i|*[4].*|divclk}
set clk_uart2 {*|pll|pll_inst|altera_pll_i|*[5].*|divclk}

set_false_path -from [get_clocks $clk_sys]   -to [get_clocks $clk_vga]
set_false_path -from [get_clocks $clk_vga]   -to [get_clocks $clk_sys]

if {![info exists ch96_fpu_period]} {
    set_false_path -from [get_clocks $clk_audio] -to [get_clocks $clk_sys]
    set_false_path -from [get_clocks $clk_sys]   -to [get_clocks $clk_audio]
}

set_false_path -from [get_clocks $clk_sys]   -to [get_clocks $clk_uart1]
set_false_path -from [get_clocks $clk_uart1] -to [get_clocks $clk_sys]
set_false_path -from [get_clocks $clk_sys]   -to [get_clocks $clk_uart2]
set_false_path -from [get_clocks $clk_uart2] -to [get_clocks $clk_sys]

set_false_path -from [get_clocks $clk_sys]   -to [get_clocks $clk_mpu]
set_false_path -from [get_clocks $clk_mpu]   -to [get_clocks $clk_sys]

if {![info exists ch96_fpu_period]} {
    set_multicycle_path -from {emu:emu|reset*} -setup 2
    set_multicycle_path -from {emu:emu|reset*} -hold 1
}

# 80487 clock (rtl/ao486/fpu_clk_div.v - a fixed policy of ao486.sv: every CPU clock
# above 47 MHz runs the FPU on clk / 2).  The FPU clock is the core clock through a
# Cyclone V clock control block (the clock-enable cell) on its own global spine, so it
# is the same clock (divide_by 1) with its own insertion delay; in the half-clock mode
# the FPU registers update on every second core edge only.
#
# The CPU <-> FPU interface is the handshake of rtl/ao486/fpu_link.v: the command
# request and the auxiliary write request are registered on the FPU clock first
# (cmd_req_s, aux_req_s) and the CPU holds request and payload until the FPU answers
# (busy / aux_ack).  Therefore
#  * a path between two registers of the FPU domain - the 80487 and the fpu_link.v
#    registers, whether launched by fpu_clk (aux_committed) or by the core clock
#    (cmd_req_s, aux_req_s) - has two core cycles in the half-clock mode and one
#    47.4 MHz cycle on the full clock;
#  * the CPU -> FPU payload paths (fop, operand, ip, dp; aux addr / data) have two
#    core cycles as well: the payload is presented a core cycle before the request and
#    is taken at the earliest two FPU edges later;
#  * the only single-cycle CPU -> FPU paths are the two handshake capture registers
#    cmd_req_s / aux_req_s - a plain register-to-register route;
#  * every FPU -> CPU path is single-cycle: the CPU may sample busy, done, result,
#    the status words, aux_ack and the auxiliary read port at the next core edge.
# These constraints are written for the maximum clock (90 MHz); the other CPU clock
# menu settings (56, 30, 15 MHz) are lower and covered by it.  One mode is different:
# the "47MHz" setting runs the FPU on the FULL clock, where the same paths have one
# 47.4 MHz cycle (21.111 ns).  The fit has to carry both modes, so the two-cycle
# groups also get set_max_delay 21.111 (it has priority over the multicycle exception
# and is the stricter requirement: 21.1 ns against 22.2 ns).  50 MHz on the full clock
# is 0.25..0.75 ns short inside the core - hence 47 MHz.
#
# The generated clock MUST exist.  Without it the FPU domain is unconstrained and the
# fitter routes 5800 registers and every CPU <-> FPU path with no requirement at all -
# the state of the 2026-12-28 build.  Its pattern was right all along: the pins ARE
# ...fpu_clk_div_inst|clkena_inst|outclk and |inclk.  But they belong to the clock control
# block, and TimeQuest's get_pins does not return clock-network pins - get_nodes does -,
# so get_pins matched nothing, -nowarn hid the empty collection and the size guard
# skipped create_generated_clock silently.  A missing net or node stops the build now.
set fpu_clk_net [get_nets -nowarn {*fpu_clk_div_inst|fpu_clk}]
set fpu_src_pin [get_nodes -nowarn {*fpu_clk_div_inst|clkena_inst|inclk}]
set fpu_out_pin [get_nodes -nowarn {*fpu_clk_div_inst|clkena_inst|outclk}]
if { [get_collection_size $fpu_clk_net] == 0 || [get_collection_size $fpu_src_pin] == 0 || [get_collection_size $fpu_out_pin] == 0 } {
    post_message -type error "ao486.sdc: 80487 clock not found (net *fpu_clk_div_inst|fpu_clk: [get_collection_size $fpu_clk_net], node *fpu_clk_div_inst|clkena_inst|inclk: [get_collection_size $fpu_src_pin], node *fpu_clk_div_inst|clkena_inst|outclk: [get_collection_size $fpu_out_pin]) - the FPU domain would be unconstrained (rtl/ao486/fpu_clk_div.v)"
} else {
    create_generated_clock -name fpu_clk -divide_by 1 -source $fpu_src_pin $fpu_out_pin
}
# The registers of the domain.  Every collection is a hard error when missing: a
# pattern that matches nothing would leave paths unconstrained - or, for the
# handshake registers, analysed single-cycle when they physically have two cycles.
# TimeQuest does not accept a Tcl list of collections for -from / -to (it ignores the
# exception: "Argument <from> is not an object ID"), so several patterns go into ONE
# get_registers, and every collection is rebuilt from the same patterns.
#  * the 80487            rtl/ao486/fpu/ (*fpu80487_inst|*)
#  * fpu_link state       fpu_link.v registers LAUNCHED by fpu_clk (aux_committed): the
#                         auxiliary write strobe aux_wr and, through it, the stack file
#                         write enables - two-cycle paths like any FPU-internal one
#  * fpu_link capture     fpu_link.v registers launched by the CORE clock (cmd_req_s,
#                         aux_req_s): the only single-cycle CPU -> FPU paths
#  * fpu_domain           everything clocked by fpu_clk: the 80487 and all of fpu_link.v
#  * fpu_payload          fpu_domain minus the capture registers: the fpu_clk registers
#                         whose inputs come from core-clock registers with two core
#                         cycles (command payload, auxiliary write queue)
set fpu_pat_core    {*fpu80487_inst|*}
set fpu_pat_state   {*fpu_link_inst|aux_committed*}
set fpu_pat_capture [list {*fpu_link_inst|cmd_req_s*} {*fpu_link_inst|aux_req_s*}]
set fpu_pat_domain  [list $fpu_pat_core {*fpu_link_inst|*}]
set fpu_pat_payload [list $fpu_pat_core $fpu_pat_state]
set fpu_core_regs    [get_registers -nowarn $fpu_pat_core]
set fpu_link_state   [get_registers -nowarn $fpu_pat_state]
set fpu_link_capture [get_registers -nowarn $fpu_pat_capture]
set fpu_link_all     [get_registers -nowarn {*fpu_link_inst|*}]
set fpu_domain       [get_registers -nowarn $fpu_pat_domain]
set fpu_payload      [get_registers -nowarn $fpu_pat_payload]
foreach {fpu_coll fpu_what} [list $fpu_core_regs    "the 80487 ($fpu_pat_core)" \
                                  $fpu_link_state   "fpu_link.v aux_committed ($fpu_pat_state)" \
                                  $fpu_link_capture "the fpu_link.v capture registers ([join $fpu_pat_capture { }])" \
                                  $fpu_domain       "the fpu_clk domain ([join $fpu_pat_domain { }])" \
                                  $fpu_payload      "the FPU payload registers ([join $fpu_pat_payload { }])"] {
    if { [get_collection_size $fpu_coll] == 0 } {
        post_message -type error "ao486.sdc: no registers matched $fpu_what - the FPU domain would be unconstrained or over-constrained"
    }
}
# a register added to fpu_link.v must be classified above (launched by fpu_clk: state;
# launched by clk: capture) - an unclassified one would be timed single-cycle at 90 MHz
set fpu_link_unclassified [expr { [get_collection_size $fpu_link_all] - [get_collection_size $fpu_link_state] - [get_collection_size $fpu_link_capture] }]
if { $fpu_link_unclassified != 0 } {
    post_message -type error "ao486.sdc: $fpu_link_unclassified fpu_link.v register(s) are neither aux_committed (fpu_clk-launched) nor cmd_req_s / aux_req_s (clk-launched) - classify them in ao486.sdc"
}
if { [get_collection_size $fpu_domain] != [expr { [get_collection_size $fpu_core_regs] + [get_collection_size $fpu_link_all] }] } {
    post_message -type error "ao486.sdc: the fpu_clk domain collection does not consist of the 80487 and fpu_link.v registers exactly - a pattern matches something else"
}
if { [get_collection_size $fpu_domain] > 0 } {
    # FPU domain -> FPU domain: two core cycles on the half clock, one 47.4 MHz cycle on
    # the full clock (FPU-internal, fpu_link state -> 80487, 80487 -> fpu_link state,
    # cmd_req_s -> the 80487's accept logic)
    set_multicycle_path -setup 2 -from $fpu_domain -to $fpu_domain
    set_multicycle_path -hold  1 -from $fpu_domain -to $fpu_domain
    set_max_delay $fpu_period -from $fpu_domain -to $fpu_domain
    # CPU -> FPU payload (command, auxiliary write queue): the same two relationships
    set_multicycle_path -setup 2 -from [get_clocks $clk_sys] -to $fpu_payload
    set_multicycle_path -hold  1 -from [get_clocks $clk_sys] -to $fpu_payload
    set_max_delay $fpu_period -from [get_clocks $clk_sys] -to $fpu_payload
}
# The capture registers of fpu_link.v are the exception: single-cycle CPU -> FPU (the
# request is taken at the first FPU edge, which can be the next core edge).  Explicit,
# although it is the default: the capture registers are deliberately not in the
# two-cycle / 21.111 ns groups above.
if { [get_collection_size $fpu_link_capture] > 0 } {
    set_multicycle_path -setup 1 -from [get_clocks $clk_sys] -to $fpu_link_capture
    set_multicycle_path -hold  0 -from [get_clocks $clk_sys] -to $fpu_link_capture
}
# FPU -> CPU paths have no exception: the CPU may sample busy, done, result, the status
# words, aux_ack and the auxiliary read port at the next core edge (single-cycle).
# fpu_clk_div.v: `en` is clocked by the core clock; its input `half` is the CLK_50M
# register fpu_half_fast of ao486.sv - quasi-static (a clock change reconfigures the
# PLL and resets the core).  The transfer is already cut by the clock groups of
# sys_top.sdc; explicit here so that it does not depend on them.  The enable route
# en -> clkena_inst|ena is not a timing path (the clock control block samples ena on
# the falling edge of inclk with its own register, fpu_clk_div.v).
set fpu_en_reg [get_registers -nowarn {*fpu_clk_div_inst|en}]
if { [get_collection_size $fpu_en_reg] == 0 } {
    post_message -type error "ao486.sdc: the 80487 clock divider register *fpu_clk_div_inst|en was not found"
} else {
    set_false_path -to $fpu_en_reg
}
# The FPU enable is the OSD setting "80487 FPU" (status[61] of hps_io, CLK_50M domain):
# it changes with a reset only (the FPU state at the last reset decides) and fans out to
# every write enable of the register files, which is not a timed data path.  The
# transfer is cut by the clock groups as well; the old form of this constraint named a
# hierarchy pin (*fpu80487_inst|fpu_enable) that does not exist in the fitted netlist
# and was silently ignored.
set fpu_enable_src [get_registers -nowarn {*hps_io:hps_io|status[61]*}]
if { [get_collection_size $fpu_enable_src] == 0 } {
    post_message -type warning "ao486.sdc: the OSD register of the FPU enable (*hps_io:hps_io|status[61]*) was not found - its false path relies on the clock groups of sys_top.sdc"
} else {
    set_false_path -from $fpu_enable_src
}
