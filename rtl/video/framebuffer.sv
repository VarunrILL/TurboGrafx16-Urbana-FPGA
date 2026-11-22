`timescale 1ns / 1ps

//frame buffer
//512 by 240 dots of 9 bit color, address is {y, x}
//a line can be 256 dots (5.37 MHz), 341 dots (7.16 MHz) or 512 dots (10.74 MHz)
//the dot clock of each line is saved so the hdmi side knows how wide to make the dots

module framebuffer (
    //write side on the cpu clock
    input  logic        wclk,        //cpu clock
    input  logic        we,          //write
    input  logic [16:0] waddr,       //{y, x}
    input  logic [8:0]  wdata,       //color
    input  logic [1:0]  wmode,       //dot clock of this line

    //read side on the pixel clock, data is 2 clocks after the address
    input  logic        rclk,        //pixel clock
    input  logic [16:0] raddr,       //{y, x}
    output logic [8:0]  rdata,       //color

    //dot clock of a line, comes right back with no clock
    input  logic [7:0]  rline,       //line number
    output logic [1:0]  rmode        //dot clock of that line
);

    (* ram_style = "block" *) logic [8:0] mem [0:122879];            //512 * 240 dots
    (* ram_style = "distributed" *) logic [1:0] line_mode [0:255];   //one per line
    logic [8:0] rd_q;                                                //first read register

    //start everything at 0
    initial begin
        for (int i = 0; i < 122880; i++)
            mem[i] = 9'd0;
        for (int i = 0; i < 256; i++)
            line_mode[i] = 2'd0;
    end

    //write a dot
    always @(posedge wclk) begin
        if (we)
            mem[waddr] <= wdata;
    end

    //save the dot clock when the first dot of a line is written
    always @(posedge wclk) begin
        if (we && waddr[8:0] == 9'd0)
            line_mode[waddr[16:9]] <= wmode;
    end

    //read takes 2 clocks so it fits block ram timing
    always_ff @(posedge rclk) begin
        rd_q  <= mem[raddr];
        rdata <= rd_q;
    end

    assign rmode = line_mode[rline];     //no clock on this read

endmodule
