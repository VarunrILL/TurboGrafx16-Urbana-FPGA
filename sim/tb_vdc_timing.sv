`timescale 1ns / 1ps

//vce_timing driving vdc_timing, checks where the picture lands
module tb_vdc_timing;

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;
    logic        dot_en, hsync_n, vsync_n;
    logic [9:0]  dot_x;
    logic [8:0]  line_y;

    logic [15:0] hsr = 16'h0202, hdr = 16'h041F, vpr = 16'h0F02;
    logic [8:0]  vdw = 9'h0EF;
    logic [9:0]  rcr = 10'h040 + 10'd100;

    logic        dot_pic, pre_hdw, rcr_hit, line_start, first_line, vblank, next_pic;
    logic [9:0]  pic_x, next_raster, raster;

    int errors = 0;

    vce_timing vce (
        .clk      (clk),
        .reset    (reset),
        .dot_mode (2'd0),
        .dot_en   (dot_en),
        .hsync_n  (hsync_n),
        .vsync_n  (vsync_n),
        .dot_x    (dot_x),
        .line_y   (line_y),
        .fb_we    (),
        .fb_x     (),
        .fb_y     (),
        .fb_addr  ()
    );

    vdc_timing dut (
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
        .rcr_hit     (rcr_hit),
        .line_start  (line_start),
        .first_line  (first_line),
        .vblank      (vblank),
        .next_pic    (next_pic),
        .next_raster (next_raster),
        .raster      (raster)
    );

    //numbers measured over one frame
    int pic_lines, first_line_y, min_dot, max_dot, line_dots, bad_width;
    int vbl_count, vbl_line, rcr_count, rcr_line, rcr_dot, pre_bad;
    int first_raster, last_raster, last_pic_line, xbad;
    int expect_x;
    bit line_has_pic;

    task automatic measure_frame();
        pic_lines = 0; first_line_y = -1; min_dot = 9999; max_dot = -1; bad_width = 0;
        vbl_count = 0; vbl_line = -1; rcr_count = 0; rcr_line = -1; rcr_dot = -1; pre_bad = 0;
        first_raster = -1; last_raster = -1; last_pic_line = -1; xbad = 0;
        line_dots = 0; line_has_pic = 0;

        @(negedge vsync_n);
        for (int c = 0; c < 2730 * 263; c++) begin
            @(posedge clk);
            #1;
            if (line_start) begin
                if (line_has_pic) begin
                    pic_lines++;
                    if (line_dots != expect_x) bad_width++;
                end
                line_dots = 0;
                line_has_pic = 0;
            end
            if (vblank) begin
                vbl_count++;
                vbl_line = line_y;
            end
            if (rcr_hit) begin
                rcr_count++;
                rcr_line = line_y;
                rcr_dot = dot_x;
            end
            if (dot_en && dot_pic) begin
                if (!line_has_pic) begin
                    if (first_line_y < 0) begin
                        first_line_y = line_y;
                        first_raster = raster;
                    end
                    last_pic_line = line_y;
                    last_raster = raster;
                end
                if (int'(pic_x) != line_dots) xbad++;
                line_has_pic = 1;
                line_dots++;
                if (int'(dot_x) < min_dot) min_dot = dot_x;
                if (int'(dot_x) > max_dot) max_dot = dot_x;
            end
            if (pre_hdw && line_has_pic) pre_bad++;
        end
    endtask

    task automatic check(input bit cond, input string what);
        if (!cond) begin
            $display("FAIL: %s", what);
            errors++;
        end
    endtask

    int pre_dot;

    initial begin
        repeat (4) @(posedge clk);
        reset = 0;

        //case 1 to 4, default registers
        @(negedge vsync_n);
        expect_x = 256;
        measure_frame();
        check(pic_lines == 240, $sformatf("default: %0d picture lines, expected 240", pic_lines));
        check(bad_width == 0, $sformatf("default: %0d lines not 256 dots wide", bad_width));
        check(min_dot == 84 && max_dot == 339, $sformatf("default: picture dots %0d to %0d, expected 84 to 339", min_dot, max_dot));
        check(first_line_y == 20, $sformatf("default: first picture line %0d, expected 20", first_line_y));
        check(xbad == 0, "default: pic_x does not count 0, 1, 2 across the line");
        check(first_raster == 10'h040 && last_raster == 10'h12F,
              $sformatf("default: line counter %03h to %03h, expected 040 to 12F", first_raster, last_raster));
        check(vbl_count == 1 && vbl_line == 260, $sformatf("default: %0d vblank pulses, at line %0d", vbl_count, vbl_line));
        //the rcr irq comes at the end of the picture of the line before the matching line
        check(rcr_count == 1 && rcr_line == 119 && rcr_dot == 340,
              $sformatf("default: %0d rcr hits, line %0d dot %0d, expected 1 at line 119 dot 340", rcr_count, rcr_line, rcr_dot));
        check(pre_bad == 0, "default: pre_hdw inside the picture");

        //case 5, 224 line setup
        vpr = 16'h1702;
        vdw = 9'h0DF;
        @(negedge vsync_n);
        measure_frame();
        check(pic_lines == 224, $sformatf("224 lines: %0d picture lines", pic_lines));
        check(first_line_y == 28, $sformatf("224 lines: first picture line %0d, expected 28", first_line_y));

        //case 6, 24 tiles wide
        hdr = 16'h0517;
        expect_x = 192;
        @(negedge vsync_n);
        measure_frame();
        check(bad_width == 0, $sformatf("narrow: %0d lines not 192 dots wide", bad_width));

        //case 7, pre_hdw 4 dots before the picture
        hdr = 16'h041F;
        vpr = 16'h0F02;
        vdw = 9'h0EF;
        @(negedge vsync_n);
        wait (line_y == 50);
        pre_dot = -1;
        while (line_y == 50) begin
            @(posedge clk);
            #1;
            if (pre_hdw) pre_dot = dot_x;
        end
        check(pre_dot == 80, $sformatf("pre_hdw at dot %0d, expected 80", pre_dot));

        if (errors == 0) $display("PASS: vdc_timing, 256 x 240 picture at dot 84, line 20");
        else             $display("FAIL: vdc_timing, %0d error(s)", errors);
        $finish;
    end

endmodule
