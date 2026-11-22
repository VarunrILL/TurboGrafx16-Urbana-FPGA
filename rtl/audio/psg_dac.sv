`timescale 1ns / 1ps

//1 bit sigma delta dac for one side of the audio jack
//the board filter turns the bit stream back into sound
//a 0 sample (or mute) gives an even 50 % stream, which is silence after the filter
//vol 7 = full, each step down halves the sound (6 dB)
module psg_dac (
    input  logic               clk,
    input  logic               reset,
    input  logic signed [15:0] sample,
    input  logic               mute,
    input  logic [2:0]         vol,
    output logic               out
);

    logic signed [15:0] scaled;
    logic [15:0]        level;
    logic [16:0]        acc;

    //volume, shift right by 0 to 7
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

    //signed to unsigned, 0 becomes 32768
    always_comb begin
        if (mute)
            level = 16'h8000;
        else
            level = {~scaled[15], scaled[14:0]};
    end

    //add every clock, the carry out is the output bit
    always_ff @(posedge clk) begin
        if (reset) begin
            acc <= 17'd0;
            out <= 1'b0;
        end
        else begin
            acc <= {1'b0, acc[15:0]} + {1'b0, level};
            out <= acc[16];
        end
    end

endmodule
