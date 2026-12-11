/*This file was written with the following AI prompt:
Write a simple SystemVerilog module called ddr3_rom_port for my FPGA.
It reads a 16 byte line from DDR3 through the Xilinx MIG when my ROM cache asks for one.
Until init_done, just pass the SD loader's address, command and enable through to the MIG. After that, use a 4 state FSM (IDLE, CMD, DATA, ACK): 
wait for req, send a read, save the two 64 bit halves into line_data, then hold ack until req drops. Sync req with my cdc_sync first.
*/
`timescale 1ns / 1ps

//ddr3 rom port
//reads one 16 byte line out of ddr3 for the rom cache
//sd card loader owns the mig untill init_done, then this module gets it

module ddr3_rom_port (
    input  logic         clk,                 //mig ui_clk
    input  logic         reset,               //mig reset

    //sd card loader
    input  logic         init_done,
    input  logic [26:0]  ld_addr,
    input  logic [2:0]   ld_cmd,
    input  logic         ld_en,

    //mig command and read data
    output logic [26:0]  app_addr,
    output logic [2:0]   app_cmd,
    output logic         app_en,
    input  logic         app_rdy,             //mig took the command
    input  logic [63:0]  app_rd_data,         //8 bytes at a time
    input  logic         app_rd_data_valid,
    input  logic         app_rd_data_end,     //last beat of the read

    //cache side, req/ack handshake from the cpu clock
    input  logic         req,                 //cache wants a line
    input  logic [18:0]  req_line,            //slot + rom address bits 19:4
    output logic         ack,                 //line is ready
    output logic [127:0] line_data
);

    localparam S_IDLE = 2'd0;
    localparam S_CMD  = 2'd1;
    localparam S_DATA = 2'd2;
    localparam S_ACK  = 2'd3;    //waiting for cache to drop req

    logic [1:0]  state;
    logic        req_s;
    logic [26:0] rd_addr;        //ddr3 address of the line
    logic        rd_en;

    //req is on the cpu clock so sync it first
    cdc_sync #(.WIDTH(1)) u_sync_req (.clk(clk), .d(req), .q(req_s));

    assign rd_en = (state == S_CMD);

    //loader has the mig until init_done
    assign app_addr = init_done ? rd_addr : ld_addr;
    assign app_cmd  = init_done ? 3'b001  : ld_cmd;    //001 = read
    assign app_en   = init_done ? rd_en   : ld_en;

    always_ff @(posedge clk) begin
        if (reset) begin
            state   <= S_IDLE;
            ack     <= 1'b0;
            rd_addr <= 27'd0;
        end
        else begin
            case (state)
                S_IDLE: begin
                    if (init_done && req_s) begin
                        //16 bytes is 8 ddr3 words so tack on 3 zeros
                        rd_addr <= {5'd0, req_line, 3'b000};
                        state   <= S_CMD;
                    end
                end

                S_CMD: begin
                    if (app_rdy)
                        state <= S_DATA;               //mig took the read
                end

                //first beat is bytes 8 to 15, end beat is bytes 0 to 7
                S_DATA: begin
                    if (app_rd_data_valid) begin
                        if (app_rd_data_end) begin
                            line_data[63:0] <= app_rd_data;
                            ack   <= 1'b1;                     //tell the cache
                            state <= S_ACK;
                        end
                        else begin
                            line_data[127:64] <= app_rd_data;
                        end
                    end
                end

                S_ACK: begin
                    if (!req_s) begin
                        ack   <= 1'b0;                 //handshake done
                        state <= S_IDLE;
                    end
                end
            endcase
        end
    end

endmodule
