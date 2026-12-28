// ============================================================================
// fpu_clk_div.v - the 80487 clock divider (Cyclone V port of the ao486 core)
//
// The microcoded 80487 does not close timing at the 90 MHz core clock on
// Cyclone V (Quartus: 47.4 MHz on the full clock inside the core).  For every
// CPU clock above 47 MHz (ao486.sv: 56, 90, 100 MHz - a fixed policy, no OSD
// option) the FPU gets every second core clock edge:
//
//   fpu_clk = clk        (half = 0)     the 15 / 30 / 47 MHz CPU clocks
//   fpu_clk = clk / 2    (half = 1)     the 56 / 90 / 100 MHz CPU clocks
//
// fpu_clk is the only clock of the 80487.  Both clocks are in phase - every
// FPU clock edge is a core clock edge - so the CPU <-> FPU interface needs no
// synchroniser.  It must not depend on WHICH core edge the FPU clocks on,
// either: `en` toggles freely and the phase of the divided clock is not
// defined and not used.  The interface is a request / acknowledge handshake
// (fpu_link.v) that works for both ratios with the same logic, and nothing
// outside this module uses `en`.
//
// Quartus (ALTERA_RESERVED_QUARTUS) - a Cyclone V clock control block
// (cyclonev_clkena, the ALTCLKCTRL atom): the FPU clock is the core clock
// through one more control block, on its own global spine; no logic in the
// clock path.  The enable:
//   * `en` is an ordinary RISING-edge register of clk (full clock: constant 1;
//     half clock: toggles every core cycle).  It changes right after the
//     rising edge.
//   * The block registers `ena` itself on the FALLING edge of inclk
//     (ena_register_mode "FALLING EDGE" - the ALTCLKCTRL default).  The
//     enable therefore only ever changes while the clock is low: the divided
//     clock is glitch-free by construction, whatever the route of `en`.
//   * The route `en -> ena` is not a timing path (TimeQuest cannot constrain
//     it: the fitter reports "nothing to report" for it).  A route shorter
//     than half a clock period (5.5 ns at 90 MHz, 5.0 ns at 100 MHz) gives
//     the enable of cycle n to the clock cycle n + 1; a longer one gives it
//     to cycle n + 2 - the divided clock is then only shifted by one core
//     cycle, which nothing uses.  The former design - a falling-edge `en`
//     and an unregistered `ena` (mode "none") - gated the clock
//     asynchronously: a route longer than the low phase would have cut a
//     clock pulse (2026-12-28, timing constraints validation).
//   * ena_register_power_up HIGH: the clock is enabled from power-up, as `en`
//     is 1 during reset (the FPU resets synchronously and must keep clocking).
// Generic branch (simulation, Vivado) - `en` changes on the FALLING edge of
// clk and the gate `clk & en` is glitch-free because `en` changes while clk is
// low.  Both branches produce the same divided clock: the core edge at which
// the FPU clocks is the same for a short `en -> ena` route.  Vivado keeps the
// gate as a gated global clock.
//
// ao486.sdc declares fpu_clk as generated from the core clock (divide_by 1)
// and gives the FPU-internal paths and the CPU -> FPU payload paths two core
// cycles (multicycle 2 / hold 1) plus the one-cycle requirement of the 47 MHz
// full-clock mode (set_max_delay 21.111); the only single-cycle CPU -> FPU
// paths are the two handshake registers of fpu_link.v.
// validation/fpu/tools/synth/quartus/check_fpu_constraints.tcl verifies every
// one of those constraints on a fitted database.
//
// `half` is quasi-static: ao486.sv derives it from the same speed register
// that reconfigures the PLL (CLK_50M domain), and the core is reset across a
// reconfiguration - a false path into `en` (ao486.sdc).  During reset en is 1:
// the FPU resets synchronously and must keep clocking.
// ============================================================================
`timescale 1ns/1ps

module fpu_clk_div (
    input  wire clk,          // core clock
    input  wire rst_n,        // core reset
    input  wire half,         // 1: FPU on clk / 2, 0: FPU on clk
    output wire fpu_clk       // the FPU clock
);

`ifdef ALTERA_RESERVED_QUARTUS
    // 1 on the full clock; toggles every core cycle on the half clock.  A plain
    // rising-edge register: the clock control block samples it on the falling
    // edge (see the header).
    reg en;

    always @(posedge clk) begin
        if (rst_n == 1'b0)      en <= 1'b1;
        else if (half == 1'b0)  en <= 1'b1;
        else                    en <= ~en;
    end

    // Cyclone V clock control block with its own enable register (falling-edge
    // sampling): the FPU clock is the core clock through one more control block.
    cyclonev_clkena #(
        .clock_type          ("GLOBAL CLOCK"),   // a global clock network
        .ena_register_mode   ("FALLING EDGE"),   // the block registers ena on the falling edge of inclk
        .ena_register_power_up("HIGH"),          // enabled from power-up
        .lpm_type            ("cyclonev_clkena")
    ) clkena_inst(
        .inclk  (clk),
        .ena    (en),
        .outclk (fpu_clk)
    );
`else
    // Generic RTL (simulation, Vivado): en changes while clk is low.
    reg en;

    always @(negedge clk) begin
        if (rst_n == 1'b0)      en <= 1'b1;
        else if (half == 1'b0)  en <= 1'b1;
        else                    en <= ~en;
    end

    assign fpu_clk = clk & en;
`endif

endmodule
