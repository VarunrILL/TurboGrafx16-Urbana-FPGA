//This file was written manually, it is mostly just the wrapper that 
//connects the vdc submodules together similar to how we connected the 
//vga controller, color mapper and vram together in lab 6 and 7


`timescale 1ns / 1ps

//tg16 vdc
//huc6270 video chip
//holds the 64 KB vram and draws the background and sprites
//vce gives it the timing and turns its palette numbers into colors

module tg16_vdc (
    input  logic        clk,
    input  logic        reset,

    //cpu bus
    input  logic        cs,
    input  logic        rd,
    input  logic        we,
    input  logic        stb,
    input  logic [1:0]  addr,        //x0 to x3
    input  logic [7:0]  din,
    output logic [7:0]  dout,
    output logic        irq,         //irq1 to cpu

    //timing from vce
    input  logic        dot_en,      //one pulse per dot
    input  logic        hsync_n,
    input  logic        vsync_n,

    //palette number to vce, changes right after dot_en
    output logic [8:0]  pixel
);

    //vram ports
    logic [14:0] a_addr;             //port a (cpu side)
    logic        a_we;
    logic [15:0] a_wdata;
    logic [15:0] a_rdata;
    logic [14:0] b_addr;             //port b (drawing side)
    logic [15:0] b_rdata;
    logic [14:0] bg_addr;            //address the background wants
    logic [14:0] spr_addr;           //address the sprites want

    logic [15:0] cr, hsr, hdr, vpr, dvssr;
    logic [9:0]  rcr, bxr;
    logic [8:0]  byr, vdw;
    logic [7:0]  mwr, vcr;
    logic [4:0]  dcr;
    logic        byr_wr;             //y scroll was written
    logic        satb_pend;          //sprite table copy waiting
    logic        satb_take;          //sprite table copy started

    //status events
    logic        ev_vd;              //vblank
    logic        ev_rr;              //raster compare
    logic        ev_ds;              //sprite table copy done
    logic        ev_or;              //sprite overflow
    logic        ev_cr;              //sprite 0 collision

    //timing
    logic        dot_pic;            //dot is in the picture
    logic        pre_hdw;            //picture starts in 4 dots
    logic        line_start;
    logic        first_line;
    logic        next_pic;           //next line is a picture line
    logic        line_latch;         //take the settings for next line
    logic        latch_first;        //next line is the first one
    logic [9:0]  pic_x;              //x inside picture
    logic [9:0]  next_raster;        //raster of next line

    //layers
    logic        bg_req;             //background is using port b
    logic        spr_req;            //sprites want port b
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

    //registers and cpu side of vram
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

    //where the picture sits in the line and frame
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

    //background layer
    vdc_bg bg (
        .clk         (clk),
        .reset       (reset),
        .dot_en      (dot_en),
        .dot_pic     (dot_pic),
        .pre_hdw     (pre_hdw),
        .line_latch  (line_latch),
        .latch_first (latch_first),
        .bxr         (bxr),
        .byr         (byr),
        .byr_wr      (byr_wr),
        .mwr         (mwr),
        .b_req       (bg_req),
        .b_addr      (bg_addr),
        .b_rdata     (b_rdata),
        .bg_pix      (bg_pix)
    );

    //sprite layer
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
        .satb_auto   (dcr[4]),               //copy every frame
        .dvssr       (dvssr),
        .satb_take   (satb_take),
        .b_req       (spr_req),
        .b_addr      (spr_addr),
        .b_gnt       (~bg_req),              //sprites get port b when background doesnt need it
        .b_rdata     (b_rdata),
        .ev_ds       (ev_ds),
        .ev_or       (ev_or),
        .ev_cr       (ev_cr)
    );

    //port b address, background goes first
    always_comb begin
        if (bg_req)
            b_addr = bg_addr;
        else
            b_addr = spr_addr;
    end

    //picture flag and layer enables for the dot on the output
    logic pic_q;                     //output dot is in the picture
    logic bg_on;                     //background on for this line
    logic spr_on;                    //sprites on for this line

    always_ff @(posedge clk) begin
        if (reset) begin
            pic_q  <= 1'b0;
            bg_on  <= 1'b0;
            spr_on <= 1'b0;
        end
        else begin
            if (dot_en)
                pic_q <= dot_pic;
            //enables only change between lines
            if (line_latch) begin
                bg_on  <= cr[7];
                spr_on <= cr[6];
            end
        end
    end

    //put the layers together
    vdc_mix mix (
        .pic     (pic_q),
        .bg_on   (bg_on),
        .spr_on  (spr_on),
        .bg_pix  (bg_pix),
        .spr_pix (spr_pix),
        .pixel   (pixel)
    );

endmodule
