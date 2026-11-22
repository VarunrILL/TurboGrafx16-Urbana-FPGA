`timescale 1ns / 1ps

//512 x 240 dots, 9 bit color, address = {y, x}
//a line holds 256 dots at 5.37 MHz, 341 at 7.16 MHz or 512 at 10.74 MHz
//the dot clock of every line is kept too, so the hdmi side can size its dots
module framebuffer (
    //write side, console clock
    input  logic        wclk,
    input  logic        we,
    input  logic [16:0] waddr,
    input  logic [8:0]  wdata,
    input  logic [1:0]  wmode,

    //read side, pixel clock, data comes out 2 clocks after the address
    input  logic        rclk,
    input  logic [16:0] raddr,
    output logic [8:0]  rdata,

    //dot clock of a line, no clock delay
    input  logic [7:0]  rline,
    output logic [1:0]  rmode
);

    (* ram_style = "block" *) logic [8:0] mem [122880];
    (* ram_style = "distributed" *) logic [1:0] line_mode [256];
    logic [8:0] rd_q;

    initial begin
        for (int i = 0; i < 122880; i++) mem[i] = 9'd0;
        for (int i = 0; i < 256; i++) line_mode[i] = 2'd0;
    end

    always @(posedge wclk) begin
        if (we) mem[waddr] <= wdata;
    end

    always @(posedge wclk) begin
        if (we && waddr[8:0] == 9'd0) line_mode[waddr[16:9]] <= wmode;
    end

    always_ff @(posedge rclk) begin
        rd_q  <= mem[raddr];
        rdata <= rd_q;
    end

    assign rmode = line_mode[rline];

endmodule
