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
