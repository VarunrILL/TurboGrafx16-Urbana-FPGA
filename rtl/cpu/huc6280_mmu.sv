//------------------------------------------------------------------------------
// huc6280_mmu.sv
//
// Memory mapper of the HuC6280.
// The CPU sees a 16-bit (64 KB) logical address space cut into eight 8 KB
// pages.  Each page has an 8-bit mapping register (MPR0..MPR7) that selects one
// of 256 physical 8 KB banks, giving a 21-bit (2 MB) physical address:
//
//      physical = { MPR[ logical[15:13] ], logical[12:0] }
//
// TAM #mask copies A into every register whose mask bit is set.
// TMA #mask copies the selected register into A.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module huc6280_mmu (
    input  logic        clk,
    input  logic        reset,
    input  logic        ce,             // CPU cycle enable (same one the CPU uses)

    // address translation
    input  logic [15:0] laddr,          // logical address from the CPU
    input  logic        io_direct,      // ST0/ST1/ST2: force bank $FF
    output logic [20:0] paddr,          // physical address

    // TAM / TMA
    input  logic        mpr_we,
    input  logic [7:0]  mpr_sel,
    input  logic [7:0]  mpr_wdata,
    output logic [7:0]  mpr_rdata,

    output logic [63:0] dbg_mpr         // {MPR7, ..., MPR0} for debugging
);

    logic [7:0] mpr [8];
    logic [7:0] mpr_buf;                // last value moved by TAM (read by "TMA #0")

    // ---- translation ---------------------------------------------------------
    assign paddr = io_direct ? {8'hFF, laddr[12:0]}
                             : {mpr[laddr[15:13]], laddr[12:0]};

    // ---- TMA: the highest selected register wins, none selected = buffer ----
    always_comb begin
        mpr_rdata = mpr_buf;
        for (int i = 0; i < 8; i++)
            if (mpr_sel[i]) mpr_rdata = mpr[i];
    end

    // ---- TAM -----------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (reset) begin
            // The real chip only guarantees MPR7 = $00 after reset (so the reset
            // vector is read from ROM bank 0).  The others are cleared here too.
            for (int i = 0; i < 8; i++) mpr[i] <= 8'h00;
            mpr_buf <= 8'h00;
        end else if (ce && mpr_we) begin
            for (int i = 0; i < 8; i++)
                if (mpr_sel[i]) mpr[i] <= mpr_wdata;
            mpr_buf <= mpr_wdata;
        end
    end

    assign dbg_mpr = {mpr[7], mpr[6], mpr[5], mpr[4], mpr[3], mpr[2], mpr[1], mpr[0]};

endmodule
