`timescale 1ns / 1ps

module vce_pixel (
    input  logic        clk,
    input  logic        reset,

    //from the timing and the pixel source
    input  logic        we_in,
    input  logic [15:0] addr_in,
    input  logic [8:0]  index_in,

    //palette lookup in vce_regs
    output logic [8:0]  pix_index,
    input  logic [8:0]  pix_color,

    //frame buffer write port
    output logic        fb_we,
    output logic [15:0] fb_addr,
    output logic [8:0]  fb_data
);

    assign pix_index = index_in;

    //palette read takes one clock so delay the write by one
    always_ff @(posedge clk) begin
        if (reset) begin
            fb_we   <= 1'b0;
            fb_addr <= 16'd0;
        end
        else begin
            fb_we   <= we_in;
            fb_addr <= addr_in;
        end
    end

    assign fb_data = pix_color;

endmodule
