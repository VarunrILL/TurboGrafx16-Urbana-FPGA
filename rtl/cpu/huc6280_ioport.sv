`timescale 1ns / 1ps

//huc6280 ioport
//8 bit io port at $1000
//write sets the output latch, bit 0 is SEL and bit 1 is CLR for the joypad
//read gives bits 3 to 0 from the joypad (low means pressed)
//bits 5 and 4 read 1
//bit 6 is the region, 1 for pc engine and 0 for tg16
//bit 7 reads 1 because there is no cd rom

module huc6280_ioport #(
    parameter REGION_PCE = 1'b0          //0 is tg16, 1 is pc engine
) (
    input  logic        clk,             //cpu clock
    input  logic        reset,           //reset

    input  logic        wr,              //write strobe for $1000
    input  logic [7:0]  din,             //data from the cpu

    input  logic [3:0]  k,               //joypad lines
    output logic [7:0]  out_latch,       //output bits
    output logic [7:0]  rdata            //what the cpu reads
);

    //output latch
    always_ff @(posedge clk) begin
        if (reset)
            out_latch <= 8'h00;
        else if (wr)
            out_latch <= din;
    end

    assign rdata = {1'b1, REGION_PCE, 2'b11, k};     //no cd rom, region, unused, joypad

endmodule
