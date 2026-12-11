//Written manually, had to learn how to read mem files in order to create this file

`timescale 1ns / 1ps

//tg16 rom
//rom in block ram, loaded from a .mem file (one hex byte per line)
//.mem file has to be added to the vivado project or it wont be found

module tg16_rom #(
    parameter INIT_FILE = "checkpoint_demo.mem",
    parameter ADDR_W    = 13                       //13 bits = 8 KB
) (
    input  logic              clk,
    input  logic [ADDR_W-1:0] addr,
    output logic [7:0]        dout       //one clock later
);

    logic [7:0] mem [0:2**ADDR_W-1];

    initial begin
        $readmemh(INIT_FILE, mem);
    end

    always @(posedge clk) begin
        dout <= mem[addr];
    end

endmodule
