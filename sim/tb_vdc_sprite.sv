`timescale 1ns / 1ps

//sprites checked dot by dot against a model of the sat and patterns
module tb_vdc_sprite;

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

    localparam int SAT_ADDR = 16'h7F00;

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

    task automatic bus_read(input logic [1:0] a, output logic [7:0] d);
        @(negedge clk);
        cs = 1; rd = 1; we = 0; addr = a;
        repeat (5) @(negedge clk);
        stb = 1;
        d = dout;
        @(negedge clk);
        cs = 0; rd = 0; stb = 0;
    endtask

    task automatic set_reg(input logic [4:0] r, input logic [15:0] v);
        bus_write(2'd0, {3'd0, r});
        bus_write(2'd2, v[7:0]);
        bus_write(2'd3, v[15:8]);
    endtask

    //the sat the model uses, copied when the tb expects the vdc to copy it
    logic [15:0] satm [0:255];
    logic [8:0]  frame [0:239][0:255];

    task automatic take_sat();
        for (int i = 0; i < 256; i++)
            satm[i] = dut.vram.mem[SAT_ADDR + i];
    endtask

    task automatic put_sprite(input int n, input int y, input int x, input int pat, input logic [15:0] attr);
        dut.vram.mem[SAT_ADDR + 4 * n + 0] = 16'(y);
        dut.vram.mem[SAT_ADDR + 4 * n + 1] = 16'(x);
        dut.vram.mem[SAT_ADDR + 4 * n + 2] = 16'(pat << 1);
        dut.vram.mem[SAT_ADDR + 4 * n + 3] = attr;
    endtask

    task automatic clear_sat();
        for (int i = 0; i < 256; i++)
            dut.vram.mem[SAT_ADDR + i] = 16'd0;
    endtask

    function automatic logic [8:0] bg_model(input int x, input int y);
        int v, u, tile, b;
        logic [15:0] bat, p01, p23;
        logic [3:0] c;
        v = y & 255;
        u = x & 255;
        bat = dut.vram.mem[(v >> 3) * 32 + (u >> 3)];
        tile = bat[11:0];
        p01 = dut.vram.mem[(tile * 16 + (v & 7)) & 32'h7FFF];
        p23 = dut.vram.mem[(tile * 16 + 8 + (v & 7)) & 32'h7FFF];
        b = 7 - (u & 7);
        c = {p23[8 + b], p23[b], p01[8 + b], p01[b]};
        return {1'b0, bat[15:12], c};
    endfunction

    //sprite line model: up to 16 cells, first opaque cnum wins
    logic [8:0] sline [0:511];
    bit         s_ovf, s_col;

    task automatic sprite_line(input int py);
        int r, cnt, y, x, h, dy, dyf, pat, prow, cnum, sx, line, nc, bitn, pos;
        logic [15:0] w3, pw [0:3];
        logic [3:0] c;
        bit zero_here [0:511];
        bit other_here [0:511];
        for (int i = 0; i < 512; i++) begin
            sline[i] = 9'd0;
            zero_here[i] = 0;
            other_here[i] = 0;
        end
        r = (64 + py) & 1023;
        cnt = 0;
        for (int i = 0; i < 64; i++) begin
            y  = satm[4 * i] & 1023;
            x  = satm[4 * i + 1] & 1023;
            pat = (satm[4 * i + 2] >> 1) & 1023;
            w3 = satm[4 * i + 3];
            case (w3[13:12])
                2'd0:    h = 16;
                2'd1:    h = 32;
                default: h = 64;
            endcase
            dy = (r - y) & 1023;
            if (dy >= h) continue;
            dyf = w3[15] ? h - 1 - dy : dy;
            if (w3[8]) pat = pat & ~1;
            if (h == 32) pat = pat & ~2;
            if (h == 64) pat = pat & ~6;
            prow = pat + (dyf >> 4) * 2;
            line = dyf & 15;
            nc = w3[8] ? 2 : 1;
            for (int k = 0; k < nc; k++) begin
                if (cnt == 16) begin
                    s_ovf = 1;
                    break;
                end
                cnt++;
                if (nc == 2)
                    cnum = (w3[11] ? (k == 0 ? prow + 1 : prow) : (k == 0 ? prow : prow + 1));
                else
                    cnum = prow;
                sx = x - 32 + 16 * k;
                for (int p = 0; p < 4; p++)
                    pw[p] = dut.vram.mem[(cnum * 64 + line + 16 * p) & 32'h7FFF];
                for (int j = 0; j < 16; j++) begin
                    bitn = w3[11] ? j : 15 - j;
                    c = {pw[3][bitn], pw[2][bitn], pw[1][bitn], pw[0][bitn]};
                    pos = sx + j;
                    if (c == 4'd0 || pos < 0 || pos >= 512) continue;
                    if (i == 0) zero_here[pos] = 1;
                    else        other_here[pos] = 1;
                    if (sline[pos][3:0] == 4'd0)
                        sline[pos] = {w3[7], w3[3:0], c};
                end
            end
        end
        for (int i = 0; i < 512; i++)
            if (zero_here[i] && other_here[i]) s_col = 1;
    endtask

    function automatic logic [8:0] mix(input logic [8:0] bg, input logic [8:0] sp, input bit bg_on);
        if (bg_on) begin
            if (sp[3:0] != 0 && (sp[8] || bg[3:0] == 0)) return {1'b1, sp[7:0]};
            if (bg[3:0] == 0) return 9'h000;
            return bg;
        end
        if (sp[3:0] != 0) return {1'b1, sp[7:0]};
        return 9'h100;
    endfunction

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

    task automatic compare(input string what, input bit bg_on);
        int bad;
        logic [8:0] want;
        bad = 0;
        s_ovf = 0;
        s_col = 0;
        for (int y = 0; y < 240; y++) begin
            sprite_line(y);
            for (int x = 0; x < 256; x++) begin
                want = mix(bg_on ? bg_model(x, y) : 9'h000, sline[x], bg_on);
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

    task automatic check_flags(input string what, input bit want_or, input bit want_cr);
        logic [7:0] st;
        bus_read(2'd0, st);
        if (st[1] !== want_or || st[0] !== want_cr) begin
            $display("FAIL: %s: status %02h, overflow %0d collision %0d expected", what, st, want_or, want_cr);
            errors++;
        end
        else begin
            $display("ok:   %s: status %02h", what, st);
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

    logic [7:0] st;
    int seed;

    initial begin
        seed = 6270;
        for (int i = 0; i < 32768; i++)
            dut.vram.mem[i] = 16'($urandom(seed + i));
        for (int i = 0; i < 1024; i++)
            dut.vram.mem[i][11] = 1'b0;

        //pattern 0x1F0 solid color 15, pattern 0x1F1 solid color 1
        for (int i = 0; i < 64; i++) begin
            dut.vram.mem[16'h7C00 + i] = 16'hFFFF;
            dut.vram.mem[16'h7C40 + i] = (i < 16) ? 16'hFFFF : 16'h0000;
        end

        repeat (4) @(negedge clk);
        reset = 0;

        //background off, sprites on, overflow and collision flags on
        set_reg(5'h05, 16'h0043);
        set_reg(5'h09, 16'h0000);

        //cases 1 to 4 and 8, hand placed sprites
        clear_sat();
        put_sprite(0,  84,  42, 16'h100, 16'h0001);
        put_sprite(1, 100, 100, 16'h102, 16'h0102);
        put_sprite(2, 120, 150, 16'h104, 16'h9003);
        put_sprite(3, 160,  60, 16'h108, 16'hA904);
        put_sprite(4,  90, 200, 16'h110, 16'h0805);
        put_sprite(5, 200, 200, 16'h111, 16'h0006);
        put_sprite(6, 204, 206, 16'h112, 16'h0007);
        put_sprite(7, 230,  20, 16'h113, 16'h0008);
        put_sprite(8, 240, 282, 16'h114, 16'h0109);
        put_sprite(9,  56, 120, 16'h116, 16'h000A);
        put_sprite(10, 296, 180, 16'h117, 16'h100B);
        take_sat();
        set_reg(5'h13, SAT_ADDR);
        bus_read(2'd0, st);
        grab_frame();
        for (int i = 0; i < 256; i++)
            if (dut.spr.sat[i] !== satm[i]) begin
                $display("FAIL: sat copy word %0d is %04h, expected %04h", i, dut.spr.sat[i], satm[i]);
                errors++;
                break;
            end
        compare("cases 1 to 4 and 8: sizes, flips, overlap, edges, background off", 0);
        check_flags("no overflow, no collision", 0, 0);
        write_ppm("spr_frame.ppm");

        //case 5, same sprites over a busy background, half of them behind it
        for (int n = 0; n < 11; n += 2)
            dut.vram.mem[SAT_ADDR + 4 * n + 3][7] = 1'b1;
        take_sat();
        set_reg(5'h13, SAT_ADDR);
        set_reg(5'h05, 16'h00C3);
        grab_frame();
        compare("case 5: priority against the background", 1);

        //case 6, 9 sprites 32 wide on one line is 18 cells
        set_reg(5'h05, 16'h0043);
        clear_sat();
        for (int n = 0; n < 9; n++)
            put_sprite(n, 150, 32 + 32 * n, 16'h120 + 2 * n, 16'h0100 | 16'(n));
        take_sat();
        set_reg(5'h13, SAT_ADDR);
        grab_frame();
        bus_read(2'd0, st);
        grab_frame();
        compare("case 6: 18 cells on a line, 16 drawn", 0);
        check_flags("overflow flag", 1, 0);

        //case 7, sprite 1 on top of sprite 0
        clear_sat();
        put_sprite(0, 100, 100, 16'h1F0, 16'h0001);
        put_sprite(1, 108, 108, 16'h1F1, 16'h0002);
        take_sat();
        set_reg(5'h13, SAT_ADDR);
        grab_frame();
        bus_read(2'd0, st);
        grab_frame();
        compare("case 7: two solid sprites", 0);
        check_flags("collision flag", 0, 1);

        //case 9, change the sat in vram without asking for a copy
        dut.vram.mem[SAT_ADDR + 1] = 16'd180;
        grab_frame();
        compare("case 9a: no dvssr write, old sat still used", 0);
        set_reg(5'h0F, 16'h0010);
        take_sat();
        grab_frame();
        compare("case 9b: dcr bit 4, sat copied every frame", 0);
        set_reg(5'h0F, 16'h0000);

        //case 10, 64 random sprites over the background
        for (int i = 0; i < 64; i++) begin
            put_sprite(i, 40 + ($urandom(seed + 1000 + i) % 280), $urandom(seed + 2000 + i) % 320,
                       $urandom(seed + 3000 + i) % 1024, 16'($urandom(seed + 4000 + i)));
        end
        take_sat();
        set_reg(5'h13, SAT_ADDR);
        set_reg(5'h05, 16'h00C3);
        grab_frame();
        compare("case 10: 64 random sprites", 1);

        if (errors == 0) $display("PASS: vdc_sprite, 10 cases, 0 mismatches");
        else             $display("FAIL: vdc_sprite, %0d mismatches", errors);
        $finish;
    end

endmodule
