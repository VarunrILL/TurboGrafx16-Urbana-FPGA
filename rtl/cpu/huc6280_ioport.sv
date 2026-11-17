//------------------------------------------------------------------------------
// huc6280_ioport.sv
//
// The 8-bit I/O port of the HuC6280 at $1000.
//   write : output latch.  bit 0 = SEL, bit 1 = CLR (both go to the joypad)
//   read  : bits 3..0 = K3..K0 from the joypad (active low)
//           bits 5..4 = 1 (not connected)
//           bit  6    = region (1 = PC Engine, 0 = TurboGrafx-16)
//           bit  7    = 1 (no CD-ROM unit attached)
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module huc6280_ioport #(
    parameter bit REGION_PCE = 1'b0     // 0 = TurboGrafx-16 (US), 1 = PC Engine (Japan)
) (
    input  logic        clk,
    input  logic        reset,

    input  logic        wr,             // one-clock write strobe for $1000-$13FF
    input  logic [7:0]  din,

    input  logic [3:0]  k,              // joypad data lines
    output logic [7:0]  out_latch,
    output logic [7:0]  rdata
);

    always_ff @(posedge clk) begin
        if (reset)   out_latch <= 8'h00;
        else if (wr) out_latch <= din;
    end

    assign rdata = {1'b1, REGION_PCE, 2'b11, k};

endmodule
