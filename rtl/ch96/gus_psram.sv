// Fixed 125 MHz QPI clock independent from the ao486 clock.
// VCO = 50 MHz x 20. C0 and C1 divide by 8. C1 starts 1.25 ns late.
module ch96_psram_pll (
    input refclk, phase_en, updn,
    input [4:0] cntsel,
    output clk, clk_cap, locked, phase_done
);
    altera_pll #(
        .fractional_vco_multiplier("false"), .reference_clock_frequency("50.0 MHz"),
        .operation_mode("direct"), .number_of_clocks(2),
        .output_clock_frequency0("125 MHz"), .phase_shift0("0 ps"), .duty_cycle0(50),
        .output_clock_frequency1("125 MHz"), .phase_shift1("1250 ps"), .duty_cycle1(50),
        .pll_type("Cyclone V"), .pll_subtype("DPS"),
        .m_cnt_hi_div(10), .m_cnt_lo_div(10),
        .n_cnt_hi_div(256), .n_cnt_lo_div(256), .n_cnt_bypass_en("true"),
        .c_cnt_hi_div0(4), .c_cnt_lo_div0(4),
        .c_cnt_hi_div1(4), .c_cnt_lo_div1(4),
        .c_cnt_prst1(2), .c_cnt_ph_mux_prst1(2),
        .pll_vco_div(1), .pll_cp_current(30), .pll_bwctrl(2000),
        .pll_output_clk_frequency("1000.000000 MHz"), .pll_fractional_division("0"),
        .mimic_fbclk_type("gclk"), .pll_fbclk_mux_2("m_cnt"), .pll_slf_rst("true")
    ) altera_pll_i (
        .rst(1'b0), .refclk(refclk), .outclk({clk_cap,clk}), .locked(locked),
        .scanclk(refclk), .cntsel(cntsel), .phase_en(phase_en), .updn(updn),
        .phase_done(phase_done), .fboutclk(), .fbclk(1'b0)
    );
endmodule

// GF1 byte addresses. The upper and lower byte of each aligned word are
// independent chips so DMA and 16-bit voices cost one QPI transaction.
module gus_psram (
    input clk_sys, scanclk, reset,
    input access, we, word_access,
    input [19:0] addr,
    input [15:0] din,
    output [15:0] dout,
    output available, busy,
    output PSRAM_SCLK, PSRAM2_SCLK, PSRAM_CE_N, PSRAM2_CE_N,
    output [3:0] PSRAM_SIO_OUT, PSRAM_SIO_OE, PSRAM2_SIO_OUT, PSRAM2_SIO_OE,
    input [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN
);
    wire clk, clk_cap, pll_locked, phase_done, phase_en, updn;
    wire [4:0] cntsel;
    ch96_psram_pll pll_psram (
        .refclk(scanclk), .clk(clk), .clk_cap(clk_cap), .locked(pll_locked),
        .phase_en(phase_en), .updn(updn), .cntsel(cntsel), .phase_done(phase_done)
    );
    assign PSRAM_SCLK = clk;
    assign PSRAM2_SCLK = clk;

    wire calibrated;
    wire cal_done, cal_fail;
    reg [3:0] power = 0;
    always @(posedge clk or negedge pll_locked)
        if (!pll_locked) power <= 0;
        else if (cal_done && cal_fail) power <= 0;
        else power <= {power[2:0],1'b1};
    wire phy_reset_n = power[3];
    assign calibrated = phy_reset_n && cal_done && !cal_fail;

    wire ready1, ready2, crd1, crd2, cwe1, cwe2;
    wire [15:0] dout1, dout2, cdin;
    wire [22:0] caddr;
    wire [1:0] cwtbt;
    wire [2:0] cap_c;
    wire step_req, step_up, step_done, step_err;
    reg clk_det;
    always @(posedge clk_cap) clk_det <= clk;

    // Calibrate above the GF1 sample area, including after a warm reload.
    psram_cal3 #(.BASE_ADDR(23'h7ff000), .S(32)) cal (
        .clk(clk), .rst_n(phy_reset_n), .recal(1'b0),
        .ready1(ready1), .dout1(dout1), .rd1(crd1), .we1(cwe1),
        .ready2(ready2), .dout2(dout2), .rd2(crd2), .we2(cwe2),
        .addr(caddr), .wtbt(cwtbt), .din(cdin), .cap_c(cap_c),
        .dps_req_tgl(step_req), .dps_req_up(step_up),
        .dps_done_tgl(step_done), .dps_err(step_err),
        .clk_det(clk_det), .done(cal_done), .fail(cal_fail)
    );
    psram_dps #(.CNTSEL(5'd1)) dps (
        .scanclk(scanclk), .rst_n(phy_reset_n),
        .req_tgl(step_req), .req_up(step_up), .done_tgl(step_done),
        .err(step_err), .phase_en(phase_en), .updn(updn),
        .cntsel(cntsel), .phase_done(phase_done)
    );

    // One outstanding access. The GF1 strobe lasts several sys clocks.
    // Hold each payload until the opposite domain acknowledges its toggle.
    // A PC reset drains any accepted cycle without reinitializing the RAM.
    reg req = 0, ack = 0, last_access = 0;
    reg [1:0] cal_sync = 0, ack_sync = 0, req_sync = 0;
    reg [18:0] saved_addr;
    reg [15:0] saved_data, result, result_sys;
    reg [1:0] lanes;
    reg write_req;
    assign available = cal_sync[1];
    assign busy = req != ack_sync[1];
    assign dout = result_sys;
    always @(posedge clk_sys) begin
        cal_sync <= {cal_sync[0], calibrated};
        ack_sync <= {ack_sync[0], ack};
        result_sys <= result;
        last_access <= access;
        if (!available) req <= 0;
        else if (!reset && access && !last_access && !busy) begin
            req <= ~req;
            saved_addr <= addr[19:1];
            saved_data <= din;
            lanes <= word_access ? 2'b11 : (addr[0] ? 2'b10 : 2'b01);
            write_req <= we;
        end
    end

    wire ready, qvalid;
    wire [15:0] q;
    reg reading = 0;
    wire issue = calibrated && ready && !reading && (req_sync[1] != ack);
    always @(posedge clk) begin
        req_sync <= {req_sync[0], req};
        if (!calibrated) begin
            ack <= 0;
            reading <= 0;
            req_sync <= 0;
        end else if (issue) begin
            // The PHY latches write data on issue and blocks the next
            // command until the write and CE# recovery are complete.
            if (write_req) ack <= req_sync[1];
            else reading <= 1;
        end else if (reading && qvalid) begin
            result <= q;
            ack <= req_sync[1];
            reading <= 0;
        end
    end


    // The pair helper defaults to launching on the sampling edge. Use
    // individual PHYs with falling-edge launch to meet the APS6404L hold
    // time. Both chips perform byte reads together, even for an 8-bit voice.
    reg both_q = 0;
    always @(posedge clk) both_q <= ready1 && ready2;
    assign ready = ready1 && ready2 && both_q; // CE# high >= 3 clocks
    wire valid_hi, valid_lo;
    assign qvalid = valid_hi && valid_lo;
    wire [22:0] chip_addr = calibrated ? {4'd0,saved_addr} : caddr;
    wire [1:0] chip_size = calibrated ? 2'b00 : cwtbt;

    psram #(.LEAN(1), .NEG_LAUNCH(1)) psram1 (
        .clk(clk), .reset(!phy_reset_n), .init(!pll_locked),
        .clk_cap(clk_cap), .cap_sel(cap_c), .ready(ready1),
        .ce_n(PSRAM_CE_N), .sio_out(PSRAM_SIO_OUT),
        .sio_oe(PSRAM_SIO_OE), .sio_in(PSRAM_SIO_IN),
        .addr(chip_addr), .wtbt(chip_size), .rd4(1'b0),
        .rd(calibrated ? issue && !write_req : crd1),
        .we(calibrated ? issue && write_req && lanes[1] : cwe1),
        .din(calibrated ? {8'd0,saved_data[15:8]} : cdin), .dout(dout1),
        .qvalid(valid_hi), .qbyte(q[15:8])
    );

    psram #(.LEAN(1), .NEG_LAUNCH(1)) psram2 (
        .clk(clk), .reset(!phy_reset_n), .init(!pll_locked),
        .clk_cap(clk_cap), .cap_sel(cap_c), .ready(ready2),
        .ce_n(PSRAM2_CE_N), .sio_out(PSRAM2_SIO_OUT),
        .sio_oe(PSRAM2_SIO_OE), .sio_in(PSRAM2_SIO_IN),
        .addr(chip_addr), .wtbt(chip_size), .rd4(1'b0),
        .rd(calibrated ? issue && !write_req : crd2),
        .we(calibrated ? issue && write_req && lanes[0] : cwe2),
        .din(calibrated ? {8'd0,saved_data[7:0]} : cdin), .dout(dout2),
        .qvalid(valid_lo), .qbyte(q[7:0])
    );
endmodule
