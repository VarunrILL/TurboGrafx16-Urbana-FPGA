//This file was written manually, the horizontal and vertical 
//counters work the same way as the vga_controller from lab 6

//We had to edit the numbers to match the huc6270 timing 
//registers from the documentation

`timescale 1ns / 1ps

//vdc timing
//places the vdc picture inside the line and frame the vce makes
//a line starts when hsync_n goes high
//a frame starts when vsync_n goes low

module vdc_timing (
    input  logic        clk,
    input  logic        reset,

    input  logic        dot_en,      //one pulse per dot from vce
    input  logic        hsync_n,     //from vce
    input  logic        vsync_n,     //from vce

    input  logic [15:0] hsr,         //horizontal sync reg
    input  logic [15:0] hdr,         //horizontal display reg
    input  logic [15:0] vpr,         //vertical sync reg
    input  logic [8:0]  vdw,         //vertical display height
    input  logic [9:0]  rcr,         //raster compare reg

    //per dot, valid when dot_en is high
    output logic        dot_pic,     //dot is in the picture
    output logic [9:0]  pic_x,       //x inside the picture
    output logic        pre_hdw,     //4 dots before the picture, start fetching
    output logic        rcr_hit,     //raster compare interrupt

    //end of the picture part of the line
    //scroll and enables for the next line get taken here
    output logic        line_latch,
    output logic        latch_first, //next line is the first picture line

    //per line, valid when line_start is high
    output logic        line_start,
    output logic        first_line,  //this is the first picture line
    output logic        vblank,      //picture just ended
    output logic        next_pic,    //next line is a picture line
    output logic [9:0]  next_raster, //raster number of next line

    output logic [9:0]  raster       //raster number of this line
);

    logic        hs_d, vs_d;         //syncs last clock, for edges
    logic        frame_pend;         //vsync came, next line is line 0
    logic [11:0] hdot;               //dot count in the line
    logic [11:0] cur_dot;            //dot happening now
    logic [9:0]  lcnt;               //line count in the frame
    logic [9:0]  new_lcnt;           //line count after this line start
    logic [9:0]  new_raster;         //raster after this line start
    logic        pic_line;           //this line is a picture line
    logic [9:0]  raster_nx;          //raster of next line
    logic        latched;            //line_latch already happend this line
    logic        hdw_hit;            //picture just ended in this line
    logic [11:0] pic_x_full;         //cur_dot - picture start

    logic [11:0] hds_end;            //dot where the picture starts
    logic [11:0] hdw_end;            //dot where the picture ends
    logic [9:0]  vds_end;            //line where the picture starts
    logic [9:0]  vdw_end;            //line where the picture ends

    //registers count in 8 dot tiles
    assign hds_end = ({5'd0, hsr[14:8]} + 12'd1) << 3;              //(hds + 1) * 8
    assign hdw_end = hds_end + (({5'd0, hdr[6:0]} + 12'd1) << 3);   //plus (hdw + 1) * 8
    assign vds_end = ({5'd0, vpr[4:0]} + 10'd1) + ({2'd0, vpr[15:8]} + 10'd2);   //vsw + 1 + vds + 2
    assign vdw_end = vds_end + ({1'b0, vdw} + 10'd1);               //plus vdw + 1

    assign line_start = hsync_n & ~hs_d;     //rising edge of hsync_n

    //line count after this line start
    always_comb begin
        if (frame_pend)
            new_lcnt = 10'd0;                //new frame
        else if (lcnt == 10'h3FF)
            new_lcnt = lcnt;                 //stop at the top
        else
            new_lcnt = lcnt + 10'd1;
    end

    assign first_line = (new_lcnt == vds_end);

    //raster number, the first picture line is 64
    always_comb begin
        if (first_line)
            new_raster = 10'h040;
        else
            new_raster = raster + 10'd1;
    end

    assign vblank = line_start && (new_lcnt == vdw_end);    //picture is over

    //same thing one line ahead
    assign next_pic = (new_lcnt + 10'd1 >= vds_end) && (new_lcnt + 10'd1 < vdw_end);

    always_comb begin
        if (new_lcnt + 10'd1 == vds_end)
            next_raster = 10'h040;
        else
            next_raster = new_raster + 10'd1;
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            hs_d       <= 1'b1;
            vs_d       <= 1'b1;
            frame_pend <= 1'b0;
            lcnt       <= 10'h3FF;
            raster     <= 10'd0;
            raster_nx  <= 10'd0;
            latched    <= 1'b0;
            hdot       <= 12'hFFF;
            pic_line   <= 1'b0;
        end
        else begin
            hs_d <= hsync_n;
            vs_d <= vsync_n;

            //falling edge of vsync_n
            if (!vsync_n && vs_d)
                frame_pend <= 1'b1;

            if (line_start) begin
                frame_pend <= 1'b0;
                lcnt       <= new_lcnt;
                raster     <= new_raster;
                raster_nx  <= next_raster;
                pic_line   <= (new_lcnt >= vds_end) && (new_lcnt < vdw_end);
            end

            //line_latch only once per line
            if (line_start)
                latched <= 1'b0;
            else if (hdw_hit)
                latched <= 1'b1;

            //count dots in the line, stop at xFFF
            if (line_start) begin
                if (dot_en)
                    hdot <= 12'd1;
                else
                    hdot <= 12'd0;
            end
            else if (dot_en && hdot != 12'hFFF) begin
                hdot <= hdot + 12'd1;
            end
        end
    end

    //dot number for the dot happening now
    always_comb begin
        if (line_start)
            cur_dot = 12'd0;
        else
            cur_dot = hdot;
    end

    assign dot_pic    = pic_line && (cur_dot >= hds_end) && (cur_dot < hdw_end);   //in the picture
    assign pic_x_full = cur_dot - hds_end;
    assign pic_x      = pic_x_full[9:0];
    assign pre_hdw    = dot_en && (cur_dot == hds_end - 12'd4);    //4 dots early

    //once per line at the end of the picture
    //or at the line start if the line was too short to get there
    assign hdw_hit     = dot_en && (cur_dot == hdw_end);
    assign line_latch  = (hdw_hit && !latched && !line_start) || (line_start && !latched);
    assign latch_first = (raster_nx == 10'h040);

    //rcr interrupt at the same spot so the games writes show up on the next line
    assign rcr_hit = line_latch && (raster_nx == rcr);

endmodule
