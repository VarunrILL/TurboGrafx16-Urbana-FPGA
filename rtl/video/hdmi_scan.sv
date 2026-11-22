`timescale 1ns / 1ps

//640 x 480 scan, picture is 512 x 480 in the middle
//each line is 2 hdmi pixels per dot at 5.37 MHz, 1.5 at 7.16 MHz, 1 at 10.74 MHz,
//so the picture keeps the width a tv gives it whatever dot clock the game uses
module hdmi_scan (
    input  logic        clk,
    input  logic        reset,

    //frame buffer read port
    output logic [16:0] fb_addr,
    input  logic [8:0]  fb_data,
    output logic [7:0]  fb_line,
    input  logic [1:0]  fb_mode,

    //to hdmi_tx
    output logic [3:0]  red,
    output logic [3:0]  green,
    output logic [3:0]  blue,
    output logic        hsync,
    output logic        vsync,
    output logic        vde
);

    logic [9:0] drawX, drawY;
    logic [9:0] px;
    logic [19:0] px_x683;
    logic [8:0] dot;
    logic       hs, vs, de;
    logic       in_pic;
    logic [1:0] hs_d, vs_d, de_d, pic_d;

    vga_controller vga (
        .pixel_clk     (clk),
        .reset         (reset),
        .hs            (hs),
        .vs            (vs),
        .active_nblank (de),
        .sync          (),
        .drawX         (drawX),
        .drawY         (drawY)
    );

    assign in_pic = (drawX >= 10'd64) && (drawX < 10'd576) && (drawY < 10'd480);
    assign px     = drawX - 10'd64;

    assign fb_line = drawY[8:1];

    //px * 2 / 3 is the same as px * 683 / 1024 for every px below 512
    assign px_x683 = px * 10'd683;

    always_comb begin
        case (fb_mode)
            2'd0:    dot = px[9:1];
            2'd1:    dot = px_x683[18:10];
            default: dot = px[8:0];
        endcase
    end

    always_comb begin
        if (in_pic)
            fb_addr = {drawY[8:1], dot};
        else
            fb_addr = 17'd0;
    end

    //frame buffer data is 2 clocks late so delay everything else too
    always_ff @(posedge clk) begin
        if (reset) begin
            hs_d  <= 2'b11;
            vs_d  <= 2'b11;
            de_d  <= 2'b00;
            pic_d <= 2'b00;
        end
        else begin
            hs_d  <= {hs_d[0], hs};
            vs_d  <= {vs_d[0], vs};
            de_d  <= {de_d[0], de};
            pic_d <= {pic_d[0], in_pic};
        end
    end

    assign hsync = hs_d[1];
    assign vsync = vs_d[1];
    assign vde   = de_d[1];

    //9 bit color is GGGRRRBBB, stretch each 3 bit value to 4 bits
    always_comb begin
        if (pic_d[1] && de_d[1]) begin
            green = {fb_data[8:6], fb_data[8]};
            red   = {fb_data[5:3], fb_data[5]};
            blue  = {fb_data[2:0], fb_data[2]};
        end
        else begin
            green = 4'd0;
            red   = 4'd0;
            blue  = 4'd0;
        end
    end

endmodule
