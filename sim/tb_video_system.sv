`timescale 1ns / 1ps

//cpu running vce_test.mem with the vce and the frame buffer
module tb_video_system;

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic clk_pix = 1'b0;
    always #20 clk_pix = ~clk_pix;

    logic        reset = 1'b1;
    logic [7:0]  pad = 8'h00;

    logic [20:0] bus_addr;
    logic [7:0]  bus_dout, ext_din, vce_dout;
    logic        bus_rd, bus_we, bus_stb, cs_vce;
    logic [7:0]  port0, port1;

    logic        fb_we;
    logic [16:0] fb_waddr;
    logic [1:0]  fb_wmode;
    logic [8:0]  fb_wdata, fb_rdata;

    int errors = 0;

    tg16_cpu_system #(
        .ROM_FILE   ("vce_test.mem"),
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
        .cs_vdc    (),
        .cs_vce    (cs_vce),
        .cs_psg    (),
        .ext_din   (ext_din),
        .irq1      (1'b0),
        .ce_7m     (),
        .cpu_en    (),
        .sync      (),
        .speed_hi  (),
        .dbg_pc    (),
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

    assign ext_din = cs_vce ? vce_dout : 8'hFF;

    tg16_vce #(
        .H_START     (64),
        .V_START     (18),
        .USE_PATTERN (1'b1)
    ) vce (
        .clk     (clk),
        .reset   (reset),
        .cs      (cs_vce),
        .rd      (bus_rd),
        .we      (bus_we),
        .stb     (bus_stb),
        .addr    (bus_addr[2:0]),
        .din     (bus_dout),
        .dout    (vce_dout),
        .dot_en  (),
        .hsync_n (),
        .vsync_n (),
        .vdc_pixel (9'h000),
        .fb_we   (fb_we),
        .fb_addr (fb_waddr),
        .fb_data (fb_wdata),
        .fb_mode   (fb_wmode)
    );

    framebuffer fb (
        .wclk  (clk),
        .we    (fb_we),
        .waddr (fb_waddr),
        .wdata (fb_wdata),
        .wmode (fb_wmode),
        .rclk  (clk_pix),
        .raddr (17'd0),
        .rdata (fb_rdata),
        .rline (8'd0),
        .rmode ()
    );

    //look at the middle pixel of every one of the 512 cells
    task automatic check_chart(input logic [8:0] flip, input string what);
        int bad;
        logic [8:0] want, got;
        bad = 0;
        for (int row = 0; row < 16; row++) begin
            for (int col = 0; col < 32; col++) begin
                want = 9'({row[3:0], col[4:0]}) ^ flip;
                got  = fb.mem[{8'(row * 15 + 7), 9'(col * 8 + 4)}];
                if (got !== want) begin
                    if (bad < 5)
                        $display("FAIL: %s: cell (%0d, %0d) is %03h, expected %03h", what, row, col, got, want);
                    bad++;
                end
            end
        end
        if (bad == 0) $display("ok:   %s: all 512 cells correct", what);
        errors += bad;
    endtask

    initial begin
        repeat (20) @(posedge clk);
        reset = 0;

        //wait for the palette check to finish
        wait (port0 == 8'hEE);
        wait (port0 != 8'hEE);
        if (port0 !== 8'h00) begin
            $display("FAIL: palette read back had %0d mismatch(es)", port0);
            errors++;
        end
        else begin
            $display("ok:   palette read back, 0 mismatches at %0t", $time);
        end

        //two frames so the whole frame buffer is redrawn
        #34_000_000;
        check_chart(9'h000, "normal palette");

        //hold button I, the program inverts the palette
        pad = 8'h01;
        #6_000_000;
        #34_000_000;
        check_chart(9'h1FF, "inverted palette");

        if (errors == 0) $display("PASS: video system works in simulation.");
        else             $display("FAIL: video system, %0d error(s)", errors);
        $finish;
    end

endmodule
