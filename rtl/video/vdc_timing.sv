`timescale 1ns / 1ps

//places the vdc display window inside the vce line and frame
//a line starts when hsync_n goes high, a frame when vsync_n goes low
module vdc_timing (
    input  logic        clk,
    input  logic        reset,

    input  logic        dot_en,
    input  logic        hsync_n,
    input  logic        vsync_n,

    input  logic [15:0] hsr,
    input  logic [15:0] hdr,
    input  logic [15:0] vpr,
    input  logic [8:0]  vdw,
    input  logic [9:0]  rcr,

    //per dot, valid with dot_en
    output logic        dot_pic,
    output logic [9:0]  pic_x,
    output logic        pre_hdw,
    output logic        rcr_hit,

    //end of the picture part of a line: scroll and enables for the next line are taken here
    output logic        line_latch,
    output logic        latch_first,

    //per line, valid with line_start
    output logic        line_start,
    output logic        first_line,
    output logic        vblank,
    output logic        next_pic,
    output logic [9:0]  next_raster,

    output logic [9:0]  raster
);

    logic        hs_d, vs_d;
    logic        frame_pend;
    logic [11:0] hdot, cur_dot;
    logic [9:0]  lcnt, new_lcnt;
    logic [9:0]  new_raster;
    logic        pic_line;
    logic [9:0]  raster_nx;
    logic        latched, hdw_hit;

    logic [11:0] hds_end, hdw_end;
    logic [9:0]  vds_end, vdw_end;

    assign hds_end = 12'(({5'd0, hsr[14:8]} + 12'd1) << 3);
    assign hdw_end = hds_end + 12'(({5'd0, hdr[6:0]} + 12'd1) << 3);
    assign vds_end = 10'({5'd0, vpr[4:0]} + 10'd1) + 10'({2'd0, vpr[15:8]} + 10'd2);
    assign vdw_end = vds_end + 10'({1'b0, vdw} + 10'd1);

    assign line_start = hsync_n & ~hs_d;

    //line counter after this line start
    always_comb begin
        if (frame_pend)
            new_lcnt = 10'd0;
        else if (lcnt == 10'h3FF)
            new_lcnt = lcnt;
        else
            new_lcnt = lcnt + 10'd1;
    end

    assign first_line = (new_lcnt == vds_end);
    assign new_raster = first_line ? 10'h040 : raster + 10'd1;
    assign vblank     = line_start && (new_lcnt == vdw_end);

    assign next_pic    = (new_lcnt + 10'd1 >= vds_end) && (new_lcnt + 10'd1 < vdw_end);
    assign next_raster = (new_lcnt + 10'd1 == vds_end) ? 10'h040 : new_raster + 10'd1;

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

            if (!vsync_n && vs_d)
                frame_pend <= 1'b1;

            if (line_start) begin
                frame_pend <= 1'b0;
                lcnt       <= new_lcnt;
                raster     <= new_raster;
                raster_nx  <= next_raster;
                pic_line   <= (new_lcnt >= vds_end) && (new_lcnt < vdw_end);
            end

            if (line_start)
                latched <= 1'b0;
            else if (hdw_hit)
                latched <= 1'b1;

            if (line_start)
                hdot <= dot_en ? 12'd1 : 12'd0;
            else if (dot_en && hdot != 12'hFFF)
                hdot <= hdot + 12'd1;
        end
    end

    //dot number inside the line for the dot happening now
    assign cur_dot = line_start ? 12'd0 : hdot;

    assign dot_pic = pic_line && (cur_dot >= hds_end) && (cur_dot < hdw_end);
    assign pic_x   = 10'(cur_dot - hds_end);
    assign pre_hdw = dot_en && (cur_dot == hds_end - 12'd4);
    //once per line at the end of the picture, or at the line start if the line was too short
    assign hdw_hit     = dot_en && (cur_dot == hdw_end);
    assign line_latch  = (hdw_hit && !latched && !line_start) || (line_start && !latched);
    assign latch_first = (raster_nx == 10'h040);

    //the rcr irq comes at the same point, so the handler's writes land on the matching line + 1
    assign rcr_hit = line_latch && (raster_nx == rcr);

endmodule
