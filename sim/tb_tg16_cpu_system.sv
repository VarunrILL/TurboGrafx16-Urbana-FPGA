//------------------------------------------------------------------------------
// tb_tg16_cpu_system.sv
//
// Simulation of the CPU side of the console: the same tg16_cpu_system module
// that goes on the board, running the self-checking ROM huc_test.mem.
//
// The ROM tests the HuC6280-only features (mapping registers, zero page and
// stack location, block transfers, T flag, TST, BSR, swaps, timer interrupt,
// I/O port, ST0/ST1/ST2 ...).  It writes the test number to debug port 0 and
// ends by writing $AA (pass) or $EE (fail) to debug port 1.
//
// Output
//   - a PASS / FAIL line in the Tcl console
//   - cpu_trace.log : one line per instruction (PC, opcode, registers, flags),
//     for comparing against an emulator's trace
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module tb_tg16_cpu_system;

    // 42.954 MHz system clock (period 23.28 ns)
    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;
    logic [7:0]  pad   = 8'b1010_0110;      // LEFT + RIGHT(off) ... see test 13 in huc_test.s

    logic [20:0] bus_addr;
    logic [7:0]  bus_dout;
    logic        bus_rd, bus_we, bus_stb, cs_vdc, cs_vce, cs_psg, ce_7m;
    logic        cpu_en, sync, speed_hi;
    logic [15:0] pc;
    logic [7:0]  ra, rx, ry, rs, rp, rir, io_out, port0, port1;
    logic [63:0] mpr;

    tg16_cpu_system #(
        .ROM_FILE   ("huc_test.mem"),
        .ROM_ADDR_W (13),
        .CLK_DIV    (6)
    ) dut (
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
        .cs_psg    (cs_psg),
        .ext_din   (8'h00),
        .irq1      (1'b0),
        .ce_7m     (ce_7m),
        .cpu_en    (cpu_en),
        .sync      (sync),
        .speed_hi  (speed_hi),
        .dbg_pc    (pc),
        .dbg_a     (ra),
        .dbg_x     (rx),
        .dbg_y     (ry),
        .dbg_s     (rs),
        .dbg_p     (rp),
        .dbg_ir    (rir),
        .dbg_mpr   (mpr),
        .io_out    (io_out),
        .dbg_port0 (port0),
        .dbg_port1 (port1)
    );

    //--------------------------------------------------------------------------
    // Things the ROM cannot check by itself
    //--------------------------------------------------------------------------
    // ST0 / ST1 / ST2 must write $05, $34, $12 to video chip registers 0, 2, 3
    logic [7:0] vdc_reg [4];
    int         vdc_writes = 0;
    logic       saw_low_speed = 1'b0;

    always @(posedge clk) begin
        if (bus_we && bus_stb && cs_vdc) begin
            vdc_reg[bus_addr[1:0]] <= bus_dout;
            vdc_writes             <= vdc_writes + 1;
        end
        if (!reset && port0 == 8'd17 && !speed_hi) saw_low_speed <= 1'b1;
    end

    //--------------------------------------------------------------------------
    // Instruction trace
    //--------------------------------------------------------------------------
    int     trace_file;
    longint instructions = 0;

    initial trace_file = $fopen("cpu_trace.log", "w");

    // The opcode is on the bus during the fetch cycle; sample it as the cycle ends.
    always @(posedge clk) begin
        if (!reset && cpu_en && sync) begin
            instructions <= instructions + 1;
            $fdisplay(trace_file, "%04h  %02h  A:%02h X:%02h Y:%02h S:%02h P:%02h  MPR:%016h",
                      pc, dut.u_huc6280.u_cpu.din, ra, rx, ry, rs, rp, mpr);
        end
    end

    //--------------------------------------------------------------------------
    // Run
    //--------------------------------------------------------------------------
    logic [7:0] last_test = 8'h00;

    always @(posedge clk) begin
        if (port0 != last_test) begin
            last_test <= port0;
            $display("[%0t] test %0d started", $time, port0);
        end
    end

    initial begin
        repeat (20) @(posedge clk);
        reset = 1'b0;

        // wait for the verdict (or give up after 200 ms of simulated time)
        fork
            begin
                wait (port1 == 8'hAA || port1 == 8'hEE);
            end
            begin
                #200_000_000;
            end
        join_any
        repeat (50) @(posedge clk);

        if (port1 == 8'hAA) begin
            if (vdc_writes != 3 || vdc_reg[0] != 8'h05 || vdc_reg[2] != 8'h34 || vdc_reg[3] != 8'h12)
                $display("FAIL: ST0/ST1/ST2 wrote the wrong values (%0d writes: %02h %02h %02h).",
                         vdc_writes, vdc_reg[0], vdc_reg[2], vdc_reg[3]);
            else if (!saw_low_speed)
                $display("FAIL: CSL did not switch the CPU to low speed.");
            else if (!speed_hi)
                $display("FAIL: CSH did not switch the CPU back to high speed.");
            else
                $display("PASS: all 17 HuC6280 tests passed (%0d instructions).", instructions);
        end else if (port1 == 8'hEE) begin
            $display("FAIL: test %0d failed (PC=$%04h A=%02h X=%02h Y=%02h S=%02h P=%02h).",
                     port0, pc, ra, rx, ry, rs, rp);
        end else begin
            $display("FAIL: timed out in test %0d (PC=$%04h).", port0, pc);
        end

        $fclose(trace_file);
        $finish;
    end

endmodule
