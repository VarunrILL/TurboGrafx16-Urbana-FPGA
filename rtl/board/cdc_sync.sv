`timescale 1ns / 1ps

//cdc sync
//two flip flops in a row for a slow signal coming from another clock
//used for switches and for the joypad byte from the microblaze

module cdc_sync #(
    parameter WIDTH = 1                  //how many bits
) (
    input  logic             clk,        //clock of the side that reads it
    input  logic [WIDTH-1:0] d,          //signal from the other clock
    output logic [WIDTH-1:0] q           //safe to use on clk
);

    //ASYNC_REG tells vivado to put these two flops right next to each other
    (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] meta;   //first flop, can be unstable
    (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] sync;   //second flop, stable

    always_ff @(posedge clk) begin
        meta <= d;       //catch the signal
        sync <= meta;    //give it a clock to settle
    end

    assign q = sync;     //output the settled value

endmodule
