/*
The interrupt controller is almost directly copied from the documentation, but done so manually without AI. The only differences from the original are 
that the _cpu module we created with AI handles the priority and vectors based on addresses wereas it was done in this file in the original implemeenatiation, 
and additionally we decided to only clear the mask to 0 which keeps everything enabled, different from the orignial implementation

*/


`timescale 1ns / 1ps

//huc6280 irq
//interrupt controller inside the cpu chip
//x1402 is disable mask
    //bit 0 irq2
    //bit 1 irq1
    //bit 2 timer (1 means off)
//reading x1403 gives pending bits in same order
//writing to x1403 clears timer interrupt
//pending bits show request lines even if masked

module huc6280_irq (
    input  logic        clk,             
    input  logic        reset,           

    input  logic        wr,              //write srtb for x1400
    input  logic [1:0]  a,               
    input  logic [7:0]  din,             

    input  logic        irq2_in,         //irq2 request
    input  logic        irq1_in,         //irq1 request frmo  vdc
    input  logic        tiq_in,          //timer request

    output logic [2:0]  mask,            //disable mask
    output logic [2:0]  status,
    output logic        tiq_ack,         //clear timer interrupt

    output logic        req_irq2,        //requests that aren'tmasked
    output logic        req_irq1,
    output logic        req_tiq
);

    //mask register
    always_ff @(posedge clk) begin
        if (reset)
            mask <= 3'b000;
        else if (wr && a == 2'd2)
            mask <= din[2:0];
    end

    assign tiq_ack  = wr && (a == 2'd3);                 //write to x1403
    assign status   = {tiq_in, irq1_in, irq2_in};

    //the cpu still checks its own I flag
    assign req_irq2 = irq2_in & ~mask[0];
    assign req_irq1 = irq1_in & ~mask[1];
    assign req_tiq  = tiq_in  & ~mask[2];

endmodule
