/*This file was written manually based on software implementation and cpu documentation*/


`timescale 1ns / 1ps

//huc6280 mmu
// cpu has a 64 KB address split into eight 8 KB pages
//each page has a mapping register (MPR0 to MPR7) which picks one of 256 banks
//gives us a 21 bit (2 MB) "physical" address
//physical = {MPR[logical[15:13]], logical[12:0]}
//TAM copies A into every register with mask bit set
//TMA copies a register into A

module huc6280_mmu (
    input  logic        clk,             
    input  logic        reset,           
    input  logic        ce,              //cpu cycle enable

    //address
    input  logic [15:0] laddr,           //logical address from cpu
    input  logic        io_direct,       //ST0, ST1, ST2 go striaght to bank xFF
    output logic [20:0] paddr,           //"physical" address

    //TAM and TMA
    input  logic        mpr_we,          //TAM
    input  logic [7:0]  mpr_sel,         //mask
    input  logic [7:0]  mpr_wdata,       
    output logic [7:0]  mpr_rdata,       //TMA

    output logic [63:0] dbg_mpr          
);

    logic [7:0] mpr [0:7];               //mapping registers
    logic [7:0] mpr_buf;                 //last value from TAM and TMA reads this

    //physical address
    always_comb begin
        if (io_direct)
            paddr = {8'hFF, laddr[12:0]};                //hardware bank
        else
            paddr = {mpr[laddr[15:13]], laddr[12:0]};    //normal mapping
    end

    //TMA, the highest register picked wins, none picked reads the buffer
    always_comb begin
        mpr_rdata = mpr_buf;
        for (int i = 0; i < 8; i++)
            if (mpr_sel[i]) mpr_rdata = mpr[i];    //later matches override, so the highest wins
    end

    //TAM
    always_ff @(posedge clk) begin
        if (reset) begin
            //the real chip only clears MPR7 so the reset vector comes from bank 0, we clear all of them
            mpr     <= '{default: 8'h00};
            mpr_buf <= 8'h00;
        end
        else if (ce && mpr_we) begin
            for (int i = 0; i < 8; i++)
                if (mpr_sel[i]) mpr[i] <= mpr_wdata;
            mpr_buf <= mpr_wdata;
        end
    end

    
    assign dbg_mpr = {mpr[7], mpr[6], mpr[5], mpr[4], mpr[3], mpr[2], mpr[1], mpr[0]};

endmodule
