`timescale 1ns / 1ps

//reads one 16 byte line out of ddr3 for rom_cache
//sdcard_init owns the mig command port until init_done, then this module does
module ddr3_rom_port (
    input  logic         clk,          //mig ui_clk
    input  logic         reset,        //mig ui_clk_sync_rst

    //sd card loader
    input  logic         init_done,
    input  logic [26:0]  ld_addr,
    input  logic [2:0]   ld_cmd,
    input  logic         ld_en,

    //mig command and read data
    output logic [26:0]  app_addr,
    output logic [2:0]   app_cmd,
    output logic         app_en,
    input  logic         app_rdy,
    input  logic [63:0]  app_rd_data,
    input  logic         app_rd_data_valid,
    input  logic         app_rd_data_end,

    //cache side, req / ack handshake from the cpu clock
    input  logic         req,
    input  logic [18:0]  req_line,     //{slot, rom address [19:4]}
    output logic         ack,
    output logic [127:0] line_data
);

    localparam logic [1:0] S_IDLE = 2'd0;
    localparam logic [1:0] S_CMD  = 2'd1;
    localparam logic [1:0] S_DATA = 2'd2;
    localparam logic [1:0] S_ACK  = 2'd3;

    logic [1:0]  state;
    logic        req_s;
    logic [26:0] rd_addr;
    logic        rd_en;

    cdc_sync #(.WIDTH(1)) u_sync_req (.clk(clk), .d(req), .q(req_s));

    //16 bytes is 8 ddr3 words, slot n starts at word n * 512K
    assign rd_en = (state == S_CMD);

    assign app_addr = init_done ? rd_addr : ld_addr;
    assign app_cmd  = init_done ? 3'b001  : ld_cmd;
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
                        rd_addr <= {5'd0, req_line, 3'b000};
                        state   <= S_CMD;
                    end
                end

                S_CMD: begin
                    if (app_rdy)
                        state <= S_DATA;
                end

                //first beat is bytes 8 to 15, the end beat is bytes 0 to 7 (same as ram_reader)
                S_DATA: begin
                    if (app_rd_data_valid) begin
                        if (app_rd_data_end) begin
                            line_data[63:0] <= app_rd_data;
                            ack   <= 1'b1;
                            state <= S_ACK;
                        end
                        else begin
                            line_data[127:64] <= app_rd_data;
                        end
                    end
                end

                S_ACK: begin
                    if (!req_s) begin
                        ack   <= 1'b0;
                        state <= S_IDLE;
                    end
                end
            endcase
        end
    end

endmodule
