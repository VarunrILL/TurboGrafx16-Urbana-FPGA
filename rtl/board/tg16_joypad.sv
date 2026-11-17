//------------------------------------------------------------------------------
// tg16_joypad.sv
//
// Model of the standard 2-button TurboGrafx-16 pad.  The real pad is a 74HC157
// multiplexer: the console drives SEL and CLR and reads four data lines that
// are LOW when a button is pressed.
//
//      CLR = 1            -> all four lines read 0
//      SEL = 1 (CLR = 0)  -> { LEFT, DOWN, RIGHT, UP }
//      SEL = 0 (CLR = 0)  -> { RUN, SELECT, II, I }
//
// buttons[] is active HIGH (1 = pressed), in this order:
//      bit 0 = I       bit 1 = II      bit 2 = SELECT  bit 3 = RUN
//      bit 4 = UP      bit 5 = RIGHT   bit 6 = DOWN    bit 7 = LEFT
// The MicroBlaze writes this byte from the USB keyboard.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module tg16_joypad (
    input  logic        sel,
    input  logic        clr,
    input  logic [7:0]  buttons,
    output logic [3:0]  k
);

    always_comb begin
        if (clr)      k = 4'b0000;
        else if (sel) k = ~buttons[7:4];
        else          k = ~buttons[3:0];
    end

endmodule
