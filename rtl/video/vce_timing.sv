`timescale 1ns / 1ps

module vce_timing #(
    parameter int LINE_CLKS   = 2730,
    parameter int FRAME_LINES = 263,
    parameter int HSYNC_CLKS  = 474,
    parameter int VSYNC_LINES = 3,
    parameter int H_START     = 64,
    parameter int V_START     = 18
) (
    input  logic        clk,
    input  logic        reset,
    input  logic [1:0]  dot_mode,

    output logic        dot_en,
    output logic        hsync_n,
    output logic        vsync_n,
    output logic [9:0]  dot_x,
    output logic [8:0]  line_y,

    //frame buffer window, 256 x 240
    output logic        fb_we,
    output logic [7:0]  fb_x,
    output logic [7:0]  fb_y,
    output logic [15:0] fb_addr
);

    logic [11:0] hcnt;
    logic [8:0]  vcnt;
    logic [3:0]  div;
    logic [9:0]  dx;
    logic [3:0]  period;
    logic        in_x, in_y;

    //5.37 MHz, 7.16 MHz, 10.74 MHz
    always_comb begin
        case (dot_mode)
            2'd0:    period = 4'd8;
            2'd1:    period = 4'd6;
            default: period = 4'd4;
        endcase
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            hcnt <= 12'd0;
            vcnt <= 9'd0;
            div  <= 4'd0;
            dx   <= 10'd0;
        end
        else if (hcnt == LINE_CLKS - 1) begin
            hcnt <= 12'd0;
            div  <= 4'd0;
            dx   <= 10'd0;
            if (vcnt == FRAME_LINES - 1)
                vcnt <= 9'd0;
            else
                vcnt <= vcnt + 9'd1;
        end
        else begin
            hcnt <= hcnt + 12'd1;
            if (div == period - 4'd1)
                div <= 4'd0;
            else
                div <= div + 4'd1;
            if (dot_en)
                dx <= dx + 10'd1;
        end
    end

    assign dot_en  = (div == 4'd0);
    assign hsync_n = ~(hcnt < HSYNC_CLKS);
    assign vsync_n = ~(vcnt < VSYNC_LINES);
    assign dot_x   = dx;
    assign line_y  = vcnt;

    assign in_x = (dx >= H_START) && (dx < H_START + 256);
    assign in_y = (vcnt >= V_START) && (vcnt < V_START + 240);

    assign fb_we   = dot_en & in_x & in_y;
    assign fb_x    = 8'(dx - H_START);
    assign fb_y    = 8'(vcnt - V_START);
    assign fb_addr = {fb_y, fb_x};

endmodule
