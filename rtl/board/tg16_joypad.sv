//This module was written manually using information from tg16 documentation

`timescale 1ns / 1ps

//tg16 joypad
//acts like the normal 2 button tg16 controller
//    //bit 0 I, bit 1 II, bit 2 select, bit 3 run
//    //bit 4 up, bit 5 right, bit 6 down, bit 7 left 1 means pressed 0 means not

module tg16_joypad (
    input  logic        sel,       //which half of the buttons
    input  logic        clr,
    input  logic [7:0]  buttons,   //from the keyboard
    output logic [3:0]  k          //data lines back to cpu
);

    always_comb begin
        if (clr)
            k = 4'b0000;
        else if (sel)
            k = ~buttons[7:4];         //directions (flipped so pressed is 0)
        else
            k = ~buttons[3:0];         //buttons (flipped so presed is 0)
    end

endmodule
