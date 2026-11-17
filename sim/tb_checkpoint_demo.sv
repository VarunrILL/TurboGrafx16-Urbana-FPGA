//------------------------------------------------------------------------------
// tb_checkpoint_demo.sv
//
// Simulation of exactly what runs on the board for the mid-checkpoint:
// tg16_cpu_system running checkpoint_demo.mem.  The testbench plays the part
// of the MicroBlaze by changing the joypad byte, and checks that
//   - debug port 0 follows the joypad byte   (CPU reads the pad through $1000)
//   - debug port 1 counts up                 (timer interrupt is being served)
//
// Set the simulation run time to "all" (or type "run all" in the Tcl console).
// It simulates about 0.17 s of real time, so give it a minute or two in Vivado.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module tb_checkpoint_demo;

    // 42.954 MHz system clock (period 23.28 ns)
    logic clk = 1'b0;
    always #11.64 clk = ~clk;

    logic        reset = 1'b1;
    logic [7:0]  pad   = 8'h00;

    logic [20:0] bus_addr;
    logic [7:0]  bus_dout;
    logic        bus_rd, bus_we, bus_stb, cs_vdc, cs_vce, cs_psg, ce_7m;
    logic        cpu_en, sync, speed_hi;
    logic [15:0] pc;
    logic [7:0]  ra, rx, ry, rs, rp, rir, io_out, port0, port1;
    logic [63:0] mpr;

    tg16_cpu_system #(
        .ROM_FILE   ("checkpoint_demo.mem"),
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
        .ext_din   (8'hFF),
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

    int errors = 0;

    // Press a set of buttons, give the program time for a few passes of its
    // main loop (one pass is about 20 microseconds), then check debug port 0.
    task automatic press(input logic [7:0] buttons, input string name);
        pad = buttons;
        #200_000;                               // 200 us
        if (port0 !== buttons) begin
            $display("FAIL: %s: pad = %02h but the CPU reported %02h", name, buttons, port0);
            errors++;
        end else begin
            $display("ok:   %s: CPU reported %02h", name, port0);
        end
    endtask

    initial begin
        repeat (20) @(posedge clk);
        reset = 1'b0;
        #300_000;                               // let the program start up

        if (!speed_hi) begin
            $display("FAIL: the program did not switch to high speed (CSH)");
            errors++;
        end

        press(8'h00, "nothing pressed");
        press(8'h01, "button I");
        press(8'h02, "button II");
        press(8'h04, "SELECT");
        press(8'h08, "RUN");
        press(8'h10, "UP");
        press(8'h20, "RIGHT");
        press(8'h40, "DOWN");
        press(8'h80, "LEFT");
        press(8'h91, "LEFT + UP + I");
        press(8'h00, "released");

        // The tick counter goes up once every 8 timer interrupts (about 146 ms).
        $display("waiting for the timer tick counter (about 150 ms of simulated time)...");
        fork
            begin wait (port1 == 8'h01); end
            begin #400_000_000; end
        join_any

        if (port1 !== 8'h01) begin
            $display("FAIL: the timer tick counter never moved (port 1 = %02h)", port1);
            errors++;
        end else begin
            $display("ok:   timer interrupt counted, tick = %02h at %0t", port1, $time);
        end

        if (errors == 0) $display("PASS: checkpoint demo program works in simulation.");
        else             $display("FAIL: %0d error(s).", errors);
        $finish;
    end

endmodule
