/* Generated with AI prompt:
Write a SystemVerilog module called hdmi_scan that reads my frame buffer out as 640 x 480 for an HDMI encoder, on a 25 MHz clock.
Use my vga_controller module (pixel_clk, reset, hs, vs, active_nblank, drawX, drawY) for the timing.
The picture is 512 wide in the middle with a 64 pixel black border on each side, and each frame buffer line is shown twice.
Output fb_addr = {line, x} and fb_line, and read back fb_data[8:0] and fb_mode[1:0]. 
Depending on fb_mode, each dot is 2, 1.5 or 1 pixels wide; for 1.5, use px * 683 >> 10 instead of a divider.
The frame buffer data comes 2 clocks late, so delay hsync, vsync and vde by 2 clocks to match.
The color is GGGRRRBBB, so turn each 3 bit color into 4 bits by copying the top bit to the bottom, and output black in the border.
*/    


`timescale 1ns / 1ps

//hdmi scan
//640 x 480 out, picture is 512 x 480 in the middle
//each console line is shown twice to get 480 lines
//a dot is 2 hdmi pixels at 5.37 MHz, 1.5 at 7.16 MHz and 1 at 10.74 MHz
//keeps the picture the same width (like a tv)

module hdmi_scan (
    input  logic        clk,         //25 MHz pixel clock
    input  logic        reset,

    //frame buffer read port
    output logic [16:0] fb_addr,     //{y, x}
    input  logic [8:0]  fb_data,     //2 clocks after the address
    output logic [7:0]  fb_line,     //line number for dot clock lookup
    input  logic [1:0]  fb_mode,

    //to hdmi_tx
    output logic [3:0]  red,
    output logic [3:0]  green,
    output logic [3:0]  blue,
    output logic        hsync,
    output logic        vsync,
    output logic        vde          //inside visible area
);

    logic [9:0]  drawX, drawY;       //from vga controller
    logic [9:0]  px;                 //x inside the picture
    logic [19:0] px_x683;            //px * 683
    logic [8:0]  dot;                //frame buffer x
    logic        hs, vs, de;
    logic        in_pic;             //inside the 512 wide picture
    logic [1:0]  hs_d, vs_d, de_d, pic_d;   //2 clock delays

    //vga controller from labs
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

    assign in_pic = (drawX >= 10'd64) && (drawX < 10'd576) && (drawY < 10'd480);   //64 pixel border each side
    assign px     = drawX - 10'd64;

    assign fb_line = drawY[8:1];                     //each line shows twice

    //px * 2 / 3 without a divider
    //px * 683 / 1024 gives the same answer for every px under 512
    assign px_x683 = px * 10'd683;

    //frame buffer x for each dot clock
    always_comb begin
        if (fb_mode == 2'd0)
            dot = px[9:1];                   //5.37 MHz, 2 pixels per dot
        else if (fb_mode == 2'd1)
            dot = px_x683[18:10];            //7.16 MHz, 1.5 pixels per dot
        else
            dot = px[8:0];                   //10.74 MHz, 1 pixel per dot
    end

    always_comb begin
        if (in_pic)
            fb_addr = {drawY[8:1], dot};
        else
            fb_addr = 17'd0;                 //border
    end

    //frame buffer data is 2 clocks late so delay syncs 2 clocks also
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

    //color is GGGRRRBBB
    //make 3 bit color into 4 bits by copying the top bit to the bottom
    always_comb begin
        if (pic_d[1] && de_d[1]) begin
            green = {fb_data[8:6], fb_data[8]};
            red   = {fb_data[5:3], fb_data[5]};
            blue  = {fb_data[2:0], fb_data[2]};
        end
        else begin
            green = 4'd0;                    //black border
            red   = 4'd0;
            blue  = 4'd0;
        end
    end

endmodule
