/*
This file was written by hand originally, but due to bugs we were having with the clocks AI went
over it and fixed bugged after reading the entire collection of cpu modules

*/

`timescale 1ns / 1ps

//huc6280 timer
//7 bit timer inside cpu
//writing tpo x0C00 sets reload value
//reading x0C00 gives counter
//writing to x0C01 bit 0 turns it on (loads the counter)
//we divide the 7.16 MHz by 1024 (each tick counts down by 1)
//at 0 reload and set interrupt
//total time is (reload + 1) * 1024 cycles of 7.16 MHz
//interrupt stays on until the cpu writes to x1403

module huc6280_timer (
    input  logic        clk,             
    input  logic        reset,           
    input  logic        ce_7m,           //7.16 MHz enable (not changed by CSL or CSH)

    input  logic        wr,              //write strb for x0C00
    input  logic        a0,              
    input  logic [7:0]  din,             
    input  logic        irq_ack,         //cpu wrote x1403

    output logic [6:0]  value,           //counter for reads
    output logic        irq              //timer interrupt
);

    logic [6:0] reload;                  
    logic [6:0] counter;                 
    logic [9:0] prescale;                //divider by 1024
    logic       enable;                  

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
