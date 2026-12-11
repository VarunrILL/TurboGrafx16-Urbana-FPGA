/*This file was coded manually but using AI guidance, where we asked AI to create us a block diagram of 
how this a cpu / rom cache should operate then manually reworte it in SystemVerilog code, and additionally
converted the standard design for a directed map cache from chapter 5 of Patterson and Hennessy, Computer Organization and Design
*/
`timescale 1ns / 1ps

//rom cache
//4 KB cache between the cpu and ddr3
//256 lines of 16 bytes, direct mapped
//index = addr[11:4], tag = addr[19:12]
//on a miss rdy stays low while ddr3_rom_port gets the line

module rom_cache (
    input  logic         clk,
    input  logic         reset,

    //cpu side
    input  logic [19:0]  addr,
    input  logic         rd,
    input  logic         cs,           //cpu is reading the rom
    output logic [7:0]   dout,
    output logic         rdy,          //byte is valid

    input  logic [2:0]   slot,         //game slot in ddr3

    //line request to ddr3 side
    output logic         req,
    output logic [18:0]  req_line,
    input  logic         ack,
    input  logic [127:0] line_data,

    //miss count per frame for hex display
    input  logic         frame,        //new frame pulse
    output logic [11:0]  miss_frame,
    output logic         miss          //pulse on every miss
);

    localparam S_IDLE = 2'd0;
    localparam S_REQ  = 2'd1;
    localparam S_DROP = 2'd2;    //waiting for ack to go low

    //not reset so a reset mid miss doesnt break the handshake
    //toss = throw away the line thats coming
    logic [1:0] state = 2'd0;
    logic       req_r = 1'b0;
    logic       toss  = 1'b0;

    //cache memories
    logic [127:0] data_mem [0:255];
    logic [7:0]   tag_mem  [0:255];   //which rom address each line has
    logic [255:0] valid;

    //lookup results
    logic [127:0] line_q;
    logic [7:0]   tag_q;
    logic         valid_q;
    logic [15:0]  look_addr;          //address the lookup was for

    logic [7:0]   idx;                //line for the cpu address
    logic [7:0]   fill_idx;
    logic [7:0]   fill_tag;
    logic         fill_we;

    logic         ack_s;              //ack after sync
    logic         hit;

    //ack is on the ddr3 clock so sync it
    cdc_sync #(.WIDTH(1)) u_sync_ack (.clk(clk), .d(ack), .q(ack_s));

    assign idx = addr[11:4];
    assign req = req_r;

    //data memory, block ram style so read is one clock late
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

    //valid bit and the address that got looked up
    always_ff @(posedge clk) begin
        valid_q   <= valid[idx];
        look_addr <= addr[19:4];
    end

    //only a hit if the lookup was for the address the cpu has now
    assign hit = (look_addr == addr[19:4]) && valid_q && (tag_q == addr[19:12]);
    assign rdy = hit;

    //pick the byte out of the line
    always_comb begin
        case (addr[3:0])
            4'd0:  dout = line_q[7:0];
            4'd1:  dout = line_q[15:8];
            4'd2:  dout = line_q[23:16];
            4'd3:  dout = line_q[31:24];
            4'd4:  dout = line_q[39:32];
            4'd5:  dout = line_q[47:40];
            4'd6:  dout = line_q[55:48];
            4'd7:  dout = line_q[63:56];
            4'd8:  dout = line_q[71:64];
            4'd9:  dout = line_q[79:72];
            4'd10: dout = line_q[87:80];
            4'd11: dout = line_q[95:88];
            4'd12: dout = line_q[103:96];
            4'd13: dout = line_q[111:104];
            4'd14: dout = line_q[119:112];
            default: dout = line_q[127:120];
        endcase
    end

    //fill the line when it comes back (unless its being tossed)
    assign fill_we = (state == S_REQ) && ack_s && !toss && !reset;

    always_ff @(posedge clk) begin
        if (reset)
            valid <= 256'd0;              //reset empties the cache
        else if (fill_we)
            valid[fill_idx] <= 1'b1;
    end

    //miss state machine
    always_ff @(posedge clk) begin
        miss <= 1'b0;                     //one clock pulse

        //reset during a miss means toss that line
        if (reset)
            toss <= (state != S_IDLE);

        case (state)
            S_IDLE: begin
                toss <= 1'b0;
                //cpu is reading rom and the lookup missed
                if (!reset && cs && rd && (look_addr == addr[19:4]) && !hit) begin
                    req_line <= {slot, addr[19:4]};   //slot + line address
                    fill_idx <= addr[11:4];
                    fill_tag <= addr[19:12];
                    req_r    <= 1'b1;                 //ask for line
                    miss     <= 1'b1;
                    state    <= S_REQ;
                end
            end

            S_REQ: begin
                if (ack_s) begin
                    req_r <= 1'b0;                    //got it, drop req
                    state <= S_DROP;
                end
            end

            //line is alredy written by the time ack drops
            S_DROP: begin
                if (!ack_s)
                    state <= S_IDLE;
            end

            default: state <= S_IDLE;
        endcase
    end

    //count misses each frame, stops at xFFF
    logic [11:0] miss_cnt;
    logic        frame_d;     //for edge detect

    always_ff @(posedge clk) begin
        if (reset) begin
            miss_cnt   <= 12'd0;
            miss_frame <= 12'd0;
            frame_d    <= 1'b0;
        end
        else begin
            frame_d <= frame;
            if (frame && !frame_d) begin
                miss_frame <= miss_cnt;           //save last frame
                miss_cnt   <= {11'd0, miss};      //start over
            end
            else if (miss && miss_cnt != 12'hFFF) begin
                miss_cnt <= miss_cnt + 12'd1;
            end
        end
    end

endmodule
