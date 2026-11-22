`timescale 1ns / 1ps

//psg dac
//turns one 16 bit sound sample into a 1 bit stream for the audio pin
//the filter on the board smooths the bits back into sound

module psg_dac (
    input  logic               clk,      //cpu clock
    input  logic               reset,    //reset
    input  logic signed [15:0] sample,   //sound sample from the psg
    input  logic               mute,     //1 means no sound
    input  logic [2:0]         vol,      //volume 0 to 7, 7 is loudest
    output logic               out       //bit that goes to the audio pin
);

    logic signed [15:0] scaled;   //sample after the volume
    logic [15:0]        level;    //sample as an unsigned number
    logic [16:0]        acc;      //adder that makes the bit stream

    //volume
    //each step down shifts right one more time so the sound is half as loud
    always_comb begin
        case (vol)
            3'd7:    scaled = sample;          //full volume
            3'd6:    scaled = sample >>> 1;    //half
            3'd5:    scaled = sample >>> 2;    //quarter
            3'd4:    scaled = sample >>> 3;    //eighth
            3'd3:    scaled = sample >>> 4;
            3'd2:    scaled = sample >>> 5;
            3'd1:    scaled = sample >>> 6;
            default: scaled = sample >>> 7;    //quietest
        endcase
    end

    //signed to unsigned
    //flipping the top bit adds 32768 so 0 becomes the middle
    always_comb begin
        if (mute)
            level = 16'h8000;                          //middle value is silence
        else
            level = {~scaled[15], scaled[14:0]};       //flip the sign bit
    end

    //sigma delta
    //add the level every clock and send out the carry bit
    //a bigger level makes more 1s so the pin is high more of the time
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
