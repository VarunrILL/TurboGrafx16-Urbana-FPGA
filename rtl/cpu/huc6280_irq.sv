//------------------------------------------------------------------------------
// huc6280_irq.sv
//
// Interrupt controller inside the HuC6280.
//   $1402 : disable mask   bit 0 = IRQ2, bit 1 = IRQ1, bit 2 = timer (1 = disabled)
//   $1403 : read  = pending  bit 0 = IRQ2, bit 1 = IRQ1, bit 2 = timer
//           write = acknowledge the timer interrupt (any value)
//
// The pending bits show the raw request lines, whether or not they are masked.
// The req_* outputs go to the CPU, which still applies its own I flag.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module huc6280_irq (
    input  logic        clk,
    input  logic        reset,

    input  logic        wr,             // one-clock write strobe for $1400-$17FF
    input  logic [1:0]  a,
    input  logic [7:0]  din,

    input  logic        irq2_in,        // external request lines, active high
    input  logic        irq1_in,
    input  logic        tiq_in,         // from huc6280_timer

    output logic [2:0]  mask,
    output logic [2:0]  status,
    output logic        tiq_ack,        // to huc6280_timer

    output logic        req_irq2,
    output logic        req_irq1,
    output logic        req_tiq
);

    always_ff @(posedge clk) begin
        if (reset)                  mask <= 3'b000;
        else if (wr && a == 2'd2)   mask <= din[2:0];
    end

    assign tiq_ack  = wr && (a == 2'd3);
    assign status   = {tiq_in, irq1_in, irq2_in};

    assign req_irq2 = irq2_in & ~mask[0];
    assign req_irq1 = irq1_in & ~mask[1];
    assign req_tiq  = tiq_in  & ~mask[2];

endmodule
