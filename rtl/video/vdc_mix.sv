`timescale 1ns / 1ps

//vdc mix
//decides if the background or the sprite is on top
//gives the 9 bit palette number for the vce
//palette 0 to 255 is background, 256 to 511 is sprites

module vdc_mix (
    input  logic       pic,          //inside the picture area
    input  logic       bg_on,        //background turned on
    input  logic       spr_on,       //sprites turned on
    input  logic [7:0] bg_pix,       //background dot
    input  logic [8:0] spr_pix,      //sprite dot, bit 8 is the priority bit
    output logic [8:0] pixel         //palette number out
);

    logic bg_clear;                  //background dot is see through
    logic spr_solid;                 //sprite dot is not see through

    assign bg_clear  = (bg_pix[3:0] == 4'd0);                     //color 0 is clear
    assign spr_solid = spr_on && (spr_pix[3:0] != 4'd0);

    always_comb begin
        if (!pic) begin
            pixel = 9'h100;                          //outside the picture
        end
        else if (bg_on) begin
            if (spr_solid && (spr_pix[8] || bg_clear))
                pixel = {1'b1, spr_pix[7:0]};        //sprite in front, or bg is clear
            else if (bg_clear)
                pixel = 9'h000;                      //clear background is color 0
            else
                pixel = {1'b0, bg_pix};              //background
        end
        else if (spr_solid) begin
            pixel = {1'b1, spr_pix[7:0]};            //only sprites are on
        end
        else begin
            pixel = 9'h100;                          //nothing on
        end
    end

endmodule
