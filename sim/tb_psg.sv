`timescale 1ns / 1ps

//tests tg16_psg by itself, writing its registers like a game would
module tb_psg;

    logic clk = 1'b0;
    always #11.5 clk = ~clk;

    logic        reset = 1'b1;
    logic        cs = 1'b0, we = 1'b0, stb = 1'b0;
    logic [3:0]  addr = 4'd0;
    logic [7:0]  din = 8'd0;
    logic signed [15:0] left, right;

    tg16_psg dut (
        .clk   (clk),
        .reset (reset),
        .cs    (cs),
        .we    (we),
        .stb   (stb),
        .addr  (addr),
        .din   (din),
        .left  (left),
        .right (right)
    );

    int errors = 0;
    int tests  = 0;

    task automatic wr(input logic [3:0] a, input logic [7:0] d);
        @(posedge clk);
        #1;
        cs = 1'b1; we = 1'b1; stb = 1'b1; addr = a; din = d;
        @(posedge clk);
        #1;
        cs = 1'b0; we = 1'b0; stb = 1'b0;
    endtask

    task automatic psg_clocks(input int n);
        repeat (n) @(posedge clk iff dut.psg_ce);
        repeat (3) @(posedge clk);
    endtask

    task automatic check(input string what, input logic ok, input string detail);
        if (!ok) begin
            $display("FAIL: %s: %s", what, detail);
            errors++;
        end
    endtask

    //select a channel and load 32 waveform samples, square = 16 high then 16 low
    task automatic load_square(input int ch);
        wr(4'h0, 8'(ch));
        wr(4'h4, 8'h40);
        wr(4'h4, 8'h00);
        for (int i = 0; i < 32; i++)
            wr(4'h6, (i < 16) ? 8'd31 : 8'd0);
    endtask

    //psg clocks between two rising edges of left, left looked at once every psg clock
    task automatic measure_period(output int clocks);
        int n, first, found;
        logic signed [15:0] prev, cur;
        n = 0;
        found = 0;
        first = 0;
        prev = left;
        while (found < 2) begin
            @(posedge clk iff dut.psg_ce);
            n++;
            cur = left;
            if (prev <= 0 && cur > 0) begin
                if (found == 0)
                    first = n;
                else
                    clocks = n - first;
                found++;
            end
            prev = cur;
        end
    endtask

    int p, mx, mn, e0, seen_hi, seen_lo, flips;
    logic signed [15:0] last;

    initial begin
        repeat (10) @(posedge clk);
        #1 reset = 1'b0;

        //test 1: nothing on, nothing out
        tests++; e0 = errors;
        psg_clocks(200);
        check("silent at reset", left == 0 && right == 0, $sformatf("left %0d right %0d", left, right));
        if (errors == e0) $display("ok:   test 1, silent after reset");

        //test 2: pitch, period 254 is 32 * 254 psg clocks per cycle
        tests++; e0 = errors;
        wr(4'h1, 8'hFF);
        load_square(0);
        wr(4'h5, 8'hFF);
        wr(4'h2, 8'd254);
        wr(4'h3, 8'd0);
        wr(4'h4, 8'h9F);
        measure_period(p);
        check("pitch", p == 32 * 254, $sformatf("%0d psg clocks per cycle, expected %0d", p, 32 * 254));
        if (errors == e0) $display("ok:   test 2, period 254 gives %0d psg clocks per cycle (440 Hz)", p);

        //test 3: period 0 counts as 4096
        tests++; e0 = errors;
        wr(4'h2, 8'd0);
        measure_period(p);
        measure_period(p);
        check("period 0", p == 32 * 4096, $sformatf("%0d psg clocks per cycle, expected %0d", p, 32 * 4096));
        if (errors == e0) $display("ok:   test 3, period 0 plays as 4096");

        //test 4: volume, 31 = 341 per step of sample, 27 = 4 steps down = 171
        tests++; e0 = errors;
        wr(4'h2, 8'd20);
        psg_clocks(32 * 20 * 2);
        check("full volume", left == 15 * 341 || left == -16 * 341, $sformatf("left %0d, expected %0d or %0d", left, 15 * 341, -16 * 341));
        wr(4'h4, 8'h9B);
        psg_clocks(4);
        check("volume 27", left == 15 * 171 || left == -16 * 171, $sformatf("left %0d, expected %0d or %0d", left, 15 * 171, -16 * 171));
        if (errors == e0) $display("ok:   test 4, volume 31 and 27 give levels 341 and 171");

        //test 5: balance, channel left only, then main right only
        tests++; e0 = errors;
        wr(4'h4, 8'h9F);
        wr(4'h5, 8'hF0);
        psg_clocks(4);
        check("channel balance left only", right == 0 && left != 0, $sformatf("left %0d right %0d", left, right));
        wr(4'h5, 8'hFF);
        wr(4'h1, 8'h0F);
        psg_clocks(4);
        check("main balance right only", left == 0 && right != 0, $sformatf("left %0d right %0d", left, right));
        wr(4'h1, 8'hFF);
        if (errors == e0) $display("ok:   test 5, channel and main balance");

        //test 6: index reset, the next sample written goes to slot 0
        tests++; e0 = errors;
        wr(4'h4, 8'h00);
        wr(4'h4, 8'h40);
        wr(4'h4, 8'h00);
        wr(4'h6, 8'd5);
        wr(4'h4, 8'h40);
        wr(4'h4, 8'h00);
        wr(4'h2, 8'hFF);
        wr(4'h3, 8'h0F);
        wr(4'h4, 8'h9F);
        psg_clocks(4);
        check("index reset", left == (5 - 16) * 341, $sformatf("left %0d, expected %0d", left, (5 - 16) * 341));
        if (errors == e0) $display("ok:   test 6, index reset puts the next write in slot 0");

        //test 7: dda plays the last value written
        tests++; e0 = errors;
        wr(4'h4, 8'hDF);
        wr(4'h6, 8'd3);
        psg_clocks(3);
        check("dda 3", left == (3 - 16) * 341, $sformatf("left %0d, expected %0d", left, (3 - 16) * 341));
        wr(4'h6, 8'd28);
        psg_clocks(3);
        check("dda 28", left == (28 - 16) * 341, $sformatf("left %0d, expected %0d", left, (28 - 16) * 341));
        wr(4'h4, 8'h00);
        if (errors == e0) $display("ok:   test 7, dda plays the written value");

        //test 8: noise on channel 5, fastest rate, both levels show up often
        tests++; e0 = errors;
        wr(4'h0, 8'd5);
        wr(4'h5, 8'hFF);
        wr(4'h7, 8'h9F);
        wr(4'h4, 8'h9F);
        seen_hi = 0; seen_lo = 0; flips = 0;
        psg_clocks(4);
        last = left;
        for (int i = 0; i < 2000; i++) begin
            @(posedge clk iff dut.psg_ce);
            #1;
            if (left == 15 * 341)  seen_hi++;
            if (left == -16 * 341) seen_lo++;
            if (left != last) flips++;
            last = left;
        end
        check("noise levels", seen_hi > 600 && seen_lo > 600, $sformatf("%0d high, %0d low out of 2000", seen_hi, seen_lo));
        check("noise changes", flips > 600, $sformatf("%0d changes in 2000", flips));
        wr(4'h4, 8'h00);
        wr(4'h7, 8'h00);
        if (errors == e0) $display("ok:   test 8, noise: %0d high, %0d low, %0d changes in 2000 psg clocks", seen_hi, seen_lo, flips);

        //test 9: lfo mode 1, channel 1 all 31 adds 15 to channel 0's period
        tests++; e0 = errors;
        wr(4'h0, 8'd1);
        wr(4'h4, 8'h40);
        wr(4'h4, 8'h00);
        for (int i = 0; i < 32; i++)
            wr(4'h6, 8'd31);
        wr(4'h2, 8'd1);
        wr(4'h3, 8'd0);
        wr(4'h8, 8'd1);
        wr(4'h9, 8'h01);
        wr(4'h0, 8'd0);
        wr(4'h2, 8'd254);
        wr(4'h3, 8'd0);
        wr(4'h4, 8'h9F);
        measure_period(p);
        measure_period(p);
        check("lfo", p == 32 * (254 + 15), $sformatf("%0d psg clocks per cycle, expected %0d", p, 32 * (254 + 15)));
        wr(4'h9, 8'h00);
        if (errors == e0) $display("ok:   test 9, lfo moves channel 0's period by channel 1's sample");

        if (errors == 0)
            $display("PASS: psg, %0d tests, 0 errors", tests);
        else
            $display("FAIL: psg, %0d tests, %0d errors", tests, errors);
        $finish;
    end

    initial begin
        #2_000_000_000;
        $display("FAIL: timed out");
        $finish;
    end

endmodule
