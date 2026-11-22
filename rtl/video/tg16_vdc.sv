`timescale 1ns / 1ps

//huc6270 video display controller
module tg16_vdc (
    input  logic        clk,
    input  logic        reset,

    //cpu bus
    input  logic        cs,
    input  logic        rd,
    input  logic        we,
    input  logic        stb,
    input  logic [1:0]  addr,
    input  logic [7:0]  din,
    output logic [7:0]  dout,
    output logic        irq,

    //timing from the vce
    input  logic        dot_en,
    input  logic        hsync_n,
    input  logic        vsync_n,

    //pixel to the vce, changes right after dot_en
    output logic [8:0]  pixel
);

    logic [14:0] a_addr, b_addr, bg_addr, spr_addr;
    logic        a_we;
    logic [15:0] a_wdata, a_rdata, b_rdata;

    logic [15:0] cr, hsr, hdr, vpr, dvssr;
    logic [9:0]  rcr, bxr;
    logic [8:0]  byr, vdw;
    logic [7:0]  mwr, vcr;
    logic [4:0]  dcr;
    logic        byr_wr, satb_pend, satb_take;
    logic        ev_vd, ev_rr, ev_ds, ev_or, ev_cr;

    logic        dot_pic, pre_hdw, line_start, first_line, next_pic;
    logic        line_latch, latch_first;
    logic [9:0]  pic_x, next_raster;

    logic        bg_req, spr_req;
    logic [7:0]  bg_pix;
    logic [8:0]  spr_pix;

    vdc_vram vram (
        .clk     (clk),
        .a_addr  (a_addr),
        .a_we    (a_we),
        .a_wdata (a_wdata),
        .a_rdata (a_rdata),
        .b_addr  (b_addr),
        .b_rdata (b_rdata)
    );

    vdc_regs regs (
        .clk       (clk),
        .reset     (reset),
        .cs        (cs),
        .rd        (rd),
        .we        (we),
        .stb       (stb),
        .addr      (addr),
        .din       (din),
        .dout      (dout),
        .irq       (irq),
        .a_addr    (a_addr),
        .a_we      (a_we),
        .a_wdata   (a_wdata),
        .a_rdata   (a_rdata),
        .cr        (cr),
        .rcr       (rcr),
        .bxr       (bxr),
        .byr       (byr),
        .byr_wr    (byr_wr),
        .mwr       (mwr),
        .hsr       (hsr),
        .hdr       (hdr),
        .vpr       (vpr),
        .vdw       (vdw),
        .vcr       (vcr),
        .dcr       (dcr),
        .dvssr     (dvssr),
        .satb_pend (satb_pend),
        .satb_take (satb_take),
        .ev_vd     (ev_vd),
        .ev_rr     (ev_rr),
        .ev_ds     (ev_ds),
        .ev_or     (ev_or),
        .ev_cr     (ev_cr)
    );

    vdc_timing timing (
        .clk         (clk),
        .reset       (reset),
        .dot_en      (dot_en),
        .hsync_n     (hsync_n),
        .vsync_n     (vsync_n),
        .hsr         (hsr),
        .hdr         (hdr),
        .vpr         (vpr),
        .vdw         (vdw),
        .rcr         (rcr),
        .dot_pic     (dot_pic),
        .pic_x       (pic_x),
        .pre_hdw     (pre_hdw),
        .rcr_hit     (ev_rr),
        .line_latch  (line_latch),
        .latch_first (latch_first),
        .line_start  (line_start),
        .first_line  (first_line),
        .vblank      (ev_vd),
        .next_pic    (next_pic),
        .next_raster (next_raster),
        .raster      ()
    );

    vdc_bg bg (
        .clk        (clk),
        .reset      (reset),
        .dot_en     (dot_en),
        .dot_pic    (dot_pic),
        .pre_hdw     (pre_hdw),
        .line_latch  (line_latch),
        .latch_first (latch_first),
        .bxr        (bxr),
        .byr        (byr),
        .byr_wr     (byr_wr),
        .mwr        (mwr),
        .b_req      (bg_req),
        .b_addr     (bg_addr),
        .b_rdata    (b_rdata),
        .bg_pix     (bg_pix)
    );

    vdc_sprite spr (
        .clk         (clk),
        .reset       (reset),
        .dot_en      (dot_en),
        .dot_pic     (dot_pic),
        .pic_x       (pic_x),
        .spr_pix     (spr_pix),
        .line_start  (line_start),
        .vblank      (ev_vd),
        .next_pic    (next_pic),
        .next_raster (next_raster),
        .satb_pend   (satb_pend),
        .satb_auto   (dcr[4]),
        .dvssr       (dvssr),
        .satb_take   (satb_take),
        .b_req       (spr_req),
        .b_addr      (spr_addr),
        .b_gnt       (~bg_req),
        .b_rdata     (b_rdata),
        .ev_ds       (ev_ds),
        .ev_or       (ev_or),
        .ev_cr       (ev_cr)
    );

    //port b, background first
    assign b_addr = bg_req ? bg_addr : spr_addr;

    //picture flag and layer enables for the dot now on the output
    logic pic_q, bg_on, spr_on;

    always_ff @(posedge clk) begin
        if (reset) begin
            pic_q  <= 1'b0;
            bg_on  <= 1'b0;
            spr_on <= 1'b0;
        end
        else begin
            if (dot_en)
                pic_q <= dot_pic;
            if (line_latch) begin
                bg_on  <= cr[7];
                spr_on <= cr[6];
            end
        end
    end

    vdc_mix mix (
        .pic     (pic_q),
        .bg_on   (bg_on),
        .spr_on  (spr_on),
        .bg_pix  (bg_pix),
        .spr_pix (spr_pix),
        .pixel   (pixel)
    );

endmodule
