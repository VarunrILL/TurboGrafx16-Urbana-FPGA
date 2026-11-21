`timescale 1ns / 1ps

//sprites: sat copy, sprite search for the next line, line buffers
module vdc_sprite (
    input  logic        clk,
    input  logic        reset,

    //display side
    input  logic        dot_en,
    input  logic        dot_pic,
    input  logic [9:0]  pic_x,
    output logic [8:0]  spr_pix,

    //line timing
    input  logic        line_start,
    input  logic        vblank,
    input  logic        next_pic,
    input  logic [9:0]  next_raster,

    //sat dma
    input  logic        satb_pend,
    input  logic        satb_auto,
    input  logic [15:0] dvssr,
    output logic        satb_take,

    //vram port b, only used when the background is not
    output logic        b_req,
    output logic [14:0] b_addr,
    input  logic        b_gnt,
    input  logic [15:0] b_rdata,

    //events
    output logic        ev_ds,
    output logic        ev_or,
    output logic        ev_cr
);

    localparam logic [2:0] S_IDLE  = 3'd0;
    localparam logic [2:0] S_DMA   = 3'd1;
    localparam logic [2:0] S_EVAL  = 3'd2;
    localparam logic [2:0] S_FETCH = 3'd3;
    localparam logic [2:0] S_DRAW  = 3'd4;
    localparam logic [2:0] S_LIST  = 3'd5;

    logic [2:0] state;

    //sat copy inside the vdc
    logic [15:0] sat [0:255];

    //line buffers, two of them, {priority, palette, color}
    logic [8:0]   lb [0:1023];
    logic [511:0] vld0, vld1, occ;
    logic         front;

    //sat dma
    logic [8:0] dma_i;
    logic [7:0] dma_widx;
    logic       dma_pend;

    //sprite search
    logic [5:0] e;
    logic [9:0] row;
    logic [4:0] count;
    logic       or_done;

    //cells for the next line
    logic signed [11:0] l_x    [0:15];
    logic [15:0]        l_addr [0:15];
    logic [3:0]         l_pal  [0:15];
    logic               l_prio [0:15];
    logic               l_flip [0:15];
    logic               l_zero [0:15];

    //pattern fetch and draw
    logic [3:0]  k;
    logic [2:0]  fi;
    logic [1:0]  f_widx;
    logic        f_pend;
    logic [15:0] fw [0:3];
    logic [3:0]  j;

    initial begin
        for (int i = 0; i < 256; i++)
            sat[i] = 16'd0;
        for (int i = 0; i < 1024; i++)
            lb[i] = 9'd0;
    end

    //one sat entry looked at per clock
    logic [15:0] w0, w1, w2, w3;
    assign w0 = sat[{e, 2'd0}];
    assign w1 = sat[{e, 2'd1}];
    assign w2 = sat[{e, 2'd2}];
    assign w3 = sat[{e, 2'd3}];

    logic [6:0]  h;
    logic [9:0]  dy;
    logic [5:0]  dyf;
    logic        vis, cgx, xflip;
    logic [9:0]  pat, pat_row, pat_l, pat_r;
    logic signed [11:0] sx;

    always_comb begin
        cgx   = w3[8];
        xflip = w3[11];
        case (w3[13:12])
            2'd0:    h = 7'd16;
            2'd1:    h = 7'd32;
            default: h = 7'd64;
        endcase
        dy  = row - w0[9:0];
        vis = (dy < {3'd0, h});
        dyf = w3[15] ? 6'(h - 7'd1 - 7'(dy)) : dy[5:0];

        pat = w2[10:1];
        if (cgx)
            pat[0] = 1'b0;
        if (w3[13:12] == 2'd1)
            pat[1] = 1'b0;
        else if (w3[13:12] != 2'd0)
            pat[2:1] = 2'b00;
        pat_row = pat + {7'd0, dyf[5:4], 1'b0};
        pat_l   = (cgx && xflip) ? pat_row + 10'd1 : pat_row;
        pat_r   = (cgx && xflip) ? pat_row : pat_row + 10'd1;
        sx      = $signed({2'b00, w1[9:0]}) - 12'sd32;
    end

    //dot being drawn
    logic [3:0] bit_i;
    logic [3:0] color;
    logic signed [11:0] pos;
    logic       pos_ok;

    assign bit_i  = l_flip[k] ? j : 4'd15 - j;
    assign color  = {fw[3][bit_i], fw[2][bit_i], fw[1][bit_i], fw[0][bit_i]};
    assign pos    = l_x[k] + $signed({8'd0, j});
    assign pos_ok = (pos >= 0) && (pos < 12'sd512);

    always_comb begin
        b_req  = 1'b0;
        b_addr = 15'd0;
        if (state == S_DMA && dma_i < 9'd256) begin
            b_req  = 1'b1;
            b_addr = 15'(dvssr + {7'd0, dma_i});
        end
        else if (state == S_FETCH && fi < 3'd4) begin
            b_req  = 1'b1;
            b_addr = 15'(l_addr[k] + {10'd0, fi[1:0], 4'd0});
        end
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            state     <= S_IDLE;
            front     <= 1'b0;
            vld0      <= '0;
            vld1      <= '0;
            occ       <= '0;
            dma_i     <= 9'd0;
            dma_widx  <= 8'd0;
            dma_pend  <= 1'b0;
            e         <= 6'd0;
            row       <= 10'd0;
            count     <= 5'd0;
            or_done   <= 1'b0;
            k         <= 4'd0;
            fi        <= 3'd0;
            f_widx    <= 2'd0;
            f_pend    <= 1'b0;
            j         <= 4'd0;
            satb_take <= 1'b0;
            ev_ds     <= 1'b0;
            ev_or     <= 1'b0;
            ev_cr     <= 1'b0;
            spr_pix   <= 9'd0;
        end
        else begin
            satb_take <= 1'b0;
            ev_ds     <= 1'b0;
            ev_or     <= 1'b0;
            ev_cr     <= 1'b0;

            //display side reads the front buffer
            if (dot_en) begin
                if (dot_pic && pic_x < 10'd512 && (front ? vld1[pic_x[8:0]] : vld0[pic_x[8:0]]))
                    spr_pix <= lb[{front, pic_x[8:0]}];
                else
                    spr_pix <= 9'd0;
            end

            case (state)
                S_DMA: begin
                    if (dma_pend)
                        sat[dma_widx] <= b_rdata;
                    dma_pend <= b_req && b_gnt;
                    if (b_req && b_gnt) begin
                        dma_widx <= dma_i[7:0];
                        dma_i    <= dma_i + 9'd1;
                    end
                    if (dma_i == 9'd256 && !dma_pend) begin
                        ev_ds <= 1'b1;
                        state <= S_IDLE;
                    end
                end

                S_EVAL: begin
                    if (vis) begin
                        if (count < 5'd16) begin
                            l_x[count[3:0]]    <= sx;
                            l_addr[count[3:0]] <= {pat_l, 6'd0} | {10'd0, 2'd0, dyf[3:0]};
                            l_pal[count[3:0]]  <= w3[3:0];
                            l_prio[count[3:0]] <= w3[7];
                            l_flip[count[3:0]] <= xflip;
                            l_zero[count[3:0]] <= (e == 6'd0);
                            if (cgx) begin
                                if (count < 5'd15) begin
                                    l_x[count[3:0] + 4'd1]    <= sx + 12'sd16;
                                    l_addr[count[3:0] + 4'd1] <= {pat_r, 6'd0} | {10'd0, 2'd0, dyf[3:0]};
                                    l_pal[count[3:0] + 4'd1]  <= w3[3:0];
                                    l_prio[count[3:0] + 4'd1] <= w3[7];
                                    l_flip[count[3:0] + 4'd1] <= xflip;
                                    l_zero[count[3:0] + 4'd1] <= (e == 6'd0);
                                    count <= count + 5'd2;
                                end
                                else begin
                                    count <= 5'd16;
                                    if (!or_done) begin
                                        ev_or   <= 1'b1;
                                        or_done <= 1'b1;
                                    end
                                end
                            end
                            else begin
                                count <= count + 5'd1;
                            end
                        end
                        else if (!or_done) begin
                            ev_or   <= 1'b1;
                            or_done <= 1'b1;
                        end
                    end

                    e <= e + 6'd1;
                    if (e == 6'd63)
                        state <= S_LIST;
                end

                S_LIST: begin
                    if (count == 5'd0) begin
                        state <= S_IDLE;
                    end
                    else begin
                        k     <= 4'(count - 5'd1);
                        fi    <= 3'd0;
                        state <= S_FETCH;
                    end
                end

                S_FETCH: begin
                    if (f_pend)
                        fw[f_widx] <= b_rdata;
                    f_pend <= b_req && b_gnt;
                    if (b_req && b_gnt) begin
                        f_widx <= fi[1:0];
                        fi     <= fi + 3'd1;
                    end
                    if (fi == 3'd4 && !f_pend) begin
                        state <= S_DRAW;
                        j     <= 4'd0;
                    end
                end

                S_DRAW: begin
                    if (color != 4'd0 && pos_ok) begin
                        lb[{~front, pos[8:0]}] <= {l_prio[k], l_pal[k], color};
                        if (front)
                            vld0[pos[8:0]] <= 1'b1;
                        else
                            vld1[pos[8:0]] <= 1'b1;
                        if (l_zero[k]) begin
                            if (occ[pos[8:0]])
                                ev_cr <= 1'b1;
                        end
                        else begin
                            occ[pos[8:0]] <= 1'b1;
                        end
                    end
                    j <= j + 4'd1;
                    if (j == 4'd15) begin
                        if (k == 4'd0) begin
                            state <= S_IDLE;
                        end
                        else begin
                            k     <= k - 4'd1;
                            fi    <= 3'd0;
                            state <= S_FETCH;
                        end
                    end
                end

                default: ;
            endcase

            //new line: swap buffers and start the next job
            if (line_start) begin
                front <= ~front;
                occ   <= '0;
                count <= 5'd0;
                or_done <= 1'b0;
                if (front)
                    vld1 <= '0;
                else
                    vld0 <= '0;

                if (vblank && (satb_pend || satb_auto)) begin
                    state     <= S_DMA;
                    dma_i     <= 9'd0;
                    dma_pend  <= 1'b0;
                    satb_take <= 1'b1;
                end
                else if (state == S_DMA) begin
                    state <= S_DMA;
                end
                else if (next_pic) begin
                    state <= S_EVAL;
                    e     <= 6'd0;
                    row   <= next_raster;
                end
                else begin
                    state <= S_IDLE;
                end
            end
        end
    end

endmodule
