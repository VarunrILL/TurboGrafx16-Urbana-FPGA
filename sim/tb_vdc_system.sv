`timescale 1ns / 1ps

//cpu running vdc_test.mem with the vdc, the vce and the frame buffer
module tb_vdc_system;

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;
    logic [7:0]  pad = 8'h00;

    logic [20:0] bus_addr;
    logic [7:0]  bus_dout, ext_din, vce_dout, vdc_dout;
    logic        bus_rd, bus_we, bus_stb, cs_vce, cs_vdc, vdc_irq;
    logic [7:0]  port0, port1;
    logic [15:0] pc;

    logic        dot_en, hsync_n, vsync_n;
    logic [8:0]  vdc_pixel;

    logic        fb_we;
    logic [16:0] fb_waddr;
    logic [1:0]  fb_wmode;
    logic [8:0]  fb_wdata;

    int errors = 0;

    tg16_cpu_system #(
        .ROM_FILE   ("vdc_test.mem"),
        .ROM_ADDR_W (13),
        .CLK_DIV    (6)
    ) sys (
        .clk       (clk),
        .reset     (reset),
        .run       (1'b1),
        .pad       (pad),
        .bus_addr  (bus_addr),
        .bus_dout  (bus_dout),
        .bus_rd    (bus_rd),
        .bus_we    (bus_we),
        .bus_stb   (bus_stb),
        .cs_vdc    (cs_vdc),
        .cs_vce    (cs_vce),
        .cs_psg    (),
        .ext_din   (ext_din),
        .irq1      (vdc_irq),
        .ce_7m     (),
        .cpu_en    (),
        .sync      (),
        .speed_hi  (),
        .dbg_pc    (pc),
        .dbg_a     (),
        .dbg_x     (),
        .dbg_y     (),
        .dbg_s     (),
        .dbg_p     (),
        .dbg_ir    (),
        .dbg_mpr   (),
        .io_out    (),
        .dbg_port0 (port0),
        .dbg_port1 (port1)
    );

    assign ext_din = cs_vdc ? vdc_dout : cs_vce ? vce_dout : 8'hFF;

    tg16_vdc vdc (
        .clk     (clk),
        .reset   (reset),
        .cs      (cs_vdc),
        .rd      (bus_rd),
        .we      (bus_we),
        .stb     (bus_stb),
        .addr    (bus_addr[1:0]),
        .din     (bus_dout),
        .dout    (vdc_dout),
        .irq     (vdc_irq),
        .dot_en  (dot_en),
        .hsync_n (hsync_n),
        .vsync_n (vsync_n),
        .pixel   (vdc_pixel)
    );

    tg16_vce vce (
        .clk       (clk),
        .reset     (reset),
        .cs        (cs_vce),
        .rd        (bus_rd),
        .we        (bus_we),
        .stb       (bus_stb),
        .addr      (bus_addr[2:0]),
        .din       (bus_dout),
        .dout      (vce_dout),
        .dot_en    (dot_en),
        .hsync_n   (hsync_n),
        .vsync_n   (vsync_n),
        .vdc_pixel (vdc_pixel),
        .fb_we     (fb_we),
        .fb_addr   (fb_waddr),
        .fb_data   (fb_wdata),
        .fb_mode   (fb_wmode)
    );

    framebuffer fb (
        .wclk  (clk),
        .we    (fb_we),
        .waddr (fb_waddr),
        .wdata (fb_wdata),
        .wmode (fb_wmode),
        .rclk  (clk),
        .raddr (17'd0),
        .rdata (),
        .rline (8'd0),
        .rmode ()
    );

    //what vdc_test.s should put at (x, y), palette entry n is color n
    function automatic logic [8:0] expect_dot(input int x, input int y, input bit bg_on, input int bx);
        int cx, cy, c;
        if (x >= 121 && x <= 134 && y >= 113 && y <= 126)
            return 9'h107;
        if (!bg_on)
            return 9'h100;
        cx = ((x + bx) >> 3) & 31;
        cy = (y >> 3) & 31;
        c  = (cx + cy) & 15;
        if (c == 0)
            return 9'h000;
        return 9'((cy & 15) << 4 | c);
    endfunction

    //rows 200 to 215 hold the sliding sprites, skip them
    task automatic check_frame(input string what, input bit bg_on, input int split_line);
        int bad, bx;
        logic [8:0] want, got;
        bad = 0;
        for (int y = 0; y < 240; y++) begin
            if (y >= 200 && y <= 215)
                continue;
            bx = (split_line >= 0 && y > split_line) ? 64 : 0;
            for (int x = 0; x < 256; x++) begin
                want = expect_dot(x, y, bg_on, bx);
                got  = fb.mem[{8'(y), 9'(x)}];
                if (got !== want) begin
                    if (bad < 5)
                        $display("FAIL: %s: dot (%0d, %0d) is %03h, expected %03h", what, x, y, got, want);
                    bad++;
                end
            end
        end
        if (bad == 0) $display("ok:   %s", what);
        errors += bad;
    endtask

    //count frame counter changes, then let the next frame be drawn completely
    task automatic wait_frames(input int n);
        repeat (n) @(port0);
        @(negedge vsync_n);
        @(negedge vsync_n);
    endtask

    //give up if the program stops making frames
    initial begin
        #300_000_000;
        $display("FAIL: timed out, frame count %0d, status %02h, pc %04h", port0, port1, pc);
        $finish;
    end

    initial begin
        repeat (20) @(posedge clk);
        reset = 0;

        //vblank irq reaches the cpu
        wait (port0 == 8'd3);
        $display("ok:   frame counter reached 3, vblank irq works");

        @(negedge vsync_n);
        @(negedge vsync_n);
        check_frame("tiles and sprite 0", 1, -1);

        pad = 8'h01;
        wait_frames(2);
        check_frame("button I: background off", 0, -1);

        pad = 8'h02;
        wait_frames(2);
        check_frame("button II: rcr split after line 120", 1, 120);

        pad = 8'h00;
        wait_frames(2);
        check_frame("buttons released", 1, -1);

        if (errors == 0) $display("PASS: vdc system works in simulation.");
        else             $display("FAIL: vdc system, %0d error(s)", errors);
        $finish;
    end

endmodule
