`timescale 1ns / 1ps

//huc6280 timer
//7 bit timer inside the cpu chip
//writing $0C00 sets the reload value
//reading $0C00 gives the counter
//writing $0C01 bit 0 turns it on, turning it on loads the counter
//a prescaler divides 7.16 MHz by 1024, each tick counts down by 1
//at 0 it reloads and sets the interrupt
//so the time is (reload + 1) * 1024 cycles of 7.16 MHz
//the interrupt stays on until the cpu writes $1403

module huc6280_timer (
    input  logic        clk,             //cpu clock
    input  logic        reset,           //reset
    input  logic        ce_7m,           //7.16 MHz enable, not changed by CSL or CSH

    input  logic        wr,              //write strobe for $0C00
    input  logic        a0,              //0 is $0C00, 1 is $0C01
    input  logic [7:0]  din,             //data from the cpu
    input  logic        irq_ack,         //cpu wrote $1403

    output logic [6:0]  value,           //counter for reads
    output logic        irq              //timer interrupt
);

    logic [6:0] reload;                  //reload value
    logic [6:0] counter;                 //the counter
    logic [9:0] prescale;                //divide by 1024
    logic       enable;                  //timer on

    assign value = counter;

    always_ff @(posedge clk) begin
        if (reset) begin
            reload   <= 7'd0;
            counter  <= 7'd0;
            prescale <= 10'd1023;
            enable   <= 1'b0;
            irq      <= 1'b0;
        end
        else begin
            //counting
            if (enable && ce_7m) begin
                if (prescale == 10'd0) begin
                    prescale <= 10'd1023;            //1024 cycles went by
                    if (counter == 7'd0) begin
                        counter <= reload;           //reload
                        irq     <= 1'b1;             //interrupt
                    end
                    else begin
                        counter <= counter - 7'd1;   //count down
                    end
                end
                else begin
                    prescale <= prescale - 10'd1;
                end
            end

            //register writes
            if (wr) begin
                if (!a0) begin
                    reload <= din[6:0];              //$0C00
                end
                else begin
                    enable <= din[0];                //$0C01
                    if (din[0] && !enable) begin
                        counter  <= reload;          //just turned on, load the counter
                        prescale <= 10'd1023;
                    end
                end
            end

            if (irq_ack)
                irq <= 1'b0;                         //cpu cleared it
        end
    end

endmodule
