/*This file was written as a mix of manual with AI guidance as well as portions of the code being written completely by AI. Primarly AI was used to properly
initialize clocks due to some of the notation and syntax in the way that those submodules must be initalized. Guidance was used by asking AI which variables
needed to be intialized in this file using assignments, or if they needed to be in a flip flop or combinational block instead. 


Note that for the CPU, for parts that were written manually we used the software implementation of this emulator that is a public Github repo as reference.
This documentation is linked in the lab report, our main job was to properly convert the software implemenatation into a hardware implementation.
*/
`timescale 1ns / 1ps

//huc6280
//this is the whole cpu chip, 
//wires  the cpu core, mapper, timer, interrupt controller and io port 
//also does the address decode

//bus signals
//bus_addr: 21 bit address, stays same for whole cycle
//bus_rd / bus_we: stay high for whole cycle
//bus_stb: one clock pulse on last clock of the cycle
//Note: memory writes when bus_we and bus_stb and chip select are high
//the cpu reads bus_din on that same clock
//rdy low makes cycle longer

//memory map by bank (bus_addr[20:13])
//x00 to x7F  game rom       cs_rom
//xF8 to xFB  work ram       cs_ram
//xFF         hardware page
//            x0000 vdc        cs_vdc
//            x0400 vce        cs_vce
//            x0800 psg        cs_psg
//            x0C00 timer      inside this module
//            x1000 io port    inside this module
//            x1400 interrupts inside this module

module huc6280 #(
    parameter CLK_DIV    = 6,            //# of clocks per 7.16 MHz cycle
    parameter IO_STRETCH = 1'b1,         //vdc and vce accesses take an extra cycle
    parameter REGION_PCE = 1'b0          //0 is tg16, 1 is pc engine
) (
    input  logic        clk,             
    input  logic        reset,           
    input  logic        rdy,             

    //bus
    output logic [20:0] bus_addr,        //address
    output logic [7:0]  bus_dout,        //write data
    input  logic [7:0]  bus_din,         //read data
    output logic        bus_rd,          
    output logic        bus_we,          
    output logic        bus_stb,         
    output logic        cs_rom,          //chip select
    output logic        cs_ram,
    output logic        cs_vdc,
    output logic        cs_vce,
    output logic        cs_psg,

    //interrupts
    input  logic        irq1,            //from vdc
    input  logic        irq2,            
    input  logic        nmi,            

    //io ports
    input  logic [3:0]  k,               //joypad lines
    output logic [7:0]  io_out,          //bit 0 SEL, bit 1 CLR

    //timing
    output logic        ce_7m,           //7.16 MHz enable for video and sound
    output logic        cpu_en,          //cpu moves on this clock
    output logic        speed_hi,        

    //debugging
    output logic        sync,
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
    logic cpu_ce;                        //cpu cycle enabled before rdy and stretch

    huc6280_ce_gen #(.CLK_DIV(CLK_DIV)) u_ce (
        .clk      (clk),
        .reset    (reset),
        .speed_hi (speed_hi),
        .ce_7m    (ce_7m),
        .cpu_ce   (cpu_ce)
    );

    //cpu signals
    logic [15:0] cpu_addr;               //address
    logic [7:0]  cpu_dout;               //write data
    logic [7:0]  cpu_din;                //read data
    logic        cpu_rd, cpu_we;         //read and write enable
    logic        cpu_io_direct;          
    logic        mpr_we;                 
    logic [7:0]  mpr_sel;                
    logic [7:0]  mpr_wdata;              
    logic [7:0]  mpr_rdata;              
    logic        req_irq1, req_irq2, req_tiq;    //interrupts after mask

    //cpu core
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

    //memory map, 16 bit logical to 21 bit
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

    //address decoder
    logic [7:0]  bank;                   
    logic [12:0] offset;                 //address inside the bank
    logic        io_bank;                //bank xFF
    logic        sel_timer, sel_ioport, sel_irq;

    assign bank   = bus_addr[20:13];
    assign offset = bus_addr[12:0];

    assign cs_rom     = (bank[7] == 1'b0);                   //x00 to x7F
    assign cs_ram     = (bank[7:2] == 6'b111110);            //xF8 to xFB
    assign io_bank    = (bank == 8'hFF);                     //xFF
    assign cs_vdc     = io_bank && (offset[12:10] == 3'd0);  //x0000
    assign cs_vce     = io_bank && (offset[12:10] == 3'd1);  //x0400
    assign cs_psg     = io_bank && (offset[12:10] == 3'd2);  //x0800
    assign sel_timer  = io_bank && (offset[12:10] == 3'd3);  //x0C00
    assign sel_ioport = io_bank && (offset[12:10] == 3'd4);  //x1000
    assign sel_irq    = io_bank && (offset[12:10] == 3'd5);  //x1400

    
    logic slow_access;                   //this cycle needs the extra cycle
    logic stretch_done;                  //extra cycle done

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
    assign bus_stb  = cpu_en && (cpu_rd || cpu_we);  //last clock of read or write

    
    logic       int_wr;                  //write strobe
    logic [6:0] timer_value;             //timer count
    logic       tiq;                     //timer interrupt
    logic       tiq_ack;                 //clear timer interrupt
    logic [2:0] irq_mask, irq_status;    //interrupt registers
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


    logic [7:0] io_buf;                  //last byte on internal bus
    logic       sel_internal;            
    logic [7:0] internal_rdata;          

    assign sel_internal = cs_psg || sel_timer || sel_ioport || sel_irq;

    always_comb begin
        internal_rdata = io_buf;                             //psg can't be read
        if (sel_timer) begin
            internal_rdata = {io_buf[7], timer_value};       //timer counter
        end
        else if (sel_ioport) begin
            internal_rdata = ioport_rdata;                   //joypad
        end
        else if (sel_irq) begin
            if (offset[1:0] == 2'd2)
                internal_rdata = {io_buf[7:3], irq_mask};    
            else if (offset[1:0] == 2'd3)
                internal_rdata = {io_buf[7:3], irq_status};  
            else
                internal_rdata = io_buf;
        end
    end

    //internal reads come from chip, everything else from bus
    always_comb begin
        if (sel_internal)
            cpu_din = internal_rdata;
        else
            cpu_din = bus_din;
    end

    //keep last byte on the internal bus
    always_ff @(posedge clk) begin
        if (reset) begin
            io_buf <= 8'hFF;
        end
        else if (cpu_en && sel_internal) begin
            if (cpu_we)
                io_buf <= cpu_dout;
            else if (cpu_rd)
                io_buf <= internal_rdata;
        end
    end

endmodule
