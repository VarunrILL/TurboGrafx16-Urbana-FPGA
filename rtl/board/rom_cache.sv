`timescale 1ns / 1ps

//rom cache
//4 KB cache between the cpu and the ddr3
//256 lines of 16 bytes, direct mapped
//index is addr[11:4] and tag is addr[19:12]
//on a miss rdy stays low, ddr3_rom_port gets the line and it is filled in

module rom_cache (
    input  logic         clk,          //cpu clock
    input  logic         reset,        //reset

    //cpu side
    input  logic [19:0]  addr,         //rom address from the cpu
    input  logic         rd,           //cpu is reading
    input  logic         cs,           //cpu is reading the rom
    output logic [7:0]   dout,         //byte to the cpu
    output logic         rdy,          //byte is good

    input  logic [2:0]   slot,         //which game slot in ddr3

    //line request to the ddr3 side
    output logic         req,          //want a line
    output logic [18:0]  req_line,     //which line
    input  logic         ack,          //line is ready
    input  logic [127:0] line_data,    //the line

    //misses counted per frame for the hex display
    input  logic         frame,        //new frame pulse
    output logic [11:0]  miss_frame,   //misses last frame
    output logic         miss          //pulse on each miss
);

    //states
    localparam S_IDLE = 2'd0;    //looking for misses
    localparam S_REQ  = 2'd1;    //waiting for the line
    localparam S_DROP = 2'd2;    //waiting for ack to go low

    //these are not reset so a reset in the middle does not break the handshake
    //toss means throw away the line that is coming
    logic [1:0] state = 2'd0;
    logic       req_r = 1'b0;
    logic       toss  = 1'b0;

    //cache memories
    logic [127:0] data_mem [0:255];   //the bytes
    logic [7:0]   tag_mem  [0:255];   //which rom address each line holds
    logic [255:0] valid;              //line has good data

    //what the lookup found
    logic [127:0] line_q;             //line read out
    logic [7:0]   tag_q;              //tag read out
    logic         valid_q;            //valid bit read out
    logic [15:0]  look_addr;          //address the lookup was for

    logic [7:0]   idx;                //line number for the cpu address
    logic [7:0]   fill_idx;           //line number being filled
    logic [7:0]   fill_tag;           //tag being filled
    logic         fill_we;            //write the new line

    logic         ack_s;              //ack after the synchronizer
    logic         hit;                //cpu address is in the cache

    //ack comes from the ddr3 clock so sync it
    cdc_sync #(.WIDTH(1)) u_sync_ack (.clk(clk), .d(ack), .q(ack_s));

    assign idx = addr[11:4];          //middle bits pick the line
    assign req = req_r;

    //data memory, block ram style so the read is one clock late
    always_ff @(posedge clk) begin
        if (fill_we)
            data_mem[fill_idx] <= line_data;
        line_q <= data_mem[idx];
    end

    //tag memory
    always_ff @(posedge clk) begin
        if (fill_we)
            tag_mem[fill_idx] <= fill_tag;
        tag_q <= tag_mem[idx];
    end

    //valid bit and the address that was looked up
    always_ff @(posedge clk) begin
        valid_q   <= valid[idx];
        look_addr <= addr[19:4];
    end

    //hit only counts if the lookup was for the address the cpu has now
    assign hit = (look_addr == addr[19:4]) && valid_q && (tag_q == addr[19:12]);
    assign rdy = hit;

    //pick the byte out of the 16 byte line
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

    //fill the line when it comes back, unless it is being tossed
    assign fill_we = (state == S_REQ) && ack_s && !toss && !reset;

    //valid bits
    always_ff @(posedge clk) begin
        if (reset)
            valid <= 256'd0;              //reset empties the cache
        else if (fill_we)
            valid[fill_idx] <= 1'b1;      //new line is good
    end

    //miss state machine
    always_ff @(posedge clk) begin
        miss <= 1'b0;                     //miss is a one clock pulse

        //reset in the middle of a miss means toss that line
        if (reset)
            toss <= (state != S_IDLE);

        case (state)
            S_IDLE: begin
                toss <= 1'b0;
                //cpu reads the rom and the lookup says no
                if (!reset && cs && rd && (look_addr == addr[19:4]) && !hit) begin
                    req_line <= {slot, addr[19:4]};   //slot plus line address
                    fill_idx <= addr[11:4];
                    fill_tag <= addr[19:12];
                    req_r    <= 1'b1;                 //ask for the line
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

            //line is already written by the time ack drops
            S_DROP: begin
                if (!ack_s)
                    state <= S_IDLE;
            end

            default: state <= S_IDLE;
        endcase
    end

    //count misses each frame, stops at FFF
    logic [11:0] miss_cnt;    //misses so far this frame
    logic        frame_d;     //frame last clock, for the edge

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
                miss_cnt <= miss_cnt + 12'd1;     //count one more
            end
        end
    end

endmodule
