`timescale 1ns / 1ps

//background and sprite priority, gives the 9 bit index for the vce
module vdc_mix (
    input  logic       pic,
    input  logic       bg_on,
    input  logic       spr_on,
    input  logic [7:0] bg_pix,
    input  logic [8:0] spr_pix,
    output logic [8:0] pixel
);

    logic bg_clear, spr_solid;
    assign bg_clear  = (bg_pix[3:0] == 4'd0);
    assign spr_solid = spr_on && (spr_pix[3:0] != 4'd0);

    always_comb begin
        if (!pic)
            pixel = 9'h100;
        else if (bg_on) begin
            if (spr_solid && (spr_pix[8] || bg_clear))
                pixel = {1'b1, spr_pix[7:0]};
            else if (bg_clear)
                pixel = 9'h000;
            else
                pixel = {1'b0, bg_pix};
        end
        else if (spr_solid)
            pixel = {1'b1, spr_pix[7:0]};
        else
            pixel = 9'h100;
    end

endmodule
