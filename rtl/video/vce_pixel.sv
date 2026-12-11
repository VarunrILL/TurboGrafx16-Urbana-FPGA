/* 
This file was written manually, modifiying ideas from lecture and lab 6/7

*/
`timescale 1ns / 1ps

//vce pixel
//looks up the color of each dot and writes it to the frame buffer

module vce_pixel (
    input  logic        clk,
    input  logic        reset,

    //from timing and the pixel source
    input  logic        we_in,       //this dot should be written
    input  logic [16:0] addr_in,     //frame buffer adress of the dot
    input  logic [8:0]  index_in,    //palette number of the dot

    //palette lookup in vce_regs
    output logic [8:0]  pix_index,
    input  logic [8:0]  pix_color,   //color that came back

    //frame buffer write port
    output logic        fb_we,
    output logic [16:0] fb_addr,
    output logic [8:0]  fb_data
);

    assign pix_index = index_in;

    //palette takes one clock so delay the write one clock to match
    always_ff @(posedge clk) begin
        if (reset) begin
            fb_we   <= 1'b0;
            fb_addr <= 17'd0;
        end
        else begin
            fb_we   <= we_in;
            fb_addr <= addr_in;
        end
    end

    assign fb_data = pix_color;

endmodule
