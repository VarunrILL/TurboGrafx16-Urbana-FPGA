`timescale 1ns / 1ps

//256 x 240 pixels, 9 bit color, address = {y, x}
module framebuffer (
    //write side, console clock
    input  logic        wclk,
    input  logic        we,
    input  logic [15:0] waddr,
    input  logic [8:0]  wdata,

    //read side, pixel clock, data comes out 2 clocks after the address
    input  logic        rclk,
    input  logic [15:0] raddr,
    output logic [8:0]  rdata
);

    (* ram_style = "block" *) logic [8:0] mem [61440];
    logic [8:0] rd_q;

    initial begin
        for (int i = 0; i < 61440; i++) mem[i] = 9'd0;
    end

    always @(posedge wclk) begin
        if (we) mem[waddr] <= wdata;
    end

    always_ff @(posedge rclk) begin
        rd_q  <= mem[raddr];
        rdata <= rd_q;
    end

endmodule
