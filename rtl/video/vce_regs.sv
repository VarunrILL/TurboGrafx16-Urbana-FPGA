/*
This file was written manually, modifiying ideas from lecture and lab 6/7
*/

`timescale 1ns / 1ps

//vce regs
//color chip registers and the 512 color palette
//x0 control, x2 and x3 palette address, x4 and x5 palette data

module vce_regs (
    input  logic       clk,
    input  logic       reset,

    //cpu bus
    input  logic       cs,
    input  logic       rd,
    input  logic       we,
    input  logic       stb,
    input  logic [2:0] addr,         //register number
    input  logic [7:0] din,
    output logic [7:0] dout,

    //control register
    output logic [1:0] dot_mode,     //dot clock
    output logic       grey,         //black and white mode

    //palette lookup for the dots
    input  logic [8:0] pix_index,
    output logic [8:0] pix_color     //one clock later
);

    logic [7:0] ctrl;
    logic [8:0] cta;                 //palette address
    logic [8:0] pal_q;               //palette entry at cta
    logic       access;              //cpu read or write this clock
    logic       pal_we;
    logic [8:0] pal_wdata;

    //512 colors, 9 bits each (3 bits each for green, red, blue)
    (* ram_style = "block" *) logic [8:0] pal [0:511];

    //start all colors black
    initial begin
        for (int i = 0; i < 512; i++)
            pal[i] = 9'd0;
    end

    assign access = cs & stb & (rd | we);

    //palette writes
    //x4 writes the low 8 bits, x5 writes bit 8
    always_comb begin
        pal_we    = 1'b0;                        //no write by default
        pal_wdata = pal_q;                       //keep old color
        if (access & we) begin
            if (addr == 3'd4) begin
                pal_we    = 1'b1;
                pal_wdata = {pal_q[8], din};     //new low byte
            end
            else if (addr == 3'd5) begin
                pal_we    = 1'b1;
                pal_wdata = {din[0], pal_q[7:0]};    //new high bit
            end
        end
    end

    //cpu side of the palette
    always @(posedge clk) begin
        if (pal_we)
            pal[cta] <= pal_wdata;
        pal_q <= pal[cta];
    end

    //drawing side of the palette
    always @(posedge clk) begin
        pix_color <= pal[pix_index];
    end

    //control and address registers
    always_ff @(posedge clk) begin
        if (reset) begin
            ctrl <= 8'h00;
            cta  <= 9'd0;
        end
        else if (access) begin
            if (we) begin
                if (addr == 3'd0)
                    ctrl <= din;
                else if (addr == 3'd2)
                    cta <= {cta[8], din};            //address low byte
                else if (addr == 3'd3)
                    cta <= {din[0], cta[7:0]};       //address high bit
            end
            //reading or writing x5 moves to the next color
            if (addr == 3'd5)
                cta <= cta + 9'd1;
        end
    end

    always_comb begin
        if (addr == 3'd4)
            dout = pal_q[7:0];                   //low byte
        else if (addr == 3'd5)
            dout = {7'b1111111, pal_q[8]};       //high bit, the rest read as 1
        else
            dout = 8'hFF;                        //nothing else is readable
    end

    assign dot_mode = ctrl[1:0];                 //bits 1:0
    assign grey     = ctrl[7];                   //bit 7

endmodule
