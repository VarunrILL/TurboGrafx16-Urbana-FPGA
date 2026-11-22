`timescale 1ns / 1ps

//vce regs
//registers of the color chip and the 512 color palette
//$0 control, $2 and $3 palette address, $4 and $5 palette data

module vce_regs (
    input  logic       clk,          //cpu clock
    input  logic       reset,        //reset

    //cpu bus
    input  logic       cs,           //cpu is talking to the vce
    input  logic       rd,           //read
    input  logic       we,           //write
    input  logic       stb,          //one clock strobe
    input  logic [2:0] addr,         //register number
    input  logic [7:0] din,          //data from the cpu
    output logic [7:0] dout,         //data to the cpu

    //control register
    output logic [1:0] dot_mode,     //dot clock
    output logic       grey,         //black and white mode

    //palette lookup for the dots
    input  logic [8:0] pix_index,    //palette number
    output logic [8:0] pix_color     //color, one clock later
);

    logic [7:0] ctrl;                //control register
    logic [8:0] cta;                 //palette address
    logic [8:0] pal_q;               //palette entry at cta
    logic       access;              //cpu read or write this clock
    logic       pal_we;              //write the palette
    logic [8:0] pal_wdata;           //what to write

    //512 colors of 9 bits, 3 bits each for green, red, blue
    (* ram_style = "block" *) logic [8:0] pal [0:511];

    //start all colors at black
    initial begin
        for (int i = 0; i < 512; i++)
            pal[i] = 9'd0;
    end

    assign access = cs & stb & (rd | we);

    //palette writes
    //$4 writes the low 8 bits and $5 writes bit 8
    always_comb begin
        pal_we    = 1'b0;                        //no write by default
        pal_wdata = pal_q;                       //keep the old color
        if (access & we) begin
            if (addr == 3'd4) begin
                pal_we    = 1'b1;
                pal_wdata = {pal_q[8], din};     //new low byte
            end
            else if (addr == 3'd5) begin
                pal_we    = 1'b1;
                pal_wdata = {din[0], pal_q[7:0]};    //new high bit
            end
        end
    end

    //cpu side of the palette
    always @(posedge clk) begin
        if (pal_we)
            pal[cta] <= pal_wdata;               //write
        pal_q <= pal[cta];                       //read
    end

    //drawing side of the palette
    always @(posedge clk) begin
        pix_color <= pal[pix_index];
    end

    //control and address registers
    always_ff @(posedge clk) begin
        if (reset) begin
            ctrl <= 8'h00;
            cta  <= 9'd0;
        end
        else if (access) begin
            if (we) begin
                if (addr == 3'd0)
                    ctrl <= din;                     //control
                else if (addr == 3'd2)
                    cta <= {cta[8], din};            //address low byte
                else if (addr == 3'd3)
                    cta <= {din[0], cta[7:0]};       //address high bit
            end
            //reading or writing $5 moves to the next color
            if (addr == 3'd5)
                cta <= cta + 9'd1;
        end
    end

    //reads
    always_comb begin
        if (addr == 3'd4)
            dout = pal_q[7:0];                   //low byte
        else if (addr == 3'd5)
            dout = {7'b1111111, pal_q[8]};       //high bit, rest read as 1
        else
            dout = 8'hFF;                        //nothing else can be read
    end

    assign dot_mode = ctrl[1:0];                 //bits 1:0 dot clock
    assign grey     = ctrl[7];                   //bit 7 black and white

endmodule
