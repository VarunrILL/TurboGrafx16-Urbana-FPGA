//This file was written manually using documentation found online

`timescale 1ns / 1ps

//cdc sync
//two flip flops in a row for signals coming from a diferent clock
//we use it for the switches and the joypad byte from microblaze

module cdc_sync #(
    parameter WIDTH = 1
) (
    input  logic             clk,        //clock of the side reading it
    input  logic [WIDTH-1:0] d,
    output logic [WIDTH-1:0] q
);

    //ASYNC_REG makes vivado place the two flops next to each other
    (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] meta;   //first flop (can go metastable)
    (* ASYNC_REG = "TRUE" *) logic [WIDTH-1:0] sync;   //second flop

    always_ff @(posedge clk) begin
        meta <= d;
        sync <= meta;
    end

    assign q = sync;

endmodule
