`timescale 1ns / 1ps

//tg16 joypad
//acts like the normal 2 button tg16 controller
//real pad is a 74HC157 mux, console sets sel and clr then reads 4 lines back
//line reads 0 when button is pressed
//clr = 1    all 4 lines are 0
//sel = 1    left, down, right, up
//sel = 0    run, select, II, I
//buttons input is 1 for pressed
//    //bit 0 I, bit 1 II, bit 2 select, bit 3 run
//    //bit 4 up, bit 5 right, bit 6 down, bit 7 left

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
