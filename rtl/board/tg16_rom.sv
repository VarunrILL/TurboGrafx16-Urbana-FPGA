`timescale 1ns / 1ps

//tg16 rom
//game rom in block ram, filled from a .mem file
//the .mem file has one hex byte per line
//the .mem file has to be added to the vivado project so it can be found

module tg16_rom #(
    parameter INIT_FILE = "checkpoint_demo.mem",   //file to load
    parameter ADDR_W    = 13                       //13 address bits is 8 KB
) (
    input  logic              clk,       //cpu clock
    input  logic [ADDR_W-1:0] addr,      //address
    output logic [7:0]        dout       //byte read, one clock later
);

    logic [7:0] mem [0:2**ADDR_W-1];     //the rom

    //load the file at the start
    initial begin
        $readmemh(INIT_FILE, mem);
    end

    //read
    always @(posedge clk) begin
        dout <= mem[addr];
    end

endmodule
