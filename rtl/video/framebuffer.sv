/*
Generated with AI prompt:
Write a SystemVerilog frame buffer module called framebuffer for my FPGA.
It holds 512 x 240 dots of 9 bit color in block RAM, with the address as {y, x}.
The write side is on wclk (we, waddr[16:0], wdata[8:0], wmode[1:0]) and the read side is on rclk (raddr[16:0] in, rdata[8:0] out).
Make the read take 2 clocks so it fits block RAM timing.
Also save the 2 bit dot mode of each line in a small 256 entry memory when the first dot of a line (x = 0) is written, and read it back right away with no clock (rline[7:0] in, rmode[1:0] out). 
Start the memories at 0.
*/


`timescale 1ns / 1ps

//frame buffer
//512 x 240 dots of 9 bit color, address = {y, x}
//a line can be 256 dots (5.37 MHz), 341 dots (7.16 MHz) or 512 dots (10.74 MHz)
//dot clock of each line is saved so hdmi side knows how wide to draw the dots

module framebuffer (
    //write side (cpu clock)
    input  logic        wclk,
    input  logic        we,
    input  logic [16:0] waddr,       //{y, x}
    input  logic [8:0]  wdata,
    input  logic [1:0]  wmode,       //dot clock of this line

    //read side (pixel clock), data comes 2 clocks after address
    input  logic        rclk,
    input  logic [16:0] raddr,       //{y, x}
    output logic [8:0]  rdata,

    //dot clock of a line, no clock delay
    input  logic [7:0]  rline,
    output logic [1:0]  rmode
);

    (* ram_style = "block" *) logic [8:0] mem [0:122879];            //512 * 240 dots
    (* ram_style = "distributed" *) logic [1:0] line_mode [0:255];   //one per line
    logic [8:0] rd_q;                                                //first read reg

    initial begin
        for (int i = 0; i < 122880; i++)
            mem[i] = 9'd0;
        for (int i = 0; i < 256; i++)
            line_mode[i] = 2'd0;
    end

    always @(posedge wclk) begin
        if (we)
            mem[waddr] <= wdata;
    end

    //save dot clock when the first dot of a line gets written
    always @(posedge wclk) begin
        if (we && waddr[8:0] == 9'd0)
            line_mode[waddr[16:9]] <= wmode;
    end

    //read takes 2 clocks so it meets block ram timing
    always_ff @(posedge rclk) begin
        rd_q  <= mem[raddr];
        rdata <= rd_q;
    end

    assign rmode = line_mode[rline];     //no clock on this read

endmodule
