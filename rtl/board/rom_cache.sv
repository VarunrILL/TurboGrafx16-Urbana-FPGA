`timescale 1ns / 1ps

//4 KB rom cache in front of the ddr3, 256 lines of 16 bytes, direct mapped
//index is addr[11:4], tag is addr[19:12]
//a miss holds rom_rdy low, asks ddr3_rom_port for the line and fills it
module rom_cache (
    input  logic         clk,
    input  logic         reset,

    //cpu side
    input  logic [19:0]  addr,
    input  logic         rd,
    input  logic         cs,
    output logic [7:0]   dout,
    output logic         rdy,

    input  logic [2:0]   slot,

    //line request to the ddr3 side, req / ack handshake
    output logic         req,
    output logic [18:0]  req_line,
    input  logic         ack,
    input  logic [127:0] line_data,

    //misses counted per frame
    input  logic         frame,
    output logic [11:0]  miss_frame,
    output logic         miss
);

    localparam logic [1:0] S_IDLE = 2'd0;
    localparam logic [1:0] S_REQ  = 2'd1;
    localparam logic [1:0] S_DROP = 2'd2;

    //the handshake is never reset in the middle, a reset just throws the line away
    logic [1:0] state = S_IDLE;
    logic       req_r = 1'b0;
    logic       toss  = 1'b0;

    logic [127:0] data_mem [0:255];
    logic [7:0]   tag_mem  [0:255];
    logic [255:0] valid;

    logic [127:0] line_q;
    logic [7:0]   tag_q;
    logic         valid_q;
    logic [15:0]  look_addr;

    logic [7:0]   idx;
    logic [7:0]   fill_idx;
    logic [7:0]   fill_tag;
    logic         fill_we;

    logic         ack_s;
    logic         hit;

    cdc_sync #(.WIDTH(1)) u_sync_ack (.clk(clk), .d(ack), .q(ack_s));

    assign idx = addr[11:4];
    assign req = req_r;

    //block ram style reads, one clock late
    always_ff @(posedge clk) begin
        if (fill_we)
            data_mem[fill_idx] <= line_data;
        line_q <= data_mem[idx];
    end

    always_ff @(posedge clk) begin
        if (fill_we)
            tag_mem[fill_idx] <= fill_tag;
        tag_q <= tag_mem[idx];
    end

    always_ff @(posedge clk) begin
        valid_q   <= valid[idx];
        look_addr <= addr[19:4];
    end

    //the lookup is only good if it was done for the address the cpu has now
    assign hit  = (look_addr == addr[19:4]) && valid_q && (tag_q == addr[19:12]);
    assign rdy  = hit;
    assign dout = line_q[{addr[3:0], 3'b000} +: 8];

    assign fill_we = (state == S_REQ) && ack_s && !toss && !reset;

    always_ff @(posedge clk) begin
        if (reset)
            valid <= '0;
        else if (fill_we)
            valid[fill_idx] <= 1'b1;
    end

    always_ff @(posedge clk) begin
        miss <= 1'b0;
        if (reset)
            toss <= (state != S_IDLE);

        case (state)
            S_IDLE: begin
                toss <= 1'b0;
                if (!reset && cs && rd && (look_addr == addr[19:4]) && !hit) begin
                    req_line <= {slot, addr[19:4]};
                    fill_idx <= addr[11:4];
                    fill_tag <= addr[19:12];
                    req_r    <= 1'b1;
                    miss     <= 1'b1;
                    state    <= S_REQ;
                end
            end

            S_REQ: begin
                if (ack_s) begin
                    req_r <= 1'b0;
                    state <= S_DROP;
                end
            end

            //the new line is already in the memories by the time ack drops
            S_DROP: begin
                if (!ack_s)
                    state <= S_IDLE;
            end

            default: state <= S_IDLE;
        endcase
    end

    //miss count for the last frame, stops at FFF
    logic [11:0] miss_cnt;
    logic        frame_d;

    always_ff @(posedge clk) begin
        if (reset) begin
            miss_cnt   <= 12'd0;
            miss_frame <= 12'd0;
            frame_d    <= 1'b0;
        end
        else begin
            frame_d <= frame;
            if (frame && !frame_d) begin
                miss_frame <= miss_cnt;
                miss_cnt   <= {11'd0, miss};
            end
            else if (miss && miss_cnt != 12'hFFF) begin
                miss_cnt <= miss_cnt + 12'd1;
            end
        end
    end

endmodule
