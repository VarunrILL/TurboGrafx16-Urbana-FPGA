//------------------------------------------------------------------------------
// huc6280.sv
//
// The complete HuC6280 chip
//
// System bus
//   bus_addr : 21-bit physical address, stable for the whole bus cycle
//   bus_rd   : the cycle is a read   (level, whole cycle)
//   bus_we   : the cycle is a write  (level, whole cycle)
//   bus_stb  : ONE-clock pulse on the last clock of the bus cycle.
//                - RAM / registers:  write when (bus_we & bus_stb & chip select)
//                - read side effects: act when (bus_rd & bus_stb & chip select)
//              The CPU samples bus_din on the same clock edge.
//   bus_din  : read data.  Block RAM (registered read) is fine: keep it
//              reading bus_addr on every clock.
//   rdy      : hold low to stretch the current bus cycle (slow memory, pause).
//
// Physical memory map (bank = bus_addr[20:13])
//   $00-$7F  HuCard ROM                    -> cs_rom
//   $F8-$FB  work RAM (8 KB, mirrored)     -> cs_ram
//   $FF      hardware page:
//              $0000-$03FF video display controller -> cs_vdc
//              $0400-$07FF video color encoder      -> cs_vce
//              $0800-$0BFF sound generator          -> cs_psg
//              $0C00-$0FFF timer            (inside this module)
//              $1000-$13FF I/O port         (inside this module)
//              $1400-$17FF interrupt control (inside this module)
//
`timescale 1ns / 1ps
module huc6280 #(
    parameter int CLK_DIV    = 6,       // clk cycles per 7.16 MHz cycle (>= 2)
    parameter bit IO_STRETCH = 1'b1,    // add the 1-cycle penalty on VDC/VCE accesses
    parameter bit REGION_PCE = 1'b0     // 0 = TurboGrafx-16, 1 = PC Engine
) (
    input  logic        clk,
    input  logic        reset,
    input  logic        rdy,

    // system bus
    output logic [20:0] bus_addr,
    output logic [7:0]  bus_dout,
    input  logic [7:0]  bus_din,
    output logic        bus_rd,
    output logic        bus_we,
    output logic        bus_stb,
    output logic        cs_rom,
    output logic        cs_ram,
    output logic        cs_vdc,
    output logic        cs_vce,
    output logic        cs_psg,

    // interrupt request lines
    input  logic        irq1,           // from the video display controller
    input  logic        irq2,           // expansion port (unused on a bare console)
    input  logic        nmi,            // not connected on the console

    // I/O
    input  logic [3:0]  k,              // joypad data, active low
    output logic [7:0]  io_out,         // bit 0 = SEL, bit 1 = CLR

    // timing
    output logic        ce_7m,          // 7.16 MHz enable for video / sound
    output logic        cpu_en,         // the CPU advances on this clock
    output logic        speed_hi,

    // debug
    output logic        sync,           // high during an opcode fetch cycle
    output logic [15:0] dbg_pc,
    output logic [7:0]  dbg_a,
    output logic [7:0]  dbg_x,
    output logic [7:0]  dbg_y,
    output logic [7:0]  dbg_s,
    output logic [7:0]  dbg_p,
    output logic [7:0]  dbg_ir,
    output logic [63:0] dbg_mpr
);

    //clock enable
    logic cpu_ce;

    huc6280_ce_gen #(.CLK_DIV(CLK_DIV)) u_ce (
        .clk      (clk),
        .reset    (reset),
        .speed_hi (speed_hi),
        .ce_7m    (ce_7m),
        .cpu_ce   (cpu_ce)
    );

    //cpu core
    logic [15:0] cpu_addr;
    logic [7:0]  cpu_dout, cpu_din;
    logic        cpu_rd, cpu_we, cpu_io_direct;
    logic        mpr_we;
    logic [7:0]  mpr_sel, mpr_wdata, mpr_rdata;
    logic        req_irq1, req_irq2, req_tiq;

    huc6280_cpu #(.HUC_MODE(1'b1)) u_cpu (
        .clk       (clk),
        .reset     (reset),
        .ce        (cpu_en),
        .addr      (cpu_addr),
        .rd        (cpu_rd),
        .we        (cpu_we),
        .dout      (cpu_dout),
        .din       (cpu_din),
        .io_direct (cpu_io_direct),
        .mpr_we    (mpr_we),
        .mpr_sel   (mpr_sel),
        .mpr_wdata (mpr_wdata),
        .mpr_rdata (mpr_rdata),
        .nmi       (nmi),
        .irq_tiq   (req_tiq),
        .irq1      (req_irq1),
        .irq2      (req_irq2),
        .speed_hi  (speed_hi),
        .sync      (sync),
        .dbg_pc    (dbg_pc),
        .dbg_a     (dbg_a),
        .dbg_x     (dbg_x),
        .dbg_y     (dbg_y),
        .dbg_s     (dbg_s),
        .dbg_p     (dbg_p),
        .dbg_ir    (dbg_ir)
    );

    //memory mapper, 16-bit logic but 21-bit in real time
    huc6280_mmu u_mmu (
        .clk       (clk),
        .reset     (reset),
        .ce        (cpu_en),
        .laddr     (cpu_addr),
        .io_direct (cpu_io_direct),
        .paddr     (bus_addr),
        .mpr_we    (mpr_we),
        .mpr_sel   (mpr_sel),
        .mpr_wdata (mpr_wdata),
        .mpr_rdata (mpr_rdata),
        .dbg_mpr   (dbg_mpr)
    );

    //address decode
    logic [7:0]  bank;
    logic [12:0] offset;
    logic        io_bank, sel_timer, sel_ioport, sel_irq;

    assign bank   = bus_addr[20:13];
    assign offset = bus_addr[12:0];

    assign cs_rom     = (bank[7] == 1'b0);                      // $00-$7F
    assign cs_ram     = (bank[7:2] == 6'b111110);               // $F8-$FB
    assign io_bank    = (bank == 8'hFF);
    assign cs_vdc     = io_bank && (offset[12:10] == 3'd0);
    assign cs_vce     = io_bank && (offset[12:10] == 3'd1);
    assign cs_psg     = io_bank && (offset[12:10] == 3'd2);
    assign sel_timer  = io_bank && (offset[12:10] == 3'd3);
    assign sel_ioport = io_bank && (offset[12:10] == 3'd4);
    assign sel_irq    = io_bank && (offset[12:10] == 3'd5);

    // Bus cycle timing
    //   A cycle normally ends on cpu_ce.  It is held when rdy = 0, and accesses
    //   to the video chips take one extra CPU cycle (as on the real console).
    logic slow_access, stretch_done;

    assign slow_access = IO_STRETCH && (cpu_rd || cpu_we) && (cs_vdc || cs_vce);

    always_ff @(posedge clk) begin
        if (reset)
            stretch_done <= 1'b0;
        else if (cpu_ce && rdy)
            stretch_done <= slow_access && !stretch_done;
    end

    assign cpu_en   = cpu_ce && rdy && (!slow_access || stretch_done);

    assign bus_dout = cpu_dout;
    assign bus_rd   = cpu_rd;
    assign bus_we   = cpu_we;
    assign bus_stb  = cpu_en && (cpu_rd || cpu_we);

    //internal peripherals
    logic       int_wr;                 // one-clock write strobe
    logic [6:0] timer_value;
    logic       tiq, tiq_ack;
    logic [2:0] irq_mask, irq_status;
    logic [7:0] ioport_rdata;

    assign int_wr = cpu_we && cpu_en;

    huc6280_timer u_timer (
        .clk     (clk),
        .reset   (reset),
        .ce_7m   (ce_7m),
        .wr      (int_wr && sel_timer),
        .a0      (offset[0]),
        .din     (cpu_dout),
        .irq_ack (tiq_ack),
        .value   (timer_value),
        .irq     (tiq)
    );

    huc6280_irq u_irq (
        .clk      (clk),
        .reset    (reset),
        .wr       (int_wr && sel_irq),
        .a        (offset[1:0]),
        .din      (cpu_dout),
        .irq2_in  (irq2),
        .irq1_in  (irq1),
        .tiq_in   (tiq),
        .mask     (irq_mask),
        .status   (irq_status),
        .tiq_ack  (tiq_ack),
        .req_irq2 (req_irq2),
        .req_irq1 (req_irq1),
        .req_tiq  (req_tiq)
    );

    huc6280_ioport #(.REGION_PCE(REGION_PCE)) u_ioport (
        .clk       (clk),
        .reset     (reset),
        .wr        (int_wr && sel_ioport),
        .din       (cpu_dout),
        .k         (k),
        .out_latch (io_out),
        .rdata     (ioport_rdata)
    );

    // Read data mux.  The timer / I/O / interrupt registers do not drive all 8
    // bits; the missing bits come from io_buf, the last byte seen on that part
    // of the bus (games rely on this).
    logic [7:0] io_buf;
    logic       sel_internal;
    logic [7:0] internal_rdata;

    assign sel_internal = cs_psg || sel_timer || sel_ioport || sel_irq;

    always_comb begin
        internal_rdata = io_buf;                            // sound registers are write-only
        if (sel_timer)
            internal_rdata = {io_buf[7], timer_value};
        else if (sel_ioport)
            internal_rdata = ioport_rdata;
        else if (sel_irq) begin
            unique case (offset[1:0])
                2'd2:    internal_rdata = {io_buf[7:3], irq_mask};
                2'd3:    internal_rdata = {io_buf[7:3], irq_status};
                default: internal_rdata = io_buf;
            endcase
        end
    end

    assign cpu_din = sel_internal ? internal_rdata : bus_din;

    always_ff @(posedge clk) begin
        if (reset)
            io_buf <= 8'hFF;
        else if (cpu_en && sel_internal) begin
            if (cpu_we)      io_buf <= cpu_dout;
            else if (cpu_rd) io_buf <= internal_rdata;
        end
    end

endmodule
