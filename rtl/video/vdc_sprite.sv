`timescale 1ns / 1ps

//vdc sprite
//copies the sprite table (sat) out of vram
//finds the sprites on the next line and draws them into a line buffer
//two line buffers, one is shown while the other is drawn

module vdc_sprite (
    input  logic        clk,         //cpu clock
    input  logic        reset,       //reset

    //display side
    input  logic        dot_en,      //one pulse per dot
    input  logic        dot_pic,     //dot is inside the picture
    input  logic [9:0]  pic_x,       //x inside the picture
    output logic [8:0]  spr_pix,     //{priority, palette, color}

    //line timing
    input  logic        line_start,  //new line
    input  logic        vblank,      //picture just ended
    input  logic        next_pic,    //next line is a picture line
    input  logic [9:0]  next_raster, //raster number of the next line

    //sprite table copy
    input  logic        satb_pend,   //cpu asked for a copy
    input  logic        satb_auto,   //copy every frame
    input  logic [15:0] dvssr,       //vram address of the table
    output logic        satb_take,   //copy started

    //vram port b, only when the background is not using it
    output logic        b_req,       //want port b
    output logic [14:0] b_addr,      //vram address
    input  logic        b_gnt,       //got port b
    input  logic [15:0] b_rdata,     //vram data

    //events for the status bits
    output logic        ev_ds,       //copy done
    output logic        ev_or,       //too many sprites on a line
    output logic        ev_cr        //sprite 0 hit another sprite
);

    //states
    localparam S_IDLE  = 3'd0;       //nothing to do
    localparam S_DMA   = 3'd1;       //copying the sprite table
    localparam S_EVAL  = 3'd2;       //looking for sprites on the next line
    localparam S_FETCH = 3'd3;       //reading one sprite's pattern
    localparam S_DRAW  = 3'd4;       //drawing it into the line buffer
    localparam S_LIST  = 3'd5;       //start drawing the list

    logic [2:0] state;

    //copy of the sprite table, 64 sprites of 4 words
    logic [15:0] sat [0:255];

    //line buffers, {priority, palette, color}
    //0 to 511 is buffer 0 and 512 to 1023 is buffer 1
    logic [8:0]   lb [0:1023];
    logic [511:0] vld0;              //dots in buffer 0 that have a sprite
    logic [511:0] vld1;              //dots in buffer 1 that have a sprite
    logic [511:0] occ;               //dots already drawn by a sprite that is not sprite 0
    logic         front;             //which buffer is being shown

    //table copy
    logic [8:0] dma_i;               //word being read
    logic [7:0] dma_widx;            //word being written
    logic       dma_pend;            //read data comes back this clock

    //sprite search
    logic [5:0] e;                   //sprite number 0 to 63
    logic [9:0] row;                 //raster of the next line
    logic [4:0] count;               //16 dot cells found so far
    logic       or_done;             //overflow already reported this line

    //cells for the next line, at most 16
    logic signed [11:0] l_x    [0:15];   //x on the screen
    logic [15:0]        l_addr [0:15];   //pattern address
    logic [3:0]         l_pal  [0:15];   //palette
    logic               l_prio [0:15];   //in front of the background
    logic               l_flip [0:15];   //flipped left to right
    logic               l_zero [0:15];   //this is sprite 0

    //pattern fetch and draw
    logic [3:0]  k;                  //cell being drawn
    logic [2:0]  fi;                 //plane being read
    logic [1:0]  f_widx;             //plane being written
    logic        f_pend;             //read data comes back this clock
    logic [15:0] fw [0:3];           //the 4 planes
    logic [3:0]  j;                  //dot in the cell

    //start everything at 0
    initial begin
        for (int i = 0; i < 256; i++)
            sat[i] = 16'd0;
        for (int i = 0; i < 1024; i++)
            lb[i] = 9'd0;
    end

    //the 4 words of sprite e
    logic [15:0] w0, w1, w2, w3;
    assign w0 = sat[{e, 2'd0}];      //y
    assign w1 = sat[{e, 2'd1}];      //x
    assign w2 = sat[{e, 2'd2}];      //pattern
    assign w3 = sat[{e, 2'd3}];      //size, flips, palette

    logic [6:0]  h;                  //sprite height
    logic [9:0]  dy;                 //row inside the sprite
    logic [6:0]  dy_flip;            //row when flipped top to bottom
    logic [5:0]  dyf;                //row used
    logic        vis;                //sprite is on the next line
    logic        cgx;                //sprite is 32 wide
    logic        xflip;              //flipped left to right
    logic [9:0]  pat;                //pattern number
    logic [9:0]  pat_row;            //pattern for this row
    logic [9:0]  pat_l;              //left 16 dots
    logic [9:0]  pat_r;              //right 16 dots
    logic signed [11:0] sx;          //x on the screen

    always_comb begin
        cgx   = w3[8];
        xflip = w3[11];

        //height 16, 32 or 64
        if (w3[13:12] == 2'd0)
            h = 7'd16;
        else if (w3[13:12] == 2'd1)
            h = 7'd32;
        else
            h = 7'd64;

        //is the next line inside the sprite
        dy  = row - w0[9:0];
        vis = (dy < {3'd0, h});

        //flip top to bottom
        dy_flip = h - 7'd1 - dy[6:0];
        if (w3[15])
            dyf = dy_flip[5:0];
        else
            dyf = dy[5:0];

        //pattern number, low bits are cleared for big sprites
        pat = w2[10:1];
        if (cgx)
            pat[0] = 1'b0;
        if (w3[13:12] == 2'd1)
            pat[1] = 1'b0;
        else if (w3[13:12] != 2'd0)
            pat[2:1] = 2'b00;

        //every 16 rows down is 2 patterns later
        pat_row = pat + {7'd0, dyf[5:4], 1'b0};

        //32 wide sprites have a left and right pattern, swapped when flipped
        if (cgx && xflip) begin
            pat_l = pat_row + 10'd1;
            pat_r = pat_row;
        end
        else begin
            pat_l = pat_row;
            pat_r = pat_row + 10'd1;
        end

        //x in the table is 32 more than the screen x
        sx = $signed({2'b00, w1[9:0]}) - 12'sd32;
    end

    //dot being drawn
    logic [3:0] bit_i;               //bit of the planes for this dot
    logic [3:0] color;               //color of this dot
    logic signed [11:0] pos;         //x of this dot
    logic       pos_ok;              //x is on the screen

    always_comb begin
        if (l_flip[k])
            bit_i = j;                       //flipped, left dot is bit 0
        else
            bit_i = 4'd15 - j;               //normal, left dot is bit 15
    end

    assign color  = {fw[3][bit_i], fw[2][bit_i], fw[1][bit_i], fw[0][bit_i]};
    assign pos    = l_x[k] + $signed({8'd0, j});
    assign pos_ok = (pos >= 0) && (pos < 12'sd512);

    //vram address
    logic [15:0] dma_sum;            //table address plus the word number
    logic [15:0] fetch_sum;          //pattern address plus the plane
    assign dma_sum   = dvssr + {7'd0, dma_i};
    assign fetch_sum = l_addr[k] + {10'd0, fi[1:0], 4'd0};   //each plane is 16 words apart

    always_comb begin
        b_req  = 1'b0;
        b_addr = 15'd0;
        if (state == S_DMA && dma_i < 9'd256) begin
            b_req  = 1'b1;
            b_addr = dma_sum[14:0];
        end
        else if (state == S_FETCH && fi < 3'd4) begin
            b_req  = 1'b1;
            b_addr = fetch_sum[14:0];
        end
    end

    //is there a sprite dot at this x in the front buffer
    logic spr_vld;
    always_comb begin
        if (front)
            spr_vld = vld1[pic_x[8:0]];
        else
            spr_vld = vld0[pic_x[8:0]];
    end

    logic [4:0] count_m1;            //count minus 1
    assign count_m1 = count - 5'd1;

    always_ff @(posedge clk) begin
        if (reset) begin
            state     <= S_IDLE;
            front     <= 1'b0;
            vld0      <= 512'd0;
            vld1      <= 512'd0;
            occ       <= 512'd0;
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
            satb_take <= 1'b0;               //one clock pulses
            ev_ds     <= 1'b0;
            ev_or     <= 1'b0;
            ev_cr     <= 1'b0;

            //show the front buffer
            if (dot_en) begin
                if (dot_pic && pic_x < 10'd512 && spr_vld)
                    spr_pix <= lb[{front, pic_x[8:0]}];
                else
                    spr_pix <= 9'd0;             //no sprite here
            end

            case (state)
                //copy the sprite table, 256 words
                S_DMA: begin
                    if (dma_pend)
                        sat[dma_widx] <= b_rdata;        //save the word that came back
                    dma_pend <= b_req && b_gnt;
                    if (b_req && b_gnt) begin
                        dma_widx <= dma_i[7:0];
                        dma_i    <= dma_i + 9'd1;        //next word
                    end
                    if (dma_i == 9'd256 && !dma_pend) begin
                        ev_ds <= 1'b1;                   //copy done
                        state <= S_IDLE;
                    end
                end

                //look at one sprite per clock
                S_EVAL: begin
                    if (vis) begin
                        if (count < 5'd16) begin
                            //save the left 16 dots
                            l_x[count[3:0]]    <= sx;
                            l_addr[count[3:0]] <= {pat_l, 2'b00, dyf[3:0]};
                            l_pal[count[3:0]]  <= w3[3:0];
                            l_prio[count[3:0]] <= w3[7];
                            l_flip[count[3:0]] <= xflip;
                            l_zero[count[3:0]] <= (e == 6'd0);
                            if (cgx) begin
                                if (count < 5'd15) begin
                                    //32 wide, save the right 16 dots too
                                    l_x[count[3:0] + 4'd1]    <= sx + 12'sd16;
                                    l_addr[count[3:0] + 4'd1] <= {pat_r, 2'b00, dyf[3:0]};
                                    l_pal[count[3:0] + 4'd1]  <= w3[3:0];
                                    l_prio[count[3:0] + 4'd1] <= w3[7];
                                    l_flip[count[3:0] + 4'd1] <= xflip;
                                    l_zero[count[3:0] + 4'd1] <= (e == 6'd0);
                                    count <= count + 5'd2;
                                end
                                else begin
                                    //no room for the right half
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
                            //already 16 cells, overflow
                            ev_or   <= 1'b1;
                            or_done <= 1'b1;
                        end
                    end

                    e <= e + 6'd1;                       //next sprite
                    if (e == 6'd63)
                        state <= S_LIST;                 //all 64 looked at
                end

                //draw the list from the last cell to the first so sprite 0 ends up on top
                S_LIST: begin
                    if (count == 5'd0) begin
                        state <= S_IDLE;                 //nothing on this line
                    end
                    else begin
                        k     <= count_m1[3:0];
                        fi    <= 3'd0;
                        state <= S_FETCH;
                    end
                end

                //read the 4 planes of cell k
                S_FETCH: begin
                    if (f_pend)
                        fw[f_widx] <= b_rdata;           //save the plane that came back
                    f_pend <= b_req && b_gnt;
                    if (b_req && b_gnt) begin
                        f_widx <= fi[1:0];
                        fi     <= fi + 3'd1;             //next plane
                    end
                    if (fi == 3'd4 && !f_pend) begin
                        state <= S_DRAW;
                        j     <= 4'd0;
                    end
                end

                //draw the 16 dots of cell k into the back buffer
                S_DRAW: begin
                    if (color != 4'd0 && pos_ok) begin
                        lb[{~front, pos[8:0]}] <= {l_prio[k], l_pal[k], color};
                        if (front)
                            vld0[pos[8:0]] <= 1'b1;
                        else
                            vld1[pos[8:0]] <= 1'b1;
                        //sprite 0 collision check
                        if (l_zero[k]) begin
                            if (occ[pos[8:0]])
                                ev_cr <= 1'b1;
                        end
                        else begin
                            occ[pos[8:0]] <= 1'b1;
                        end
                    end
                    j <= j + 4'd1;                       //next dot
                    if (j == 4'd15) begin
                        if (k == 4'd0) begin
                            state <= S_IDLE;             //last cell done
                        end
                        else begin
                            k     <= k - 4'd1;           //next cell
                            fi    <= 3'd0;
                            state <= S_FETCH;
                        end
                    end
                end

                default: ;
            endcase

            //new line, swap the buffers and start the next job
            if (line_start) begin
                front   <= ~front;
                occ     <= 512'd0;
                count   <= 5'd0;
                or_done <= 1'b0;
                //clear the buffer that will be drawn next
                if (front)
                    vld1 <= 512'd0;
                else
                    vld0 <= 512'd0;

                if (vblank && (satb_pend || satb_auto)) begin
                    //copy the table at vblank
                    state     <= S_DMA;
                    dma_i     <= 9'd0;
                    dma_pend  <= 1'b0;
                    satb_take <= 1'b1;
                end
                else if (state == S_DMA) begin
                    state <= S_DMA;                      //let the copy finish
                end
                else if (next_pic) begin
                    //find the sprites for the next line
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
