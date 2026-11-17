//------------------------------------------------------------------------------
// huc6280_ce_gen.sv
//
// Clock-enable generator.  Nothing in this design uses a divided clock; every
// flip-flop runs on clk and slower parts are paced with one-clock enable pulses.
//
//   ce_7m  : one pulse every CLK_DIV clocks (7.16 MHz when clk = 42.95 MHz)
//   cpu_ce : the CPU cycle enable.  Same as ce_7m in high-speed mode (CSH),
//            every 4th ce_7m in low-speed mode (CSL / after reset) = 1.79 MHz.
//
// CLK_DIV must be at least 2 so synchronous (block RAM) memories have a full
// clock to answer before the CPU samples the data bus.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module huc6280_ce_gen #(
    parameter int CLK_DIV = 6
) (
    input  logic clk,
    input  logic reset,
    input  logic speed_hi,
    output logic ce_7m,
    output logic cpu_ce
);

    localparam int DIV_MAX = CLK_DIV - 1;

    logic [7:0] div_cnt;
    logic [1:0] slow_cnt;

    always_ff @(posedge clk) begin
        if (reset) begin
            div_cnt  <= 8'd0;
            slow_cnt <= 2'd0;
        end else begin
            if (ce_7m) begin
                div_cnt  <= 8'd0;
                slow_cnt <= slow_cnt + 2'd1;
            end else begin
                div_cnt  <= div_cnt + 8'd1;
            end
        end
    end

    assign ce_7m  = (div_cnt == DIV_MAX[7:0]);
    assign cpu_ce = ce_7m & (speed_hi | (slow_cnt == 2'd3));

endmodule
