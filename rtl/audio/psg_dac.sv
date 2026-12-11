//This file was generated with AI using prompt
/*Can you write me a SystemVerilog module called psg_dac for my FPGA project? It turns one 16 bit sound sample into a 1 bit stream for an audio pin, kind of like a simple sigma delta DAC.

Ports:
input logic clk, input logic reset, input logic signed [15:0] sample, input logic mute, input logic [2:0] vol, output logic out

How it should work:
- Volume: use a case statement on vol where 7 is full volume and each step down shifts the sample right by one more (arithmetic shift, >>>), so 6 is >>> 1, 5 is >>> 2, all the way down to 0 being >>> 7.
- Then turn the signed sample into an unsigned level by flipping the top bit, so 0 becomes the middle value. If mute is 1, just set the level to 16'h8000 (the middle, which is silence).
- Sigma delta: have a 17 bit accumulator. Every clock, add the level to the low 16 bits of the accumulator, and the output bit is the carry (bit 16). On reset, clear the accumulator and set out to 0. */

`timescale 1ns / 1ps

//psg dac
//turns one 16 bit sound sample into 1 bit stream for audio pin
//filter on the board smooths the bits back into sound

module psg_dac (
    input  logic               clk,      
    input  logic               reset,    
    input  logic signed [15:0] sample,   
    input  logic               mute,     //1 means it's muted
    input  logic [2:0]         vol,      //volume ranges from 0 to 7
    output logic               out       //bit that goes out to audio pin
);

    logic signed [15:0] scaled;   //audio data after volume
    logic [15:0]        level;    //audio data as unsigned number
    logic [16:0]        acc;      //adder that makes bit stream

    //volume
    //each step down shifts bits right one time so the sound is half as loud (divided by 2)
    always_comb begin
        case (vol)
            3'd7:    scaled = sample;          
            3'd6:    scaled = sample >>> 1;    
            3'd5:    scaled = sample >>> 2;    
            3'd4:    scaled = sample >>> 3;    
            3'd3:    scaled = sample >>> 4;
            3'd2:    scaled = sample >>> 5;
            3'd1:    scaled = sample >>> 6;
            default: scaled = sample >>> 7;    
        endcase
    end

    //signed to unsigned conversion (fliping the top bit adds 32768 so 0 becomes middle)
    always_comb begin
        if (mute)
            level = 16'h8000;                          //middle value is removed
        else
            level = {~scaled[15], scaled[14:0]};       //flip sign
    end

    //sigma delta
    //add level every clock and send out carry bit
    always_ff @(posedge clk) begin
        if (reset) begin
            acc <= 17'd0;      //clear the adder
            out <= 1'b0;       //pin low
        end
        else begin
            acc <= {1'b0, acc[15:0]} + {1'b0, level};   //keep the low 16 bits and add
            out <= acc[16];                              //carry out is the output bit
        end
    end

endmodule
