`timescale 1ns / 1ps

//vdc vram
//64 KB of video ram, 32K words of 16 bits
//port a is for the cpu and can read and write
//port b is for drawing and can only read

module vdc_vram (
    input  logic        clk,         //cpu clock

    //port a
    input  logic [14:0] a_addr,      //word address
    input  logic        a_we,        //write
    input  logic [15:0] a_wdata,     //word to write
    output logic [15:0] a_rdata,     //word read

    //port b
    input  logic [14:0] b_addr,      //word address
    output logic [15:0] b_rdata      //word read
);

    logic [15:0] mem [0:32767];      //the ram

    //start with all zeros
    initial begin
        for (int i = 0; i < 32768; i++)
            mem[i] = 16'h0000;
    end

    //port a
    always_ff @(posedge clk) begin
        if (a_we)
            mem[a_addr] <= a_wdata;  //write
        a_rdata <= mem[a_addr];      //read
    end

    //port b
    always_ff @(posedge clk) begin
        b_rdata <= mem[b_addr];      //read
    end

endmodule
