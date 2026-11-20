`timescale 1ns / 1ps

module vce_regs (
    input  logic       clk,
    input  logic       reset,

    //cpu bus
    input  logic       cs,
    input  logic       rd,
    input  logic       we,
    input  logic       stb,
    input  logic [2:0] addr,
    input  logic [7:0] din,
    output logic [7:0] dout,

    //control register
    output logic [1:0] dot_mode,
    output logic       grey,

    //palette lookup for the pixel path
    input  logic [8:0] pix_index,
    output logic [8:0] pix_color
);

    logic [7:0] ctrl;
    logic [8:0] cta;
    logic [8:0] pal_q;
    logic       access;
    logic       pal_we;
    logic [8:0] pal_wdata;

    //512 x 9 bit color table
    (* ram_style = "block" *) logic [8:0] pal [512];

    initial begin
        for (int i = 0; i < 512; i++) pal[i] = 9'd0;
    end

    assign access = cs & stb & (rd | we);

    always_comb begin
        pal_we    = 1'b0;
        pal_wdata = pal_q;
        if (access & we) begin
            if (addr == 3'd4) begin
                pal_we    = 1'b1;
                pal_wdata = {pal_q[8], din};
            end
            else if (addr == 3'd5) begin
                pal_we    = 1'b1;
                pal_wdata = {din[0], pal_q[7:0]};
            end
        end
    end

    always @(posedge clk) begin
        if (pal_we) pal[cta] <= pal_wdata;
        pal_q <= pal[cta];
    end

    always @(posedge clk) begin
        pix_color <= pal[pix_index];
    end

    always_ff @(posedge clk) begin
        if (reset) begin
            ctrl <= 8'h00;
            cta  <= 9'd0;
        end
        else if (access) begin
            if (we) begin
                case (addr)
                    3'd0: ctrl <= din;
                    3'd2: cta  <= {cta[8], din};
                    3'd3: cta  <= {din[0], cta[7:0]};
                    default: ;
                endcase
            end
            //only the high byte moves the address
            if (addr == 3'd5) cta <= cta + 9'd1;
        end
    end

    always_comb begin
        case (addr)
            3'd4:    dout = pal_q[7:0];
            3'd5:    dout = {7'b1111111, pal_q[8]};
            default: dout = 8'hFF;
        endcase
    end

    assign dot_mode = ctrl[1:0];
    assign grey     = ctrl[7];

endmodule
