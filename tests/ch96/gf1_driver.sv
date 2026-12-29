`timescale 1ns/1ps
// Simulation model of rtl/common/bram.vhd's single-port voice RAM.
module spram #(parameter AW=5,DW=128)(input clock, input [AW-1:0] address, input [DW-1:0] data,
    input wren, output reg [DW-1:0] q);
    reg [DW-1:0] mem[0:(1<<AW)-1];
    integer i;
    initial for (i=0;i<1<<AW;i=i+1) mem[i]=0;
    always @(posedge clock) begin
        if(wren) mem[address]<=data;
        q <= wren ? data : mem[address];
    end
endmodule

// Program the card via its ISA ports after the raw bus tests.
module gf1_driver #(parameter RATE=50000000)(input clk, start, available, busy, input [15:0] q,
                  output access, we, wide, output [19:0] addr, output [15:0] din,
                  output reg done=0);
    reg reset=1, rd=0, wr=0;
    reg [3:0] io;
    reg [7:0] data;
    wire [7:0] result;
    wire waiting;
    wire active = start && available;
    wire [27:0] rate = RATE;
    reg page=1,ack=0,tc=0;
    wire dreq;
    reg [15:0] ddata=16'hb7c8;
    gus sound(.clk(clk), .reset(reset), .clock_rate(rate),
        .io_address8(page), .io_address(io), .writedata(data), .readdata(result),
        .gus_cs(1'b1), .fm_cs(1'b0), .read(rd), .write(wr), .io_wait(waiting),
        .dma_req(dreq), .dma_ack(ack), .dma_tc(tc), .dma_readdata(ddata),
        .gus_access(access), .gus_we(we), .gus_word(wide), .gus_addr(addr),
        .gus_data(din), .gus_q(q), .gus_available(active), .gus_busy(busy));

    integer writes=0, waits=0;

    reg old=0;
    always @(posedge clk) begin
        old<=access;
        if(sound.pause_gf1) waits<=waits+1;
        if(!reset && active && access && !old) begin
            if(busy) $fatal(1,"overlap");
            if(we) writes<=writes+1;
        end
    end
    task cycle(input w,input [3:0] portnum,input [7:0] val);
        begin
            @(negedge clk); io=portnum; data=val; wr=w; rd=!w;
            @(negedge clk); wr=0; rd=0;
            repeat(2) @(negedge clk);
            while(waiting) @(negedge clk);
            if(!w && result!==val) $fatal(1,"peek got %h wanted %h",result,val);
            repeat(4) @(negedge clk);
        end
    endtask
    task select_addr(input [19:0] v);
        begin
            cycle(1,3,'h43); cycle(1,4,v[7:0]); cycle(1,5,v[15:8]);
            cycle(1,3,'h44); cycle(1,5,v[19:16]);
        end
    endtask
    initial begin
        wait(start); reset=1;

        repeat(10) @(negedge clk); reset=0;
        repeat(300) @(negedge clk);
        cycle(1,3,'h4c); cycle(1,5,1);
        select_addr('h1234); cycle(1,7,'h56);
        select_addr('h1235); cycle(1,7,'hab);
        select_addr('h1234); cycle(0,7,'h56);
        select_addr('h1235); cycle(0,7,'hab);
        // DMA channel 7. A single 16-bit transfer at word address
        // 0x20 must appear in the byte-addressable window at 0x40.
        page=0; cycle(1,0,8); page=1;
        cycle(1,3,'h42); cycle(1,4,2); cycle(1,5,0);
        cycle(1,3,'h41); cycle(1,5,'h45);
        wait(dreq); @(negedge clk); ack=1; tc=1;
        repeat(2) @(negedge clk); ack=0; tc=0;
        repeat(240) @(negedge clk);
        select_addr('h40); cycle(0,7,'hc8);
        select_addr('h41); cycle(0,7,'hb7);

        if(writes!=3) $fatal(1,"wrong GF1 write count");
        $display("PASS GF1 I/O, 16-bit DMA and byte readback via PSRAM, %0d extended cycles",waits);
        done=1;
    end
    initial begin
        repeat(10) @(negedge clk);
        if(waiting!==0 || result!==8'hff || dreq!==0) $fatal(1,"absent card");
        wait(start);
        #100000 $fatal(1,"GF1 timeout");
    end
endmodule
