`timescale 1ns / 1ps

//tg16 cpu system
//the cpu side of the console
//huc6280 chip, 8 KB work ram, game rom and the joypad
//the board top and the testbenches both use this so they run the same thing
//EXT_ROM = 1 means the rom comes from the ddr3 cache on rom_din and rom_rdy

module tg16_cpu_system #(
    parameter ROM_FILE   = "checkpoint_demo.mem",   //rom file when the rom is in block ram
    parameter ROM_ADDR_W = 13,                      //13 is one 8 KB bank
    parameter CLK_DIV    = 6,                       //clocks per 7.16 MHz cycle
    parameter REGION_PCE = 1'b0,                    //0 is tg16, 1 is pc engine
    parameter EXT_ROM    = 1'b0                     //1 means rom is outside
) (
    input  logic        clk,          //cpu clock, about 43 MHz
    input  logic        reset,        //reset, active high
    input  logic        run,          //1 runs the cpu, 0 freezes it

    input  logic [7:0]  pad,          //joypad buttons, 1 is pressed

    //system bus
    output logic [20:0] bus_addr,     //21 bit address
    output logic [7:0]  bus_dout,     //data from the cpu
    output logic        bus_rd,       //read
    output logic        bus_we,       //write
    output logic        bus_stb,      //one clock strobe for the access
    output logic        cs_vdc,       //video chip select
    output logic        cs_vce,       //color chip select
    output logic        cs_psg,       //sound chip select
    input  logic [7:0]  ext_din,      //read data from the video chips
    input  logic        irq1,         //interrupt from the video chip
    output logic        ce_7m,        //7.16 MHz clock enable

    //outside rom, only used when EXT_ROM = 1
    output logic        cs_rom,       //rom select
    input  logic [7:0]  rom_din,      //rom byte from the cache
    input  logic        rom_rdy,      //cache has the byte

    //debug
    output logic        cpu_en,       //cpu is doing a cycle
    output logic        sync,         //first cycle of an instruction
    output logic        speed_hi,     //cpu is in fast mode
    output logic [15:0] dbg_pc,       //registers for the hex displays
    output logic [7:0]  dbg_a,
    output logic [7:0]  dbg_x,
    output logic [7:0]  dbg_y,
    output logic [7:0]  dbg_s,
    output logic [7:0]  dbg_p,
    output logic [7:0]  dbg_ir,
    output logic [63:0] dbg_mpr,
    output logic [7:0]  io_out,       //io port bits
    output logic [7:0]  dbg_port0,    //test programs write here
    output logic [7:0]  dbg_port1
);

    logic       cs_ram;       //ram select
    logic       cpu_rdy;      //lets the cpu go
    logic [7:0] bus_din;      //data going to the cpu
    logic [7:0] ram_q;        //byte from ram
    logic [7:0] rom_q;        //byte from rom
    logic [3:0] k;            //joypad lines

    //the cpu waits when a rom read is not ready yet
    always_comb begin
        if (!run)
            cpu_rdy = 1'b0;                  //frozen
        else if (!EXT_ROM)
            cpu_rdy = 1'b1;                  //block ram rom is always ready
        else if (cs_rom && bus_rd && !rom_rdy)
            cpu_rdy = 1'b0;                  //wait for the cache
        else
            cpu_rdy = 1'b1;
    end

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

    //work ram
    tg16_ram #(.ADDR_W(13)) u_ram (
        .clk  (clk),
        .we   (bus_we && bus_stb && cs_ram),   //write on the strobe
        .addr (bus_addr[12:0]),
        .din  (bus_dout),
        .dout (ram_q)
    );

    //rom
    //outside rom just passes rom_din through
    //otherwise use a block ram loaded from ROM_FILE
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

    //pick what the cpu reads
    always_comb begin
        if (cs_rom)
            bus_din = rom_q;              //rom
        else if (cs_ram)
            bus_din = ram_q;              //ram
        else if (cs_vdc || cs_vce)
            bus_din = ext_din;            //video chips
        else
            bus_din = 8'hFF;              //nothing there
    end

    //joypad
    tg16_joypad u_pad (
        .sel     (io_out[0]),    //io port bit 0 is sel
        .clr     (io_out[1]),    //io port bit 1 is clr
        .buttons (pad),
        .k       (k)
    );

    //debug ports at $1FFFF0 and $1FFFF1
    //test programs write their results here
    always_ff @(posedge clk) begin
        if (reset) begin
            dbg_port0 <= 8'h00;
            dbg_port1 <= 8'h00;
        end
        else if (bus_we && bus_stb && bus_addr[20:1] == 20'hFFFF8) begin
            if (bus_addr[0])
                dbg_port1 <= bus_dout;    //$1FFFF1
            else
                dbg_port0 <= bus_dout;    //$1FFFF0
        end
    end

endmodule
