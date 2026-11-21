`timescale 1ns / 1ps

//background layer, fetched one tile ahead of the dot being drawn
module vdc_bg (
    input  logic        clk,
    input  logic        reset,

    input  logic        dot_en,
    input  logic        dot_pic,
    input  logic        pre_hdw,
    input  logic        line_start,
    input  logic        first_line,

    input  logic [9:0]  bxr,
    input  logic [8:0]  byr,
    input  logic        byr_wr,
    input  logic [7:0]  mwr,

    //vram port b, background always wins
    output logic        b_req,
    output logic [14:0] b_addr,
    input  logic [15:0] b_rdata,

    //{palette, color}, changes right after dot_en
    output logic [7:0]  bg_pix
);

    logic [8:0]  yscr, v;
    logic [6:0]  col, fcol;
    logic [2:0]  fine;

    logic [3:0]  cur_pal, nxt_pal;
    logic [15:0] cur_p01, cur_p23, nxt_p01, nxt_p23;

    logic [2:0]  fstate;
    logic        two;
    logic [3:0]  f_pal;
    logic [11:0] f_tile;
    logic [15:0] f_p01;

    logic [6:0]  wmask;
    logic [2:0]  wshift;
    logic [8:0]  vmask;
    logic [14:0] bat_addr;

    always_comb begin
        case (mwr[5:4])
            2'd0:    begin wmask = 7'h1F; wshift = 3'd5; end
            2'd1:    begin wmask = 7'h3F; wshift = 3'd6; end
            default: begin wmask = 7'h7F; wshift = 3'd7; end
        endcase
        vmask = mwr[6] ? 9'h1FF : 9'h0FF;
    end

    assign bat_addr = 15'({9'd0, v[8:3]} << wshift) | 15'(fcol & wmask);

    //vertical scroll, one row per line
    always_ff @(posedge clk) begin
        if (reset)
            yscr <= 9'd0;
        else if (byr_wr)
            yscr <= byr;
        else if (line_start)
            yscr <= first_line ? byr : yscr + 9'd1;
    end

    //tile fetch: bat word, planes 0 and 1, planes 2 and 3
    always_comb begin
        b_req  = 1'b0;
        b_addr = 15'd0;
        case (fstate)
            3'd1: begin
                b_req  = 1'b1;
                b_addr = bat_addr;
            end
            3'd2: begin
                b_req  = 1'b1;
                b_addr = 15'({b_rdata[11:0], 4'd0} | {12'd0, 1'b0, v[2:0]});
            end
            3'd3: begin
                b_req  = 1'b1;
                b_addr = 15'({f_tile, 4'd0} | {12'd0, 1'b1, v[2:0]});
            end
            default: ;
        endcase
    end

    logic [3:0] color;
    logic [2:0] bit_i;
    assign bit_i = 3'd7 - fine;
    assign color = {cur_p23[{1'b1, bit_i}], cur_p23[{1'b0, bit_i}],
                    cur_p01[{1'b1, bit_i}], cur_p01[{1'b0, bit_i}]};

    always_ff @(posedge clk) begin
        if (reset) begin
            fstate  <= 3'd0;
            two     <= 1'b0;
            v       <= 9'd0;
            col     <= 7'd0;
            fcol    <= 7'd0;
            fine    <= 3'd0;
            cur_pal <= 4'd0;
            nxt_pal <= 4'd0;
            cur_p01 <= 16'd0;
            cur_p23 <= 16'd0;
            nxt_p01 <= 16'd0;
            nxt_p23 <= 16'd0;
            f_pal   <= 4'd0;
            f_tile  <= 12'd0;
            f_p01   <= 16'd0;
            bg_pix  <= 8'd0;
        end
        else begin
            //fetch state machine
            case (fstate)
                3'd1: fstate <= 3'd2;
                3'd2: begin
                    f_pal  <= b_rdata[15:12];
                    f_tile <= b_rdata[11:0];
                    fstate <= 3'd3;
                end
                3'd3: begin
                    f_p01  <= b_rdata;
                    fstate <= 3'd4;
                end
                3'd4: begin
                    if (two) begin
                        cur_pal <= f_pal;
                        cur_p01 <= f_p01;
                        cur_p23 <= b_rdata;
                        two     <= 1'b0;
                        fcol    <= fcol + 7'd1;
                        fstate  <= 3'd1;
                    end
                    else begin
                        nxt_pal <= f_pal;
                        nxt_p01 <= f_p01;
                        nxt_p23 <= b_rdata;
                        fstate  <= 3'd0;
                    end
                end
                default: ;
            endcase

            //start of a line, latch the scroll and get the first two tiles
            if (pre_hdw) begin
                v      <= yscr & vmask;
                fine   <= bxr[2:0];
                fcol   <= bxr[9:3];
                two    <= 1'b1;
                fstate <= 3'd1;
            end
            else if (dot_en && dot_pic) begin
                bg_pix <= {cur_pal, color};
                fine   <= fine + 3'd1;
                if (fine == 3'd7) begin
                    cur_pal <= nxt_pal;
                    cur_p01 <= nxt_p01;
                    cur_p23 <= nxt_p23;
                    fcol    <= fcol + 7'd1;
                    fstate  <= 3'd1;
                end
            end
        end
    end

endmodule
