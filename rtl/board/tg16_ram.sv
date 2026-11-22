`timescale 1ns / 1ps

//tg16 ram
//8 KB work ram of the console (banks $F8 to $FB)
//written this way so vivado makes a block ram

module tg16_ram #(
    parameter ADDR_W = 13                //13 address bits is 8192 bytes
) (
    input  logic              clk,       //cpu clock
    input  logic              we,        //write enable
    input  logic [ADDR_W-1:0] addr,      //address
    input  logic [7:0]        din,       //byte to write
    output logic [7:0]        dout       //byte read, one clock later
);

    logic [7:0] mem [0:2**ADDR_W-1];     //the memory

    //start with all zeros so sim and the board match
    initial begin
        for (int i = 0; i < 2**ADDR_W; i++)
            mem[i] = 8'h00;
    end

    //plain always because the initial block also writes mem
    always @(posedge clk) begin
        if (we)
            mem[addr] <= din;            //write
        dout <= mem[addr];               //read
    end

endmodule
