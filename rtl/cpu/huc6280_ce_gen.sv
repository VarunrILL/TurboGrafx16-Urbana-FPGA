/* This file was coded manually, but used AI guidance to help us understand how the clock should be implemented.
This is because the cpu has both fast and slow modes, which we had trouble understanding within the documentation
We also used AI to check our module and help us made sure clocks and clock counters would run in sync
*/

`timescale 1ns / 1ps

//huc6280 ce gen
//makes clock enables, everything runs on clk but slower parts use enables
//ce_7m = one pulse every CLK_DIV clocks (which is 7.16 MHz when clk is 43 MHz)
//cpu_ce = the cpu cycle (same as ce_7m in fast mode (CSH))
//in slow mode (CSL and after reset) enables are every 4th ce_7m (which is 1.79 MHz)
//CLK_DIV must be at least 2 so block ram has enough time to respond

module huc6280_ce_gen #(
    parameter CLK_DIV = 6                //clocks per 7.16 MHz cycle
) (
    input  logic clk,                    //cpu clock
    input  logic reset,                  
    input  logic speed_hi,               //if high then it is in fast mode
    output logic ce_7m,                  //7.16 MHz enable
    output logic cpu_ce                  //cpu cycle enable
);

    logic [7:0] div_cnt;                 //clock count in 7.16 MHz cycle
    logic [1:0] slow_cnt;                //clock count in slow mode

    always_ff @(posedge clk) begin
        if (reset) begin
            div_cnt  <= 8'd0;
            slow_cnt <= 2'd0;
        end
        else begin
            if (ce_7m) begin
                div_cnt  <= 8'd0;                //start next cycle
                slow_cnt <= slow_cnt + 2'd1;     //count cycles 0 to 3
            end
            else begin
                div_cnt  <= div_cnt + 8'd1;
            end
        end
    end

    assign ce_7m  = (div_cnt == CLK_DIV - 1);                    //last clock of cycle
    assign cpu_ce = ce_7m & (speed_hi | (slow_cnt == 2'd3));     //every cycle or every 4th

endmodule
