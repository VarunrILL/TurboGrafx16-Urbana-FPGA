`timescale 1ns / 1ps

module tb_vce_regs;

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic       reset = 1'b1;
    logic       cs = 0, rd = 0, we = 0, stb = 0;
    logic [2:0] addr = 0;
    logic [7:0] din = 0;
    logic [7:0] dout;
    logic [1:0] dot_mode;
    logic       grey;
    logic [8:0] pix_index = 0;
    logic [8:0] pix_color;

    int errors = 0;

    vce_regs dut (.*);

    //one cpu bus cycle, 6 clocks long, strobe on the last clock
    task automatic bus_write(input logic [2:0] a, input logic [7:0] d);
        @(negedge clk);
        cs = 1; we = 1; rd = 0; addr = a; din = d;
        repeat (5) @(negedge clk);
        stb = 1;
        @(negedge clk);
        cs = 0; we = 0; stb = 0;
    endtask

    task automatic bus_read(input logic [2:0] a, output logic [7:0] d);
        @(negedge clk);
        cs = 1; rd = 1; we = 0; addr = a;
        repeat (5) @(negedge clk);
        stb = 1;
        d = dout;
        @(negedge clk);
        cs = 0; rd = 0; stb = 0;
    endtask

    task automatic expect8(input logic [7:0] got, input logic [7:0] want, input string what);
        if (got !== want) begin
            $display("FAIL: %s: got %02h, expected %02h", what, got, want);
            errors++;
        end
    endtask

    task automatic set_addr(input logic [8:0] a);
        bus_write(3'd2, a[7:0]);
        bus_write(3'd3, {7'd0, a[8]});
    endtask

    logic [7:0] lo, hi;

    initial begin
        repeat (4) @(negedge clk);
        reset = 0;

        //write two entries, low then high
        set_addr(9'h010);
        bus_write(3'd4, 8'hA5);
        bus_write(3'd5, 8'h01);
        bus_write(3'd4, 8'h3C);
        bus_write(3'd5, 8'h00);
        expect8(dut.cta[7:0], 8'h12, "address after two high byte writes");

        //read them back
        set_addr(9'h010);
        bus_read(3'd4, lo);
        expect8(lo, 8'hA5, "entry $010 low");
        bus_read(3'd4, lo);
        expect8(lo, 8'hA5, "low read does not move the address");
        bus_read(3'd5, hi);
        expect8(hi, 8'hFF, "entry $010 high reads FE | 1");
        bus_read(3'd4, lo);
        expect8(lo, 8'h3C, "entry $011 low after the high read");
        bus_read(3'd5, hi);
        expect8(hi, 8'hFE, "entry $011 high reads FE | 0");

        //address wraps from 511 to 0
        set_addr(9'h1FF);
        bus_write(3'd4, 8'h77);
        bus_write(3'd5, 8'h01);
        if (dut.cta !== 9'd0) begin
            $display("FAIL: address did not wrap, cta = %03h", dut.cta);
            errors++;
        end

        //other offsets read FF
        bus_read(3'd0, lo); expect8(lo, 8'hFF, "offset 0 read");
        bus_read(3'd2, lo); expect8(lo, 8'hFF, "offset 2 read");
        bus_read(3'd6, lo); expect8(lo, 8'hFF, "offset 6 read");

        //control register
        bus_write(3'd0, 8'h82);
        if (dot_mode !== 2'd2 || grey !== 1'b1) begin
            $display("FAIL: control register, dot_mode %0d grey %0b", dot_mode, grey);
            errors++;
        end

        //pixel side lookup
        @(negedge clk);
        pix_index = 9'h1FF;
        @(negedge clk);
        @(negedge clk);
        if (pix_color !== 9'h177) begin
            $display("FAIL: pixel lookup of $1FF got %03h", pix_color);
            errors++;
        end

        if (errors == 0) $display("PASS: vce_regs");
        else             $display("FAIL: vce_regs, %0d error(s)", errors);
        $finish;
    end

endmodule
