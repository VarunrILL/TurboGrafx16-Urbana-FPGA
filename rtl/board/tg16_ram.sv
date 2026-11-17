//------------------------------------------------------------------------------
// tg16_ram.sv
//
// 8 KB work RAM of the console (physical banks $F8-$FB).
// Written so Vivado infers a block RAM: synchronous write, registered read.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module tg16_ram #(
    parameter int ADDR_W = 13           // 2^13 = 8192 bytes
) (
    input  logic              clk,
    input  logic              we,       // one-clock write enable
    input  logic [ADDR_W-1:0] addr,
    input  logic [7:0]        din,
    output logic [7:0]        dout
);

    logic [7:0] mem [2**ADDR_W];

    // Power-up contents.  Real RAM powers up with garbage; zero is used here so
    // simulation and hardware start the same way.
    initial begin
        for (int i = 0; i < 2**ADDR_W; i++) mem[i] = 8'h00;
    end

    // (plain "always": the array is also written by the initial block above)
    always @(posedge clk) begin
        if (we) mem[addr] <= din;
        dout <= mem[addr];
    end

endmodule
