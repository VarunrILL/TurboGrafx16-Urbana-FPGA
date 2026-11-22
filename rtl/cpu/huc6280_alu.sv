`timescale 1ns / 1ps

//huc6280 alu
//8 bit alu
//two operand functions use a and b, one operand functions use a
//ADC and SBC do decimal math when dec is 1
//the cpu makes N and Z from y so they are not outputs here

module huc6280_alu
    import huc6280_pkg::*;
(
    input  alu_op_t     op,          //function
    input  logic [7:0]  a,           //first operand
    input  logic [7:0]  b,           //second operand
    input  logic        c_in,        //carry flag in
    input  logic        dec,         //decimal mode
    output logic [7:0]  y,           //result
    output logic        c_out,       //carry flag out
    output logic        v_out        //overflow flag out
);

    //binary add and subtract, 9 bits so the carry is bit 8
    logic [8:0] bin_add, bin_sub, bin_cmp;
    assign bin_add = {1'b0, a} + {1'b0, b} + {8'b0, c_in};
    assign bin_sub = {1'b0, a} - {1'b0, b} - {8'b0, ~c_in};
    assign bin_cmp = {1'b0, a} - {1'b0, b};

    //decimal add, add 6 to any digit that went past 9
    logic [4:0] dadd_lo, dadd_hi;            //each digit added
    logic [4:0] dadd_lo_adj, dadd_hi_adj;    //each digit fixed
    logic       dadd_lo_carry;               //low digit carried
    always_comb begin
        dadd_lo       = {1'b0, a[3:0]} + {1'b0, b[3:0]} + {4'b0, c_in};
        dadd_lo_carry = (dadd_lo > 5'd9);
        if (dadd_lo_carry)
            dadd_lo_adj = dadd_lo + 5'd6;
        else
            dadd_lo_adj = dadd_lo;
        dadd_hi = {1'b0, a[7:4]} + {1'b0, b[7:4]} + {4'b0, dadd_lo_carry};
        if (dadd_hi > 5'd9)
            dadd_hi_adj = dadd_hi + 5'd6;
        else
            dadd_hi_adj = dadd_hi;
    end

    //decimal subtract, take 6 off any digit that borrowed
    logic [4:0] dsub_lo, dsub_hi;
    logic [4:0] dsub_lo_adj, dsub_hi_adj;
    always_comb begin
        dsub_lo = {1'b0, a[3:0]} - {1'b0, b[3:0]} - {4'b0, ~c_in};
        if (dsub_lo[4])
            dsub_lo_adj = dsub_lo - 5'd6;
        else
            dsub_lo_adj = dsub_lo;
        dsub_hi = {1'b0, a[7:4]} - {1'b0, b[7:4]} - {4'b0, dsub_lo[4]};
        if (dsub_hi[4])
            dsub_hi_adj = dsub_hi - 5'd6;
        else
            dsub_hi_adj = dsub_hi;
    end

    always_comb begin
        //defaults
        y     = b;
        c_out = c_in;
        v_out = 1'b0;

        case (op)
            ALU_PASS: begin
                y = b;
            end

            ALU_ADC: begin
                if (dec) begin
                    y     = {dadd_hi_adj[3:0], dadd_lo_adj[3:0]};
                    c_out = (dadd_hi > 5'd9);
                end
                else begin
                    y     = bin_add[7:0];
                    c_out = bin_add[8];
                end
                //overflow when both inputs have the same sign and the answer does not
                v_out = (~(a[7] ^ b[7])) & (a[7] ^ bin_add[7]);
            end

            ALU_SBC: begin
                if (dec)
                    y = {dsub_hi_adj[3:0], dsub_lo_adj[3:0]};
                else
                    y = bin_sub[7:0];
                c_out = ~bin_sub[8];                 //carry means no borrow
                v_out = (a[7] ^ b[7]) & (a[7] ^ bin_sub[7]);
            end

            ALU_AND: y = a & b;
            ALU_ORA: y = a | b;
            ALU_EOR: y = a ^ b;

            ALU_CMP: begin
                y     = bin_cmp[7:0];
                c_out = ~bin_cmp[8];                 //carry when a >= b
            end

            ALU_ASL: begin
                y     = {a[6:0], 1'b0};
                c_out = a[7];
            end

            ALU_LSR: begin
                y     = {1'b0, a[7:1]};
                c_out = a[0];
            end

            ALU_ROL: begin
                y     = {a[6:0], c_in};
                c_out = a[7];
            end

            ALU_ROR: begin
                y     = {c_in, a[7:1]};
                c_out = a[0];
            end

            ALU_INC: y = a + 8'd1;
            ALU_DEC: y = a - 8'd1;

            default: y = b;
        endcase
    end

endmodule
