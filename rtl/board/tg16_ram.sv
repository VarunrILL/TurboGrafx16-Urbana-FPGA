//This module was written directly from tg16 documentation (manually)
//Used data from the document to determine address sizes and how big the ram should be
//Used documentation online to write bram as code instaed of initiallizing it as a vivado IP
`timescale 1ns / 1ps

//tg16 ram
//8 KB work ram (banks xF8 to xFB)

module tg16_ram #(
    parameter ADDR_W = 13                //13 bits = 8192 bytes
) (
    input  logic              clk,
    input  logic              we,
    input  logic [ADDR_W-1:0] addr,
    input  logic [7:0]        din,
    output logic [7:0]        dout       //one clock later
);

    logic [7:0] mem [0:2**ADDR_W-1];

    //start at all zeros so sim and board match
    initial begin
        for (int i = 0; i < 2**ADDR_W; i++)
            mem[i] = 8'h00;
    end

    //plain always since the initial block also writes mem
    always @(posedge clk) begin
        if (we)
            mem[addr] <= din;
        dout <= mem[addr];
    end

endmodule
