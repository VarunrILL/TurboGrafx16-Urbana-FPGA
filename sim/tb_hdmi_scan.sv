`timescale 1ns / 1ps

module tb_hdmi_scan;

    logic clk_pix = 1'b0;
    always #20 clk_pix = ~clk_pix;

    logic clk_wr = 1'b0;
    always #5 clk_wr = ~clk_wr;

    logic        reset = 1'b1;
    logic        we = 0;
    logic [16:0] waddr = 0;
    logic [8:0]  wdata = 0;
    logic [1:0]  wmode = 0;
    logic [16:0] raddr;
    logic [8:0]  rdata;
    logic [7:0]  rline;
    logic [1:0]  rmode;
    logic [3:0]  red, green, blue;
    logic        hsync, vsync, vde;

    int errors = 0;

    framebuffer fb (
        .wclk  (clk_wr),
        .we    (we),
        .waddr (waddr),
        .wdata (wdata),
        .wmode (wmode),
        .rclk  (clk_pix),
        .raddr (raddr),
        .rdata (rdata),
        .rline (rline),
        .rmode (rmode)
    );

    hdmi_scan dut (
        .clk     (clk_pix),
        .reset   (reset),
        .fb_addr (raddr),
        .fb_data (rdata),
        .fb_line (rline),
        .fb_mode (rmode),
        .red     (red),
        .green   (green),
        .blue    (blue),
        .hsync   (hsync),
        .vsync   (vsync),
        .vde     (vde)
    );

    function automatic logic [8:0] pattern(input int x, input int y);
        return 9'((x * 3) ^ (y * 5));
    endfunction

    //lines take turns at the three dot clocks: 2, 1.5 and 1 hdmi pixels per dot
    function automatic int mode_of(input int y);
        return y % 3;
    endfunction

    function automatic int dot_of(input int px, input int mode);
        if (mode == 0) return px / 2;
        if (mode == 1) return (px * 2) / 3;
        return px;
    endfunction

    function automatic logic [3:0] widen(input logic [2:0] c);
        return {c, c[2]};
    endfunction

    int sx, sy, checked;
    logic [8:0]  c;
    logic [3:0]  er, eg, eb;
    logic        vde_last, vs_last;

    initial begin
        //fill the frame buffer through its write port
        for (int y = 0; y < 240; y++) begin
            for (int x = 0; x < 512; x++) begin
                @(negedge clk_wr);
                we = 1; waddr = {8'(y), 9'(x)}; wdata = pattern(x, y); wmode = 2'(mode_of(y));
            end
        end
        @(negedge clk_wr);
        we = 0;

        reset = 0;

        //skip the vsync blip right after reset, then wait for a real one
        repeat (2) begin
            @(negedge vsync);
            @(posedge vsync);
        end

        sx = 0; sy = 0; checked = 0;
        vde_last = 0;

        //check one full frame of output pixels
        while (sy < 480) begin
            @(posedge clk_pix);
            #1;
            if (vde) begin
                if (sx >= 64 && sx < 576) begin
                    c  = pattern(dot_of(sx - 64, mode_of(sy / 2)), sy / 2);
                    eg = widen(c[8:6]);
                    er = widen(c[5:3]);
                    eb = widen(c[2:0]);
                end
                else begin
                    eg = 0; er = 0; eb = 0;
                end
                if (red !== er || green !== eg || blue !== eb) begin
                    if (errors < 10)
                        $display("FAIL: pixel (%0d, %0d) got %h%h%h, expected %h%h%h", sx, sy, red, green, blue, er, eg, eb);
                    errors++;
                end
                checked++;
                sx++;
            end
            if (vde_last && !vde) begin
                if (sx != 640) begin
                    $display("FAIL: line %0d had %0d visible pixels", sy, sx);
                    errors++;
                end
                sx = 0;
                sy++;
            end
            vde_last = vde;
        end

        if (checked != 640 * 480) begin
            $display("FAIL: checked %0d pixels, expected %0d", checked, 640 * 480);
            errors++;
        end

        if (errors == 0) $display("PASS: hdmi_scan, %0d pixels checked", checked);
        else             $display("FAIL: hdmi_scan, %0d error(s)", errors);
        $finish;
    end

endmodule
