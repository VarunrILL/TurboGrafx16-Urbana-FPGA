//------------------------------------------------------------------------------
// tb_klaus_core.sv
//
// Runs one of Klaus Dormann's 6502 / 65C02 functional test programs on the
// bare CPU core (huc6280_cpu with HUC_MODE = 0, flat 64 KB memory, no MMU).
// The test programs are self-checking: every failure ends in a "jump to self"
// trap, and so does success, at one known address.  This testbench watches
// for the program counter getting stuck and reports where.
//
// Do not simulate this module directly.  Use tb_klaus_6502 or tb_klaus_65c02
// (bottom of this file), which fill in the parameters.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module tb_klaus_core #(
    parameter               MEM_FILE   = "klaus_6502_functional_test.mem",
    parameter logic [15:0]  START_PC   = 16'h0400,
    parameter logic [15:0]  SUCCESS_PC = 16'h3469,
    parameter longint       MAX_CYCLES = 64'd400_000_000
) ();

    logic clk = 1'b0;
    logic reset = 1'b1;
    always #5 clk = ~clk;

    // ---- 64 KB of memory with combinational read ---------------------------
    logic [7:0]  mem [65536];
    logic [15:0] addr;
    logic [7:0]  dout, din;
    logic        rd, we;

    initial begin
        $readmemh(MEM_FILE, mem);
        // The test image expects the user to start it at START_PC.
        mem[16'hFFFC] = START_PC[7:0];
        mem[16'hFFFD] = START_PC[15:8];
    end

    assign din = mem[addr];
    always @(posedge clk) if (we) mem[addr] <= dout;

    // ---- device under test ---------------------------------------------------
    logic        sync, speed_hi, io_direct, mpr_we;
    logic [7:0]  mpr_sel, mpr_wdata;
    logic [15:0] pc;
    logic [7:0]  ra, rx, ry, rs, rp, rir;

    huc6280_cpu #(.HUC_MODE(1'b0)) dut (
        .clk       (clk),
        .reset     (reset),
        .ce        (1'b1),
        .addr      (addr),
        .rd        (rd),
        .we        (we),
        .dout      (dout),
        .din       (din),
        .io_direct (io_direct),
        .mpr_we    (mpr_we),
        .mpr_sel   (mpr_sel),
        .mpr_wdata (mpr_wdata),
        .mpr_rdata (8'h00),
        .nmi       (1'b0),
        .irq_tiq   (1'b0),
        .irq1      (1'b0),
        .irq2      (1'b0),
        .speed_hi  (speed_hi),
        .sync      (sync),
        .dbg_pc    (pc),
        .dbg_a     (ra),
        .dbg_x     (rx),
        .dbg_y     (ry),
        .dbg_s     (rs),
        .dbg_p     (rp),
        .dbg_ir    (rir)
    );

    // ---- watch for the program counter getting stuck --------------------------
    logic [15:0] last_fetch_pc = 16'hFFFF;
    longint      cycles = 0;
    longint      instructions = 0;

    initial begin
        repeat (4) @(posedge clk);
        reset = 1'b0;
    end

    always @(posedge clk) begin
        if (!reset) begin
            cycles <= cycles + 1;
            if (sync) begin
                instructions  <= instructions + 1;
                last_fetch_pc <= pc;
                if (pc == last_fetch_pc) begin
                    if (pc == SUCCESS_PC)
                        $display("PASS: %s reached the success trap at $%04h after %0d instructions, %0d cycles.",
                                 MEM_FILE, pc, instructions, cycles);
                    else
                        $display("FAIL: %s is stuck at $%04h (A=%02h X=%02h Y=%02h S=%02h P=%02h) after %0d instructions.",
                                 MEM_FILE, pc, ra, rx, ry, rs, rp, instructions);
                    $finish;
                end
            end
            if (cycles == MAX_CYCLES) begin
                $display("FAIL: %s timed out at PC=$%04h after %0d cycles.", MEM_FILE, pc, cycles);
                $finish;
            end
        end
    end

endmodule

//------------------------------------------------------------------------------
// Simulation tops.  Pick one of these as the simulation top module.
//------------------------------------------------------------------------------

// All documented NMOS 6502 opcodes, every addressing mode, binary and decimal.
module tb_klaus_6502;
    tb_klaus_core #(
        .MEM_FILE   ("klaus_6502_functional_test.mem"),
        .START_PC   (16'h0400),
        .SUCCESS_PC (16'h3469)
    ) t ();
endmodule

// The opcodes the 65C02 added (assembled with the undefined-opcode test off,
// because the HuC6280 uses those opcode slots for its own instructions).
module tb_klaus_65c02;
    tb_klaus_core #(
        .MEM_FILE   ("klaus_65c02_extended_test.mem"),
        .START_PC   (16'h0400),
        .SUCCESS_PC (16'h1A95)
    ) t ();
endmodule
