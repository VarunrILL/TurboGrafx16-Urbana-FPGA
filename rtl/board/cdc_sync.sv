//------------------------------------------------------------------------------
// cdc_sync.sv
//
// Two flip-flop synchronizer for slow signals that cross into another clock
// domain (switches, and the joypad byte written by the MicroBlaze at 100 MHz
// that is read by the CPU side at 42.95 MHz).
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module cdc_sync #(
    parameter int WIDTH = 1
) (
    input  logic             clk,       // destination clock
    input  logic [WIDTH-1:0] d,
    output logic [WIDTH-1:0] q
);

    (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] meta;
    (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] sync;

    always_ff @(posedge clk) begin
        meta <= d;
        sync <= meta;
    end

    assign q = sync;

endmodule
