`timescale 1ns / 1ps

//huc6280 mmu
//the cpu has a 64 KB address split into eight 8 KB pages
//each page has a mapping register (MPR0 to MPR7) that picks one of 256 banks
//that makes a 21 bit (2 MB) physical address
//physical = {MPR[logical[15:13]], logical[12:0]}
//TAM copies A into every register with its mask bit set
//TMA copies a register into A

module huc6280_mmu (
    input  logic        clk,             //cpu clock
    input  logic        reset,           //reset
    input  logic        ce,              //cpu cycle enable

    //address
    input  logic [15:0] laddr,           //logical address from the cpu
    input  logic        io_direct,       //ST0, ST1, ST2 go straight to bank $FF
    output logic [20:0] paddr,           //physical address

    //TAM and TMA
    input  logic        mpr_we,          //TAM
    input  logic [7:0]  mpr_sel,         //mask of registers
    input  logic [7:0]  mpr_wdata,       //A
    output logic [7:0]  mpr_rdata,       //value for TMA

    output logic [63:0] dbg_mpr          //all 8 registers for debug
);

    logic [7:0] mpr [0:7];               //mapping registers
    logic [7:0] mpr_buf;                 //last value from TAM, TMA #0 reads this

    //physical address
    always_comb begin
        if (io_direct)
            paddr = {8'hFF, laddr[12:0]};                //hardware bank
        else
            paddr = {mpr[laddr[15:13]], laddr[12:0]};    //normal mapping
    end

    //TMA, the highest register picked wins, none picked reads the buffer
    always_comb begin
        if (mpr_sel[7])
            mpr_rdata = mpr[7];
        else if (mpr_sel[6])
            mpr_rdata = mpr[6];
        else if (mpr_sel[5])
            mpr_rdata = mpr[5];
        else if (mpr_sel[4])
            mpr_rdata = mpr[4];
        else if (mpr_sel[3])
            mpr_rdata = mpr[3];
        else if (mpr_sel[2])
            mpr_rdata = mpr[2];
        else if (mpr_sel[1])
            mpr_rdata = mpr[1];
        else if (mpr_sel[0])
            mpr_rdata = mpr[0];
        else
            mpr_rdata = mpr_buf;
    end

    //TAM
    always_ff @(posedge clk) begin
        if (reset) begin
            //the real chip only clears MPR7 so the reset vector comes from bank 0
            //clear all of them here anyway
            mpr[0]  <= 8'h00;
            mpr[1]  <= 8'h00;
            mpr[2]  <= 8'h00;
            mpr[3]  <= 8'h00;
            mpr[4]  <= 8'h00;
            mpr[5]  <= 8'h00;
            mpr[6]  <= 8'h00;
            mpr[7]  <= 8'h00;
            mpr_buf <= 8'h00;
        end
        else if (ce && mpr_we) begin
            if (mpr_sel[0]) mpr[0] <= mpr_wdata;
            if (mpr_sel[1]) mpr[1] <= mpr_wdata;
            if (mpr_sel[2]) mpr[2] <= mpr_wdata;
            if (mpr_sel[3]) mpr[3] <= mpr_wdata;
            if (mpr_sel[4]) mpr[4] <= mpr_wdata;
            if (mpr_sel[5]) mpr[5] <= mpr_wdata;
            if (mpr_sel[6]) mpr[6] <= mpr_wdata;
            if (mpr_sel[7]) mpr[7] <= mpr_wdata;
            mpr_buf <= mpr_wdata;
        end
    end

    assign dbg_mpr = {mpr[7], mpr[6], mpr[5], mpr[4], mpr[3], mpr[2], mpr[1], mpr[0]};

endmodule
