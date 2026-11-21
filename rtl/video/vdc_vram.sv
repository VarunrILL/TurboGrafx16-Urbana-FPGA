`timescale 1ns / 1ps

//64 KB of video ram, 32K x 16
//port a is the cpu side (read and write), port b is the drawing side (read only)
module vdc_vram (
    input  logic        clk,

    input  logic [14:0] a_addr,
    input  logic        a_we,
    input  logic [15:0] a_wdata,
    output logic [15:0] a_rdata,

    input  logic [14:0] b_addr,
    output logic [15:0] b_rdata
);

    logic [15:0] mem [0:32767];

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
