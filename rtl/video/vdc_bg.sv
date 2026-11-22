`timescale 1ns / 1ps

//vdc bg
//draws the background layer
//tiles are fetched one tile ahead of the dot being drawn

module vdc_bg (
    input  logic        clk,         //cpu clock
    input  logic        reset,       //reset

    input  logic        dot_en,      //one pulse per dot
    input  logic        dot_pic,     //dot is inside the picture
    input  logic        pre_hdw,     //picture starts in 4 dots
    input  logic        line_latch,  //take the scroll for the next line
    input  logic        latch_first, //next line is the first one

    input  logic [9:0]  bxr,         //x scroll
    input  logic [8:0]  byr,         //y scroll
    input  logic        byr_wr,      //cpu just wrote byr
    input  logic [7:0]  mwr,         //memory width register, map size

    //vram port b, the background always gets it
    output logic        b_req,       //using port b
    output logic [14:0] b_addr,      //vram address
    input  logic [15:0] b_rdata,     //vram data

    //{palette, color}, changes right after dot_en
    output logic [7:0]  bg_pix
);

    //fetch states
    localparam F_IDLE  = 3'd0;       //nothing to fetch
    localparam F_BAT   = 3'd1;       //read the map word
    localparam F_P01   = 3'd2;       //read planes 0 and 1
    localparam F_P23   = 3'd3;       //read planes 2 and 3
    localparam F_DONE  = 3'd4;       //save the tile

    logic [8:0]  yscr;               //y scroll for this line
    logic [8:0]  v;                  //y in the map
    logic [6:0]  col;                //not used
    logic [6:0]  fcol;               //map column being fetched
    logic [2:0]  fine;               //dot inside the tile

    logic [3:0]  cur_pal, nxt_pal;   //palette of this tile and the next
    logic [15:0] cur_p01, cur_p23;   //planes of this tile
    logic [15:0] nxt_p01, nxt_p23;   //planes of the next tile

    logic [2:0]  fstate;             //fetch state
    logic        two;                //fetching the first two tiles of a line
    logic [3:0]  f_pal;              //palette being fetched
    logic [11:0] f_tile;             //tile number being fetched
    logic [15:0] f_p01;              //planes 0 and 1 being fetched

    logic [8:0]  vmask;              //map height mask
    logic [14:0] bat_addr;           //address of the map word

    //map is 32, 64 or 128 tiles wide and 32 or 64 tiles tall
    //map address is {row, column}
    always_comb begin
        if (mwr[5:4] == 2'd0)
            bat_addr = {4'd0, v[8:3], fcol[4:0]};    //32 wide
        else if (mwr[5:4] == 2'd1)
            bat_addr = {3'd0, v[8:3], fcol[5:0]};    //64 wide
        else
            bat_addr = {2'd0, v[8:3], fcol[6:0]};    //128 wide

        if (mwr[6])
            vmask = 9'h1FF;                          //64 tall
        else
            vmask = 9'h0FF;                          //32 tall
    end

    //scroll for the next line is taken at the end of this line (line_latch)
    //a byr write shows up on the next line as byr + 1 like the real vdc
    //so it does not matter where in the line the cpu wrote it
    logic       y_pend;              //byr was written this line
    logic [9:0] bxr_l;               //x scroll for the next line

    always_ff @(posedge clk) begin
        if (reset) begin
            yscr   <= 9'd0;
            y_pend <= 1'b0;
            bxr_l  <= 10'd0;
        end
        else begin
            if (line_latch) begin
                bxr_l <= bxr;
                if (latch_first)
                    yscr <= byr;             //first line starts at byr
                else if (y_pend)
                    yscr <= byr + 9'd1;      //byr was changed
                else
                    yscr <= yscr + 9'd1;     //next line down
            end
            if (byr_wr)
                y_pend <= 1'b1;
            else if (line_latch)
                y_pend <= 1'b0;
        end
    end

    //vram address for each fetch state
    //map word, then planes 0 and 1, then planes 2 and 3
    always_comb begin
        b_req  = 1'b0;
        b_addr = 15'd0;
        if (fstate == F_BAT) begin
            b_req  = 1'b1;
            b_addr = bat_addr;
        end
        else if (fstate == F_P01) begin
            b_req  = 1'b1;
            b_addr = {b_rdata[10:0], 1'b0, v[2:0]};  //tile * 16 + row
        end
        else if (fstate == F_P23) begin
            b_req  = 1'b1;
            b_addr = {f_tile[10:0], 1'b1, v[2:0]};   //tile * 16 + 8 + row
        end
    end

    //color of the dot being drawn
    //bit 7 of each plane is the left dot
    logic [3:0] color;
    logic [2:0] bit_i;
    assign bit_i = 3'd7 - fine;
    //low byte of a plane word is one plane and the high byte is the other
    assign color = {cur_p23[{1'b1, bit_i}], cur_p23[{1'b0, bit_i}], cur_p01[{1'b1, bit_i}], cur_p01[{1'b0, bit_i}]};

    always_ff @(posedge clk) begin
        if (reset) begin
            fstate  <= F_IDLE;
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
            if (fstate == F_BAT) begin
                fstate <= F_P01;
            end
            else if (fstate == F_P01) begin
                f_pal  <= b_rdata[15:12];            //map word has the palette
                f_tile <= b_rdata[11:0];             //and the tile number
                fstate <= F_P23;
            end
            else if (fstate == F_P23) begin
                f_p01  <= b_rdata;                   //planes 0 and 1
                fstate <= F_DONE;
            end
            else if (fstate == F_DONE) begin
                if (two) begin
                    //first tile of the line goes straight to cur
                    cur_pal <= f_pal;
                    cur_p01 <= f_p01;
                    cur_p23 <= b_rdata;
                    two     <= 1'b0;
                    fcol    <= fcol + 7'd1;
                    fstate  <= F_BAT;                //go get the second one
                end
                else begin
                    //tile after this one waits in nxt
                    nxt_pal <= f_pal;
                    nxt_p01 <= f_p01;
                    nxt_p23 <= b_rdata;
                    fstate  <= F_IDLE;
                end
            end

            //start of a line, take the scroll and get the first two tiles
            if (pre_hdw) begin
                v      <= yscr & vmask;
                fine   <= bxr_l[2:0];
                fcol   <= bxr_l[9:3];
                two    <= 1'b1;
                fstate <= F_BAT;
            end
            else if (dot_en && dot_pic) begin
                bg_pix <= {cur_pal, color};          //draw a dot
                fine   <= fine + 3'd1;
                if (fine == 3'd7) begin
                    //end of the tile, move to the next one and fetch the one after
                    cur_pal <= nxt_pal;
                    cur_p01 <= nxt_p01;
                    cur_p23 <= nxt_p23;
                    fcol    <= fcol + 7'd1;
                    fstate  <= F_BAT;
                end
            end
        end
    end

endmodule
