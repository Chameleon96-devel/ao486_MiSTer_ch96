`timescale 1ns/1ps

// Model the independent DPS PLL. Each phase step is 1/8 VCO cycle.
module ch96_psram_pll(input refclk, phase_en, updn, input [4:0] cntsel,
    output reg clk=0, clk_cap=0, locked=0, output phase_done);
    real phase=1.25;
    initial #100 locked=1;
    always #4 clk = !clk;
    assign phase_done = !phase_en;
    always @(posedge phase_en) begin
        if (cntsel !== 1) $fatal(1,"wrong DPS counter");
        phase=phase+(updn ? 0.125 : -0.125);
    end
    always @(clk) clk_cap <= #(phase) clk;
endmodule

module tb_gus #(parameter RETRY=0);
    reg clk_sys=0, scanclk=0, reset=1;
    real half_period=10.000;
    always #(half_period) clk_sys = !clk_sys;
    always #10 scanclk = !scanclk;
    wire PSRAM_SCLK, PSRAM2_SCLK;
    wire PSRAM_CE_N, PSRAM2_CE_N;
    tri0 [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN;
    wire [3:0] PSRAM_SIO_OUT, PSRAM2_SIO_OUT;
    wire [3:0] PSRAM_SIO_OE, PSRAM2_SIO_OE;
    for (genvar i=0; i<4; i=i+1) begin
        assign PSRAM_SIO_IN[i] = PSRAM_SIO_OE[i] ? PSRAM_SIO_OUT[i] : 1'bz;
        assign PSRAM2_SIO_IN[i] = PSRAM2_SIO_OE[i] ? PSRAM2_SIO_OUT[i] : 1'bz;
    end
    // Use the model's high impedance idle level with the board pull-downs
    // modelled by tri0, so a command can override them as soon as CE falls.
    aps6404l_model #(.IDLE_NS(4'bzzzz),.TACLK_NS(2.0),.MISS_35(RETRY)) chip1 (
        .sclk(PSRAM_SCLK), .ce_n(PSRAM_CE_N), .sio(PSRAM_SIO_IN));
    aps6404l_model #(.IDLE_NS(4'bzzzz),.TACLK_NS(5.5),.START_QPI(1)) chip2 (
        .sclk(PSRAM2_SCLK), .ce_n(PSRAM2_CE_N), .sio(PSRAM2_SIO_IN));
    wire available, busy;
    wire [15:0] dout;
    reg access=0, we=0, word_access=0;
    reg [19:0] addr;
    reg [15:0] din;

    reg run_io=0;
    wire ga, gw, gwide, done;
    wire [19:0] gaddr;
    wire [15:0] gdata;
    gf1_driver #(.RATE(RETRY ? 40909091 : 50000000)) card(.clk(clk_sys), .start(run_io), .available(available),
        .busy(busy), .q(dout), .access(ga), .we(gw), .wide(gwide),
        .addr(gaddr), .din(gdata), .done(done));
    gus_psram dut(.access(run_io ? ga : access), .we(run_io ? gw : we),
        .word_access(run_io ? gwide : word_access), .addr(run_io ? gaddr : addr),
        .din(run_io ? gdata : din), .*);
    defparam dut.cal.N_WORDS=4;
    defparam dut.cal.PASSES=1;
    integer issued=0;
    always @(posedge PSRAM_SCLK) if (dut.issue) issued <= issued+1;
    task automatic xfer(input [19:0] a, input wr, input wide, input [15:0] d);
        integer old;
        begin
            @(negedge clk_sys);
            old=issued;
            access=1; addr=a; we=wr; word_access=wide; din=d;
            @(negedge clk_sys);
            if (!busy) $fatal(1,"missed request");
            addr=~a; din=~d; we=!wr;
            repeat(2) @(negedge clk_sys);
            access=0;
            while(busy) @(negedge clk_sys);
            if(issued!=old+1) $fatal(1,"wrong request count");
            if (!wr && dout!==d) $fatal(1,"%h got %h expected %h",a,dout,d);
        end
    endtask
    integer i;
    initial begin
        wait(available);
        if(chip1.miss35!=RETRY || !chip1.n_qpien || !chip2.n_qpien)
            $fatal(1,"chip init");
        repeat(5) @(negedge clk_sys);
        reset=0;
        xfer(0,1,1,16'habcd);
        xfer(1,1,0,16'h4242);
        xfer(0,0,1,16'h42cd);
        xfer(0,1,0,16'h3333);
        xfer(1,0,0,16'h4233);
        xfer(20'hffffe,1,1,16'h1234);
        xfer(20'hfffff,1,0,16'h5555);
        xfer(20'hffffe,0,1,16'h5534);
        xfer(0,0,1,16'h4233);
        for(i=0;i<128;i=i+1) xfer(i*20'h2002,1,1,i^16'hc5fa);
        half_period=12.222;
        for(i=0;i<128;i=i+1) xfer(i*20'h2002,0,1,i^16'hc5fa);
        half_period=16.667;
        fork
            xfer(0,0,1,16'hc5fa);
            begin wait(busy); reset=1; repeat(12) @(negedge clk_sys); reset=0; end
        join
        half_period=33.333;
        xfer(0,0,1,16'hc5fa);
        $display("PASS %0d bridge transfers, retry=%0d, tap=%0d",issued,RETRY,dut.cap_c);
        half_period=RETRY ? 12.222 : 10.000;
        run_io=1;
        wait(done);
        if(chip1.tsp_fails || chip2.tsp_fails || chip1.thd_fails || chip2.thd_fails)
            $fatal(1,"pad timing");
        $finish;
    end
    initial #20000000 $fatal(1,"timeout");
endmodule
