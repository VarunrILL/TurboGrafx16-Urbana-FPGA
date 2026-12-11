//This file was written manually, it's the smae idea 
//as the dual port bram vram we made in week 2 of lab 7

//port a is for the cpu and port b is for drawing

`timescale 1ns / 1ps

//vdc vram
//64 KB of video ram (32K words of 16 bits)
//port a is for the cpu, read and write
//port b is for drawing, read only

module vdc_vram (
    input  logic        clk,

    //port a
    input  logic [14:0] a_addr,      //word address
    input  logic        a_we,
    input  logic [15:0] a_wdata,
    output logic [15:0] a_rdata,

    //port b
    input  logic [14:0] b_addr,      //word address
    output logic [15:0] b_rdata
);

    logic [15:0] mem [0:32767];

    //start at all zeros
    initial begin
        for (int i = 0; i < 32768; i++)
            mem[i] = 16'h0000;
    end

    always_ff @(posedge clk) begin
        if (a_we)
            mem[a_addr] <= a_wdata;
        a_rdata <= mem[a_addr];
    end

    always_ff @(posedge clk) begin
        b_rdata <= mem[b_addr];
    end

endmodule
