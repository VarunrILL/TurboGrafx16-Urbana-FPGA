`timescale 1ns / 1ps

//tg16 joypad
//acts like the normal 2 button controller
//the real one is a 74HC157 mux, the console sets sel and clr and reads 4 lines
//a line reads 0 when its button is pressed
//clr = 1          all 4 lines are 0
//sel = 1          left, down, right, up
//sel = 0          run, select, II, I
//buttons is 1 for pressed
//bit 0 I, bit 1 II, bit 2 select, bit 3 run
//bit 4 up, bit 5 right, bit 6 down, bit 7 left

module tg16_joypad (
    input  logic        sel,       //which half of the buttons
    input  logic        clr,       //clear
    input  logic [7:0]  buttons,   //buttons from the keyboard
    output logic [3:0]  k          //4 data lines back to the cpu
);

    always_comb begin
        if (clr)
            k = 4'b0000;               //clear makes all lines 0
        else if (sel)
            k = ~buttons[7:4];         //directions, flipped so pressed is 0
        else
            k = ~buttons[3:0];         //buttons, flipped so pressed is 0
    end

endmodule
