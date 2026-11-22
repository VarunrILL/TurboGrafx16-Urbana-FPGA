`timescale 1ns / 1ps

//huc6280 ce gen
//makes the clock enables, everything runs on clk and slower parts use enable pulses
//ce_7m is one pulse every CLK_DIV clocks which is 7.16 MHz when clk is 43 MHz
//cpu_ce is the cpu cycle, same as ce_7m in fast mode (CSH)
//in slow mode (CSL and after reset) it is every 4th ce_7m which is 1.79 MHz
//CLK_DIV has to be at least 2 so block ram has a clock to answer

module huc6280_ce_gen #(
    parameter CLK_DIV = 6                //clocks per 7.16 MHz cycle
) (
    input  logic clk,                    //cpu clock
    input  logic reset,                  //reset
    input  logic speed_hi,               //1 is fast mode
    output logic ce_7m,                  //7.16 MHz enable
    output logic cpu_ce                  //cpu cycle enable
);

    logic [7:0] div_cnt;                 //counts clocks in a 7.16 MHz cycle
    logic [1:0] slow_cnt;                //counts 7.16 MHz cycles for slow mode

    always_ff @(posedge clk) begin
        if (reset) begin
            div_cnt  <= 8'd0;
            slow_cnt <= 2'd0;
        end
        else begin
            if (ce_7m) begin
                div_cnt  <= 8'd0;                //start the next cycle
                slow_cnt <= slow_cnt + 2'd1;     //count cycles 0 to 3
            end
            else begin
                div_cnt  <= div_cnt + 8'd1;
            end
        end
    end

    assign ce_7m  = (div_cnt == CLK_DIV - 1);                    //last clock of the cycle
    assign cpu_ce = ce_7m & (speed_hi | (slow_cnt == 2'd3));     //every cycle or every 4th

endmodule
