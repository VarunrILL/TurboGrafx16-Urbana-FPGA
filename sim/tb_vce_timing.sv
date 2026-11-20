`timescale 1ns / 1ps

module tb_vce_timing;

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;
    logic        dot_en, hsync_n, vsync_n, fb_we;
    logic [9:0]  dot_x;
    logic [8:0]  line_y;
    logic [7:0]  fb_x, fb_y;
    logic [15:0] fb_addr;

    int errors = 0;

    vce_timing dut (
        .clk      (clk),
        .reset    (reset),
        .dot_mode (2'd0),
        .dot_en   (dot_en),
        .hsync_n  (hsync_n),
        .vsync_n  (vsync_n),
        .dot_x    (dot_x),
        .line_y   (line_y),
        .fb_we    (fb_we),
        .fb_x     (fb_x),
        .fb_y     (fb_y),
        .fb_addr  (fb_addr)
    );

    int clk_count, line_clks, hs_low, dots, max_dots;
    int lines, vs_lines, writes;
    logic [15:0] first_addr, last_addr;
    logic hs_last, vs_last;

    initial begin
        repeat (4) @(posedge clk);
        reset = 0;

        //skip to the start of a frame
        @(negedge vsync_n);

        clk_count = 0; line_clks = 0; hs_low = 0; dots = 0; max_dots = 0;
        lines = 0; vs_lines = 0; writes = 0;
        hs_last = 0; vs_last = 0;
        first_addr = 16'hFFFF; last_addr = 0;

        //measure one whole frame
        do begin
            @(posedge clk);
            #1;
            clk_count++;
            if (!hsync_n) hs_low++;
            if (dot_en) dots++;
            if (fb_we) begin
                if (writes == 0) first_addr = fb_addr;
                last_addr = fb_addr;
                writes++;
            end
            if (dut.hcnt == 0) begin
                lines++;
                if (!vsync_n) vs_lines++;
            end
        end while (!(dut.hcnt == 0 && dut.vcnt == 0));

        if (clk_count != 2730 * 263) begin
            $display("FAIL: frame is %0d clocks, expected %0d", clk_count, 2730 * 263);
            errors++;
        end
        if (lines != 263) begin
            $display("FAIL: %0d lines per frame, expected 263", lines);
            errors++;
        end
        if (hs_low != 474 * 263) begin
            $display("FAIL: hsync low for %0d clocks per frame, expected %0d", hs_low, 474 * 263);
            errors++;
        end
        if (vs_lines != 3) begin
            $display("FAIL: vsync low for %0d lines, expected 3", vs_lines);
            errors++;
        end
        if (dots != 342 * 263) begin
            $display("FAIL: %0d dots per frame, expected %0d", dots, 342 * 263);
            errors++;
        end
        if (writes != 256 * 240) begin
            $display("FAIL: %0d frame buffer writes, expected %0d", writes, 256 * 240);
            errors++;
        end
        if (first_addr != 16'h0000 || last_addr != 16'hEFFF) begin
            $display("FAIL: frame buffer addresses ran %04h to %04h", first_addr, last_addr);
            errors++;
        end

        if (errors == 0) $display("PASS: vce_timing, %0d clocks per frame, %0d writes", clk_count, writes);
        else             $display("FAIL: vce_timing, %0d error(s)", errors);
        $finish;
    end

endmodule
