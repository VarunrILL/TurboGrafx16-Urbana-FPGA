`timescale 1ns / 1ps

//huc6280 irq
//interrupt controller inside the cpu chip
//$1402 is the disable mask, bit 0 irq2, bit 1 irq1, bit 2 timer, 1 means off
//reading $1403 gives the pending bits in the same order
//writing $1403 clears the timer interrupt
//the pending bits show the request lines even if they are masked

module huc6280_irq (
    input  logic        clk,             //cpu clock
    input  logic        reset,           //reset

    input  logic        wr,              //write strobe for $1400
    input  logic [1:0]  a,               //register
    input  logic [7:0]  din,             //data from the cpu

    input  logic        irq2_in,         //irq2 request
    input  logic        irq1_in,         //irq1 request from the vdc
    input  logic        tiq_in,          //timer request

    output logic [2:0]  mask,            //disable mask
    output logic [2:0]  status,          //pending bits
    output logic        tiq_ack,         //clear the timer interrupt

    output logic        req_irq2,        //requests that are not masked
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

    assign tiq_ack  = wr && (a == 2'd3);                 //write to $1403
    assign status   = {tiq_in, irq1_in, irq2_in};

    //the cpu still checks its own I flag
    assign req_irq2 = irq2_in & ~mask[0];
    assign req_irq1 = irq1_in & ~mask[1];
    assign req_tiq  = tiq_in  & ~mask[2];

endmodule
