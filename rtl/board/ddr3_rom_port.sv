`timescale 1ns / 1ps

//ddr3 rom port
//reads one 16 byte line out of ddr3 for the rom cache
//the sd card loader uses the mig until init_done, then this module uses it

module ddr3_rom_port (
    input  logic         clk,                 //mig ui_clk
    input  logic         reset,               //mig reset

    //sd card loader
    input  logic         init_done,           //loader is finished
    input  logic [26:0]  ld_addr,             //loader address
    input  logic [2:0]   ld_cmd,              //loader command
    input  logic         ld_en,               //loader command valid

    //mig command and read data
    output logic [26:0]  app_addr,            //address to the mig
    output logic [2:0]   app_cmd,             //command to the mig
    output logic         app_en,              //command valid
    input  logic         app_rdy,             //mig took the command
    input  logic [63:0]  app_rd_data,         //8 bytes of read data
    input  logic         app_rd_data_valid,   //read data is valid
    input  logic         app_rd_data_end,     //last part of the read

    //cache side, req and ack handshake from the cpu clock
    input  logic         req,                 //cache wants a line
    input  logic [18:0]  req_line,            //slot and rom address bits 19:4
    output logic         ack,                 //line is ready
    output logic [127:0] line_data            //the 16 bytes
);

    //states
    localparam S_IDLE = 2'd0;    //waiting for a request
    localparam S_CMD  = 2'd1;    //sending the read command
    localparam S_DATA = 2'd2;    //getting the data
    localparam S_ACK  = 2'd3;    //waiting for the cache to drop req

    logic [1:0]  state;
    logic        req_s;          //req after the synchronizer
    logic [26:0] rd_addr;        //ddr3 address of the line
    logic        rd_en;          //read command valid

    //req comes from the cpu clock so sync it first
    cdc_sync #(.WIDTH(1)) u_sync_req (.clk(clk), .d(req), .q(req_s));

    //send the command while in S_CMD
    assign rd_en = (state == S_CMD);

    //the loader owns the mig until init_done
    assign app_addr = init_done ? rd_addr : ld_addr;
    assign app_cmd  = init_done ? 3'b001  : ld_cmd;    //001 is read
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
                        //16 bytes is 8 ddr3 words so add 3 zeros
                        rd_addr <= {5'd0, req_line, 3'b000};
                        state   <= S_CMD;
                    end
                end

                S_CMD: begin
                    if (app_rdy)
                        state <= S_DATA;               //mig took the read
                end

                //first part is bytes 8 to 15, the end part is bytes 0 to 7
                S_DATA: begin
                    if (app_rd_data_valid) begin
                        if (app_rd_data_end) begin
                            line_data[63:0] <= app_rd_data;    //low 8 bytes
                            ack   <= 1'b1;                     //tell the cache
                            state <= S_ACK;
                        end
                        else begin
                            line_data[127:64] <= app_rd_data;  //high 8 bytes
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
