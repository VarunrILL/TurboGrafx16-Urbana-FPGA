`timescale 1ns / 1ps

//background layer checked dot by dot against a model of the bat and tiles
module tb_vdc_bg;

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;
    logic        cs = 0, rd = 0, we = 0, stb = 0;
    logic [1:0]  addr = 0;
    logic [7:0]  din = 0;
    logic [7:0]  dout;
    logic        irq;

    logic        dot_en, hsync_n, vsync_n, win_we;
    logic [9:0]  dot_x;
    logic [8:0]  line_y;
    logic [7:0]  win_x, win_y;
    logic [8:0]  pixel;

    int errors = 0;

    vce_timing #(
        .H_START (85),
        .V_START (20)
    ) vce (
        .clk      (clk),
        .reset    (reset),
        .dot_mode (2'd0),
        .dot_en   (dot_en),
        .hsync_n  (hsync_n),
        .vsync_n  (vsync_n),
        .dot_x    (dot_x),
        .line_y   (line_y),
        .fb_we    (win_we),
        .fb_x     (win_x),
        .fb_y     (win_y),
        .fb_addr  ()
    );

    tg16_vdc dut (
        .clk     (clk),
        .reset   (reset),
        .cs      (cs),
        .rd      (rd),
        .we      (we),
        .stb     (stb),
        .addr    (addr),
        .din     (din),
        .dout    (dout),
        .irq     (irq),
        .dot_en  (dot_en),
        .hsync_n (hsync_n),
        .vsync_n (vsync_n),
        .pixel   (pixel)
    );

    task automatic bus_write(input logic [1:0] a, input logic [7:0] d);
        @(negedge clk);
        cs = 1; we = 1; rd = 0; addr = a; din = d;
        repeat (5) @(negedge clk);
        stb = 1;
        @(negedge clk);
        cs = 0; we = 0; stb = 0;
    endtask

    task automatic set_reg(input logic [4:0] r, input logic [15:0] v);
        bus_write(2'd0, {3'd0, r});
        bus_write(2'd2, v[7:0]);
        bus_write(2'd3, v[15:8]);
    endtask

    //what the background should show at picture dot (x, y)
    function automatic logic [8:0] model(input int x, input int vrow, input int bx, input logic [7:0] mw);
        int width, height, v, u, tile;
        logic [15:0] bat, p01, p23;
        logic [3:0] c;
        int b;
        case (mw[5:4])
            2'd0:    width = 32;
            2'd1:    width = 64;
            default: width = 128;
        endcase
        height = mw[6] ? 64 : 32;
        v = vrow & (height * 8 - 1);
        u = (bx + x) & (width * 8 - 1);
        bat = dut.vram.mem[((v >> 3) * width + (u >> 3)) & 32'h7FFF];
        tile = bat[11:0];
        p01 = dut.vram.mem[(tile * 16 + (v & 7)) & 32'h7FFF];
        p23 = dut.vram.mem[(tile * 16 + 8 + (v & 7)) & 32'h7FFF];
        b = 7 - (u & 7);
        c = {p23[8 + b], p23[b], p01[8 + b], p01[b]};
        if (c == 4'd0) return 9'h000;
        return {1'b0, bat[15:12], c};
    endfunction

    //per line scroll the model should use
    int row_of [0:239];
    int bx_of  [0:239];
    logic [8:0] frame [0:239][0:255];

    //grab one frame of what the vce would store
    task automatic grab_frame();
        @(negedge vsync_n);
        @(negedge vsync_n);
        for (int c = 0; c < 2730 * 263; c++) begin
            @(posedge clk);
            #1;
            if (win_we)
                frame[win_y][win_x] = pixel;
        end
    endtask

    task automatic compare(input string what, input logic [7:0] mw, input bit bg_off);
        int bad;
        logic [8:0] want;
        bad = 0;
        for (int y = 0; y < 240; y++) begin
            for (int x = 0; x < 256; x++) begin
                want = bg_off ? 9'h100 : model(x, row_of[y], bx_of[y], mw);
                if (frame[y][x] !== want) begin
                    if (bad < 5)
                        $display("FAIL: %s: dot (%0d, %0d) is %03h, expected %03h", what, x, y, frame[y][x], want);
                    bad++;
                end
            end
        end
        if (bad == 0) $display("ok:   %s", what);
        errors += bad;
    endtask

    task automatic plain_scroll(input int bx, input int by);
        for (int y = 0; y < 240; y++) begin
            row_of[y] = by + y;
            bx_of[y]  = bx;
        end
    endtask

    task automatic write_ppm(input string name);
        int fd;
        logic [8:0] p;
        fd = $fopen(name, "w");
        $fdisplay(fd, "P3\n256 240\n7");
        for (int y = 0; y < 240; y++)
            for (int x = 0; x < 256; x++) begin
                p = frame[y][x];
                $fdisplay(fd, "%0d %0d %0d", p[5:3], p[8:6], p[2:0]);
            end
        $fclose(fd);
    endtask

    int seed;

    initial begin
        //random vram, bat tile numbers kept below 2048
        seed = 385;
        for (int i = 0; i < 32768; i++)
            dut.vram.mem[i] = 16'($urandom(seed + i));
        for (int i = 0; i < 8192; i++)
            dut.vram.mem[i][11] = 1'b0;

        repeat (4) @(negedge clk);
        reset = 0;

        set_reg(5'h05, 16'h0080);

        //case 1
        set_reg(5'h09, 16'h0000);
        set_reg(5'h07, 16'd0);
        set_reg(5'h08, 16'd0);
        plain_scroll(0, 0);
        grab_frame();
        compare("case 1: no scroll, 32 x 32 bat", 8'h00, 0);

        //case 2
        set_reg(5'h07, 16'd3);
        set_reg(5'h08, 16'd5);
        plain_scroll(3, 5);
        grab_frame();
        compare("case 2: bxr 3, byr 5", 8'h00, 0);

        //case 3
        set_reg(5'h07, 16'd250);
        set_reg(5'h08, 16'd100);
        plain_scroll(250, 100);
        grab_frame();
        compare("case 3: bxr 250, byr 100, wraps", 8'h00, 0);

        //case 4
        set_reg(5'h09, 16'h0010);
        set_reg(5'h07, 16'd300);
        set_reg(5'h08, 16'd0);
        plain_scroll(300, 0);
        grab_frame();
        compare("case 4: 64 x 32 bat, bxr 300", 8'h10, 0);

        //case 5
        set_reg(5'h09, 16'h0040);
        set_reg(5'h07, 16'd0);
        set_reg(5'h08, 16'd400);
        plain_scroll(0, 400);
        grab_frame();
        compare("case 5: 32 x 64 bat, byr 400", 8'h40, 0);

        //case 6, bxr written during picture line 50, used from line 51
        set_reg(5'h09, 16'h0000);
        set_reg(5'h07, 16'd0);
        set_reg(5'h08, 16'd0);
        for (int y = 0; y < 240; y++) begin
            row_of[y] = y;
            bx_of[y]  = (y <= 50) ? 0 : 40;
        end
        fork
            grab_frame();
            begin
                @(negedge vsync_n);
                @(negedge vsync_n);
                wait (line_y == 9'd70 && dot_x == 10'd300);
                set_reg(5'h07, 16'd40);
            end
        join
        compare("case 6: bxr 40 from line 51", 8'h00, 0);

        //case 7, byr written during picture line 50, line 51 shows byr + 1
        set_reg(5'h07, 16'd0);
        set_reg(5'h08, 16'd200);
        for (int y = 0; y < 240; y++) begin
            row_of[y] = (y <= 50) ? 200 + y : 0 + 1 + (y - 51);
            bx_of[y]  = 0;
        end
        fork
            grab_frame();
            begin
                @(negedge vsync_n);
                @(negedge vsync_n);
                wait (line_y == 9'd70 && dot_x == 10'd300);
                set_reg(5'h08, 16'd0);
            end
        join
        compare("case 7: byr 0 from line 51 shows row 1", 8'h00, 0);
        write_ppm("bg_frame.ppm");

        //case 8
        set_reg(5'h05, 16'h0000);
        grab_frame();
        compare("case 8: background off", 8'h00, 1);

        if (errors == 0) $display("PASS: vdc_bg, 8 cases, 0 mismatches");
        else             $display("FAIL: vdc_bg, %0d mismatches", errors);
        $finish;
    end

endmodule
