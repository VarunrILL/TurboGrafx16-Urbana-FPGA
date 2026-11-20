`timescale 1ns / 1ps

//32 x 16 grid of cells, one cell per palette entry
module vce_test_pattern (
    input  logic [7:0] fb_x,
    input  logic [7:0] fb_y,
    output logic [8:0] index
);

    logic [4:0] col;
    logic [7:0] row;

    assign col   = fb_x[7:3];
    assign row   = fb_y / 8'd15;
    assign index = {row[3:0], col};

endmodule
