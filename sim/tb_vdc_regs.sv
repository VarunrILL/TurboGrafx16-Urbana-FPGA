`timescale 1ns / 1ps

module tb_vdc_regs;

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;
    logic        cs = 0, rd = 0, we = 0, stb = 0;
    logic [1:0]  addr = 0;
    logic [7:0]  din = 0;
    logic [7:0]  dout;
    logic        irq;

    logic [14:0] a_addr;
    logic        a_we;
    logic [15:0] a_wdata, a_rdata;

    logic [15:0] cr, hsr, hdr, vpr, dvssr;
    logic [9:0]  rcr, bxr;
    logic [8:0]  byr, vdw;
    logic [7:0]  mwr, vcr;
    logic [4:0]  dcr;
    logic        byr_wr, satb_pend;
    logic        ev_vd = 0, ev_rr = 0, ev_ds = 0, ev_or = 0, ev_cr = 0, satb_take = 0;

    int errors = 0;

    vdc_regs dut (.*);

    vdc_vram vram (
        .clk     (clk),
        .a_addr  (a_addr),
        .a_we    (a_we),
        .a_wdata (a_wdata),
        .a_rdata (a_rdata),
        .b_addr  (15'd0),
        .b_rdata ()
    );

    //one cpu bus cycle, 6 clocks long, strobe on the last clock
    task automatic bus_write(input logic [1:0] a, input logic [7:0] d);
        @(negedge clk);
        cs = 1; we = 1; rd = 0; addr = a; din = d;
        repeat (5) @(negedge clk);
        stb = 1;
        @(negedge clk);
        cs = 0; we = 0; stb = 0;
    endtask

    task automatic bus_read(input logic [1:0] a, output logic [7:0] d);
        @(negedge clk);
        cs = 1; rd = 1; we = 0; addr = a;
        repeat (5) @(negedge clk);
        stb = 1;
        d = dout;
        @(negedge clk);
        cs = 0; rd = 0; stb = 0;
    endtask

    task automatic set_reg(input logic [4:0] r, input logic [15:0] v);
        bus_write(2'd0, {3'd0, r});
        bus_write(2'd2, v[7:0]);
        bus_write(2'd3, v[15:8]);
    endtask

    task automatic expect16(input logic [15:0] got, input logic [15:0] want, input string what);
        if (got !== want) begin
            $display("FAIL: %s: got %04h, expected %04h", what, got, want);
            errors++;
        end
    endtask

    task automatic pulse(ref logic sig);
        @(negedge clk);
        sig = 1;
        @(negedge clk);
        sig = 0;
    endtask

    logic [7:0] lo, hi, st;

    initial begin
        repeat (4) @(negedge clk);
        reset = 0;

        //test 1, two words through mawr and vwr
        set_reg(5'h00, 16'h1234);
        set_reg(5'h02, 16'hABCD);
        set_reg(5'h02, 16'h1111);
        repeat (3) @(negedge clk);
        expect16(vram.mem[16'h1234], 16'hABCD, "test 1 vram[1234]");
        expect16(vram.mem[16'h1235], 16'h1111, "test 1 vram[1235]");

        //test 2, low byte alone does not write
        bus_write(2'd0, 8'h02);
        bus_write(2'd2, 8'h55);
        repeat (3) @(negedge clk);
        expect16(vram.mem[16'h1236], 16'h0000, "test 2 vram[1236]");
        expect16(dut.mawr, 16'h1236, "test 2 mawr");

        //test 3, address steps of 32, 64, 128
        set_reg(5'h05, 16'h0800);
        set_reg(5'h00, 16'h3000);
        set_reg(5'h02, 16'h0001);
        set_reg(5'h02, 16'h0002);
        set_reg(5'h05, 16'h1000);
        set_reg(5'h00, 16'h3100);
        set_reg(5'h02, 16'h0003);
        set_reg(5'h02, 16'h0004);
        set_reg(5'h05, 16'h1800);
        set_reg(5'h00, 16'h3200);
        set_reg(5'h02, 16'h0005);
        set_reg(5'h02, 16'h0006);
        repeat (3) @(negedge clk);
        expect16(vram.mem[16'h3020], 16'h0002, "test 3 step 32");
        expect16(vram.mem[16'h3140], 16'h0004, "test 3 step 64");
        expect16(vram.mem[16'h3280], 16'h0006, "test 3 step 128");
        set_reg(5'h05, 16'h0000);

        //test 4, read back through marr and vrr
        set_reg(5'h01, 16'h1234);
        bus_write(2'd0, 8'h02);
        bus_read(2'd2, lo);
        bus_read(2'd3, hi);
        expect16({hi, lo}, 16'hABCD, "test 4 first word");
        bus_read(2'd2, lo);
        bus_read(2'd3, hi);
        expect16({hi, lo}, 16'h1111, "test 4 second word");

        //test 5, writes at 8000 and up are dropped
        set_reg(5'h00, 16'h8000);
        set_reg(5'h02, 16'hDEAD);
        repeat (3) @(negedge clk);
        expect16(vram.mem[0], 16'h0000, "test 5 vram[0]");

        //test 6, register widths
        set_reg(5'h07, 16'hFFFF);
        set_reg(5'h08, 16'hFFFF);
        set_reg(5'h06, 16'hFFFF);
        expect16({6'd0, bxr}, 16'h03FF, "test 6 bxr");
        expect16({7'd0, byr}, 16'h01FF, "test 6 byr");
        expect16({6'd0, rcr}, 16'h03FF, "test 6 rcr");

        //test 7, vblank event only counts with cr bit 3
        pulse(ev_vd);
        bus_read(2'd0, st);
        expect16({8'd0, st}, 16'h0000, "test 7 status with cr bit 3 off");
        set_reg(5'h05, 16'h0008);
        pulse(ev_vd);
        @(negedge clk);
        if (!irq) begin
            $display("FAIL: test 7 irq not high");
            errors++;
        end

        //test 8, status read clears it
        bus_read(2'd0, st);
        expect16({8'd0, st}, 16'h0020, "test 8 status");
        @(negedge clk);
        if (irq) begin
            $display("FAIL: test 8 irq still high");
            errors++;
        end

        //test 9, vram to vram dma
        set_reg(5'h0F, 16'h0002);
        set_reg(5'h10, 16'h1234);
        set_reg(5'h11, 16'h2000);
        set_reg(5'h12, 16'h0001);
        repeat (10) @(negedge clk);
        expect16(vram.mem[16'h2000], 16'hABCD, "test 9 vram[2000]");
        expect16(vram.mem[16'h2001], 16'h1111, "test 9 vram[2001]");
        if (!irq) begin
            $display("FAIL: test 9 irq not high");
            errors++;
        end
        bus_read(2'd0, st);
        expect16({8'd0, st}, 16'h0010, "test 9 status");

        //test 10, offset 1 reads 0
        bus_read(2'd1, st);
        expect16({8'd0, st}, 16'h0000, "test 10 offset 1");

        if (errors == 0) $display("PASS: vdc_regs");
        else             $display("FAIL: vdc_regs, %0d error(s)", errors);
        $finish;
    end

endmodule
