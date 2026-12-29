`timescale 1ns/1ps

// Test the real emu -> system -> L2 mapping. Drive only the bus masters.
// -i omits unrelated IP and vendor RAM primitives. No cache-hit data is used.
module tb_ddr;
    reg clk=0, reset=0, wr=0;
    reg [31:0] addr;
    wire [29:0] dword=addr[31:2];
    reg [5:0] bank;
    reg [19:0] start;
    reg [15:0] mgmt, data;
    always #10 clk=!clk;
    wire [28:0] ddr;
    wire [31:0] frame;
    wire we;
    emu dut(.DDRAM_BUSY(1'b0),.DDRAM_ADDR(ddr),.DDRAM_WE(we),.FB_BASE(frame));

    task check_write(input [31:0] a,input allowed,input [31:0] phys);
        begin
            @(negedge clk); addr=a; wr=1;
            @(negedge clk); wr=0;
            if(we!==allowed || (allowed && {ddr,3'b000}!==phys))
                $fatal(1,"guest %h -> %h, we=%b",a,{ddr,3'b000},we);
            if(ddr[28:21] >= 8'h1d || ddr[28:21] < 8'h10)
                $fatal(1,"outside core DDR window");
            @(negedge clk);
        end
    endtask
    integer i;
    initial begin
        force dut.clk_sys=clk;
        #1;
        for(i=0;i<16;i=i+1) begin
            if(dut.clk_rate[i] > 50000000) $fatal(1,"unsafe CPU mode");
            if(dut.speed_div[i][17:16]!==0 || dut.speed_div[i][15:8]!==dut.speed_div[i][7:0])
                $fatal(1,"unexpected PLL divider");
            if(dut.clk_rate[i] !== (900000000 + dut.speed_div[i][7:0]) / (2*dut.speed_div[i][7:0]))
                $fatal(1,"PLL rate mismatch at index %0d",i);
        end
        force dut.reset=reset;
        force dut.system.mem_address=dword;
        force dut.system.mem_read=0;
        force dut.system.mem_write=wr;
        force dut.system.vga_memmode=3'b101;
        force dut.system.video_wr_seg=bank;
        force dut.fb_en=1;
        force dut.vga_start_addr=start;
        force dut.mgmt_addr=mgmt;
        force dut.mgmt_dout=data;
        repeat(3) @(negedge clk); reset=1;
        repeat(5) @(negedge clk); reset=0;
        repeat(132) @(negedge clk);
        check_write(0,1,32'h10000000);
        check_write(32'h000ffff0,0,0);
        check_write(32'h0bfffffc,1,32'h1bfffff8);
        check_write(32'h0c000000,0,0);
        check_write(32'h0e800000,0,0);
        check_write(32'h0fbffffc,1,32'h1c3ffff8);
        check_write(32'h0fc00000,0,0);
        check_write(32'h10000000,0,0);
        check_write(32'hffffffff,0,0);
        for(i=0;i<64;i=i+1) begin
            bank=i; start=(i<<14)+2;
            check_write(32'h000a0008,1,32'h1c000008+(i<<16));
            if(frame!==32'h1c000008+(i<<16)) $fatal(1,"scanout %h",frame);
            check_write(32'h0f800008+(i<<16),1,frame);
        end
        mgmt=16'hf434; data=8'h80; #1;
        if(dut.system.rtc_data!==0) $fatal(1,"CMOS 34");
        mgmt=16'hf435; data=8'h0e; #1;
        if(dut.system.rtc_data!==11) $fatal(1,"192 MiB");
        data=0; #1;
        if(dut.system.rtc_data!==0) $fatal(1,"16 MiB");
        mgmt=16'hf420; data=8'hff; #1;
        if(dut.system.rtc_data!==255) $fatal(1,"unrelated CMOS");
        $display("PASS DDR limits, 64 SVGA banks, linear aperture, scanout and CMOS");
        $finish;
    end
endmodule
