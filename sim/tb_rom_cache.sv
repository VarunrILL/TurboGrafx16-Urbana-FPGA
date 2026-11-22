`timescale 1ns / 1ps

//rom_cache + ddr3_rom_port + mig_ui_model, read like the cpu does
//one bus cycle is 6 clocks, a miss stretches it by whole bus cycles
module tb_rom_cache #(
    parameter int SEQ_KB = 256       //how much of slot 0 test 1 reads in order
);

    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic         reset = 1'b1;
    logic [19:0]  addr = 20'd0;
    logic         rd = 1'b0, cs = 1'b0;
    logic [7:0]   dout;
    logic         rdy;
    logic [2:0]   slot = 3'd0;

    logic         req, ack;
    logic [18:0]  req_line;
    logic [127:0] line_data;
    logic         miss;

    logic         ui_clk, ui_rst, calib;
    logic [26:0]  app_addr;
    logic [2:0]   app_cmd;
    logic         app_en, app_rdy;
    logic [63:0]  app_rd_data;
    logic         app_rd_data_valid, app_rd_data_end;
    int           ddr_reads;

    rom_cache cache (
        .clk        (clk),
        .reset      (reset),
        .addr       (addr),
        .rd         (rd),
        .cs         (cs),
        .dout       (dout),
        .rdy        (rdy),
        .slot       (slot),
        .req        (req),
        .req_line   (req_line),
        .ack        (ack),
        .line_data  (line_data),
        .frame      (1'b0),
        .miss_frame (),
        .miss       (miss)
    );

    ddr3_rom_port port (
        .clk               (ui_clk),
        .reset             (ui_rst),
        .init_done         (calib),
        .ld_addr           (27'd0),
        .ld_cmd            (3'b000),
        .ld_en             (1'b0),
        .app_addr          (app_addr),
        .app_cmd           (app_cmd),
        .app_en            (app_en),
        .app_rdy           (app_rdy),
        .app_rd_data       (app_rd_data),
        .app_rd_data_valid (app_rd_data_valid),
        .app_rd_data_end   (app_rd_data_end),
        .req               (req),
        .req_line          (req_line),
        .ack               (ack),
        .line_data         (line_data)
    );

    mig_ui_model ddr (
        .ui_clk              (ui_clk),
        .ui_clk_sync_rst     (ui_rst),
        .init_calib_complete (calib),
        .app_addr            (app_addr),
        .app_cmd             (app_cmd),
        .app_en              (app_en),
        .app_rdy             (app_rdy),
        .app_rd_data         (app_rd_data),
        .app_rd_data_valid   (app_rd_data_valid),
        .app_rd_data_end     (app_rd_data_end),
        .reads               (ddr_reads)
    );

    int misses = 0;
    always @(posedge clk)
        if (miss) misses++;

    int errors = 0;
    int total_reads = 0;
    int miss_wait = 0;

    //one cpu read, returns the byte and how many extra bus cycles it took
    task automatic cpu_read(input logic [19:0] a, output logic [7:0] d, output int extra);
        @(posedge clk);
        #1;
        addr = a;
        cs   = 1'b1;
        rd   = 1'b1;
        extra = 0;
        repeat (5) @(posedge clk);
        @(negedge clk);
        while (!rdy) begin
            extra++;
            repeat (6) @(negedge clk);
        end
        d = dout;
        @(posedge clk);
        #1;
        cs = 1'b0;
        rd = 1'b0;
    endtask

    task automatic check(input string what, input logic [19:0] a);
        logic [7:0] d, want;
        int extra;
        cpu_read(a, d, extra);
        want = ddr.card(slot * 1024 * 1024 + a);
        total_reads++;
        miss_wait += extra;
        if (d !== want) begin
            if (errors < 10)
                $display("FAIL: %s: slot %0d address %05h read %02h, expected %02h", what, slot, a, d, want);
            errors++;
        end
    endtask

    task automatic do_reset(input logic [2:0] new_slot);
        @(posedge clk);
        #1;
        reset = 1'b1;
        cs    = 1'b0;
        rd    = 1'b0;
        repeat (5) @(posedge clk);
        slot = new_slot;
        repeat (10) @(posedge clk);
        #1;
        reset = 1'b0;
    endtask

    int m0, r0, e0;
    int tests = 0;
    logic [19:0] ra;
    int seed = 385;

    task automatic report(input string what, input int want_misses, input int want_reads);
        int dm, dr;
        dm = misses - m0;
        dr = ddr_reads - r0;
        tests++;
        if (want_misses >= 0 && dm != want_misses) begin
            $display("FAIL: %s: %0d misses, expected %0d", what, dm, want_misses);
            errors++;
        end
        if (want_reads >= 0 && dr != want_reads) begin
            $display("FAIL: %s: %0d ddr3 reads, expected %0d", what, dr, want_reads);
            errors++;
        end
        if (errors == e0)
            $display("ok:   test %0d, %s: %0d misses, %0d ddr3 reads", tests, what, dm, dr);
    endtask

    task automatic start(input string what);
        m0 = misses;
        r0 = ddr_reads;
        e0 = errors;
        $display("test %0d: %s", tests + 1, what);
    endtask

    initial begin
        wait (calib);
        repeat (20) @(posedge clk);
        #1 reset = 1'b0;

        start($sformatf("read the first %0d KB of slot 0 in order", SEQ_KB));
        for (int a = 0; a < SEQ_KB * 1024; a++)
            check("test 1", 20'(a));
        report($sformatf("read the first %0d KB of slot 0 in order", SEQ_KB), SEQ_KB * 64, SEQ_KB * 64);

        start("read the last 4 KB again");
        for (int a = SEQ_KB * 1024 - 4096; a < SEQ_KB * 1024; a++)
            check("test 2", 20'(a));
        report("read the last 4 KB again", 0, 0);

        start("10000 random reads in slot 0");
        for (int i = 0; i < 10000; i++) begin
            seed = seed * 1103515245 + 12345;
            ra = 20'(seed >> 8);
            check("test 3", ra);
        end
        report("10000 random reads in slot 0", -1, -1);

        start("two addresses 4 KB apart, alternating");
        for (int i = 0; i < 100; i++) begin
            check("test 4", 20'h12340);
            check("test 4", 20'h13340);
        end
        report("two addresses 4 KB apart, alternating", 200, 200);

        check("test 5", 20'h00010);
        check("test 5", 20'h56550);
        start("reset clears the cache, also in the middle of a miss");
        @(posedge clk);
        #1;
        addr = 20'h55550;
        cs   = 1'b1;
        rd   = 1'b1;
        repeat (4) @(posedge clk);
        do_reset(3'd0);
        check("test 5", 20'h00010);
        check("test 5", 20'h55550);
        check("test 5", 20'h55551);
        report("reset clears the cache, also in the middle of a miss", 3, 3);

        start("slot 2 after a reset");
        do_reset(3'd2);
        for (int a = 0; a < 4096; a++)
            check("test 6", 20'(a));
        for (int i = 0; i < 10000; i++) begin
            seed = seed * 1103515245 + 12345;
            ra = 20'(seed >> 8);
            check("test 6", ra);
        end
        report("slot 2 after a reset", -1, -1);

        if (errors == 0)
            $display("PASS: rom_cache, %0d tests, 0 mismatches", tests);
        else
            $display("FAIL: rom_cache, %0d tests, %0d errors", tests, errors);
        $display("      %0d reads, %0d misses, hit rate %0.1f %%, a miss adds %0.2f cpu cycles on average",
                 total_reads, misses, 100.0 * (total_reads - misses) / total_reads, real'(miss_wait) / misses);
        $finish;
    end

endmodule
