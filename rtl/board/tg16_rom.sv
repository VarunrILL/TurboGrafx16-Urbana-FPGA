//------------------------------------------------------------------------------
// tg16_rom.sv
//
// HuCard ROM held in block RAM, loaded from a hex text file at build time.
// INIT_FILE holds one byte per line in hex ($readmemh format, a ".mem" file).
// The file must be added to the Vivado project (Add Sources) so both synthesis
// and simulation can find it by its plain file name.
//
// This is the "small ROM in BRAM" option from the proposal.  Larger HuCards
// will be read from DDR3 through a different module with the same ports.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module tg16_rom #(
    parameter         INIT_FILE = "checkpoint_demo.mem",
    parameter int     ADDR_W    = 13    // 2^13 = 8 KB (one bank)
) (
    input  logic              clk,
    input  logic [ADDR_W-1:0] addr,
    output logic [7:0]        dout
);

    logic [7:0] mem [2**ADDR_W];

    initial begin
        $readmemh(INIT_FILE, mem);
    end

    always @(posedge clk) begin
        dout <= mem[addr];
    end

endmodule
