//------------------------------------------------------------------------------
// tg16_cpu_system.sv
//
// The CPU side of the console, shared by the board top level and the
// simulation testbench so both run exactly the same hardware:
//
//      HuC6280 chip  +  8 KB work RAM  +  HuCard ROM (block RAM)  +  joypad
//
// With EXT_ROM = 1 the ROM is outside (the DDR3 cache) on rom_din / rom_rdy
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module tg16_cpu_system #(
    parameter         ROM_FILE   = "checkpoint_demo.mem",
    parameter int     ROM_ADDR_W = 13,      // 13 = one 8 KB bank (mirrored through $00-$7F)
    parameter int     CLK_DIV    = 6,       // clk cycles per 7.16 MHz cycle
    parameter bit     REGION_PCE = 1'b0,
    parameter bit     EXT_ROM    = 1'b0
) (
    input  logic        clk,                // 42.95 MHz when CLK_DIV = 6
    input  logic        reset,              // synchronous, active high
    input  logic        run,                // 1 = run, 0 = freeze the CPU (debug)

    input  logic [7:0]  pad,                // joypad buttons, 1 = pressed (see tg16_joypad.sv)

    // system bus
    output logic [20:0] bus_addr,
    output logic [7:0]  bus_dout,
    output logic        bus_rd,
    output logic        bus_we,
    output logic        bus_stb,
    output logic        cs_vdc,
    output logic        cs_vce,
    output logic        cs_psg,
    input  logic [7:0]  ext_din,            // read data from the video chips
    input  logic        irq1,               // interrupt request from the video chip
    output logic        ce_7m,

    //outside rom, only used when EXT_ROM = 1
    output logic        cs_rom,
    input  logic [7:0]  rom_din,
    input  logic        rom_rdy,

    // debug
    output logic        cpu_en,
    output logic        sync,
    output logic        speed_hi,
    output logic [15:0] dbg_pc,
    output logic [7:0]  dbg_a,
    output logic [7:0]  dbg_x,
    output logic [7:0]  dbg_y,
    output logic [7:0]  dbg_s,
    output logic [7:0]  dbg_p,
    output logic [7:0]  dbg_ir,
    output logic [63:0] dbg_mpr,
    output logic [7:0]  io_out,
    output logic [7:0]  dbg_port0,
    output logic [7:0]  dbg_port1
);

    logic       cs_ram, cpu_rdy;
    logic [7:0] bus_din, ram_q, rom_q;
    logic [3:0] k;

    //a rom read that misses the cache holds the cpu
    assign cpu_rdy = run && (!EXT_ROM || rom_rdy || !(cs_rom && bus_rd));

    //cpu chip
    huc6280 #(
        .CLK_DIV    (CLK_DIV),
        .IO_STRETCH (1'b1),
        .REGION_PCE (REGION_PCE)
    ) u_huc6280 (
        .clk      (clk),
        .reset    (reset),
        .rdy      (cpu_rdy),
        .bus_addr (bus_addr),
        .bus_dout (bus_dout),
        .bus_din  (bus_din),
        .bus_rd   (bus_rd),
        .bus_we   (bus_we),
        .bus_stb  (bus_stb),
        .cs_rom   (cs_rom),
        .cs_ram   (cs_ram),
        .cs_vdc   (cs_vdc),
        .cs_vce   (cs_vce),
        .cs_psg   (cs_psg),
        .irq1     (irq1),
        .irq2     (1'b0),
        .nmi      (1'b0),
        .k        (k),
        .io_out   (io_out),
        .ce_7m    (ce_7m),
        .cpu_en   (cpu_en),
        .speed_hi (speed_hi),
        .sync     (sync),
        .dbg_pc   (dbg_pc),
        .dbg_a    (dbg_a),
        .dbg_x    (dbg_x),
        .dbg_y    (dbg_y),
        .dbg_s    (dbg_s),
        .dbg_p    (dbg_p),
        .dbg_ir   (dbg_ir),
        .dbg_mpr  (dbg_mpr)
    );

    //memory, BRAM
    tg16_ram #(.ADDR_W(13)) u_ram (
        .clk  (clk),
        .we   (bus_we && bus_stb && cs_ram),
        .addr (bus_addr[12:0]),
        .din  (bus_dout),
        .dout (ram_q)
    );

    generate
        if (EXT_ROM) begin : g_ext_rom
            assign rom_q = rom_din;
        end
        else begin : g_rom
            tg16_rom #(.INIT_FILE(ROM_FILE), .ADDR_W(ROM_ADDR_W)) u_rom (
                .clk  (clk),
                .addr (bus_addr[ROM_ADDR_W-1:0]),
                .dout (rom_q)
            );
        end
    endgenerate

    // read data mux
    always_comb begin
        if      (cs_rom)           bus_din = rom_q;
        else if (cs_ram)           bus_din = ram_q;
        else if (cs_vdc || cs_vce) bus_din = ext_din;
        else                       bus_din = 8'hFF;
    end

    //simulated joypad
    tg16_joypad u_pad (
        .sel     (io_out[0]),
        .clr     (io_out[1]),
        .buttons (pad),
        .k       (k)
    );

    //debug port
    always_ff @(posedge clk) begin
        if (reset) begin
            dbg_port0 <= 8'h00;
            dbg_port1 <= 8'h00;
        end else if (bus_we && bus_stb && bus_addr[20:1] == 20'hFFFF8) begin    // $1FFFF0 / $1FFFF1
            if (bus_addr[0]) dbg_port1 <= bus_dout;
            else             dbg_port0 <= bus_dout;
        end
    end

endmodule
