//------------------------------------------------------------------------------
// huc6280_timer.sv
//
// The 7-bit interval timer inside the HuC6280.
//   $0C00 (a0 = 0) write : reload value (7 bits)
//   $0C00          read  : current counter value
//   $0C01 (a0 = 1) write : bit 0 = enable.  A 0 -> 1 change reloads the counter.
//
// A 10-bit prescaler divides the 7.16 MHz clock by 1024.  Each prescaler tick
// decrements the counter; when the counter is 0 it reloads and raises the timer
// interrupt.  Period = (reload + 1) * 1024 cycles of 7.16 MHz.
// The interrupt stays high until the CPU writes to $1403 (irq_ack).
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module huc6280_timer (
    input  logic        clk,
    input  logic        reset,
    input  logic        ce_7m,          // one pulse per 7.16 MHz cycle (not affected by CSL/CSH)

    input  logic        wr,             // one-clock write strobe for $0C00-$0FFF
    input  logic        a0,
    input  logic [7:0]  din,
    input  logic        irq_ack,        // one-clock strobe: write to $1403

    output logic [6:0]  value,
    output logic        irq
);

    logic [6:0] reload;
    logic [6:0] counter;
    logic [9:0] prescale;
    logic       enable;

    assign value = counter;

    always_ff @(posedge clk) begin
        if (reset) begin
            reload   <= 7'd0;
            counter  <= 7'd0;
            prescale <= 10'd1023;
            enable   <= 1'b0;
            irq      <= 1'b0;
        end else begin
            // ---- counting ----------------------------------------------------
            if (enable && ce_7m) begin
                if (prescale == 10'd0) begin
                    prescale <= 10'd1023;
                    if (counter == 7'd0) begin
                        counter <= reload;
                        irq     <= 1'b1;
                    end else begin
                        counter <= counter - 7'd1;
                    end
                end else begin
                    prescale <= prescale - 10'd1;
                end
            end

            // ---- register writes ---------------------------------------------
            if (wr) begin
                if (!a0) begin
                    reload <= din[6:0];
                end else begin
                    enable <= din[0];
                    if (din[0] && !enable) begin        // start: load the counter
                        counter  <= reload;
                        prescale <= 10'd1023;
                    end
                end
            end

            if (irq_ack) irq <= 1'b0;
        end
    end

endmodule
