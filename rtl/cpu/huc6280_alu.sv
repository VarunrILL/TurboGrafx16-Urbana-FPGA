//------------------------------------------------------------------------------
// huc6280_alu.sv
//
// Combinational 8-bit ALU for the HuC6280.
//   - Two-operand functions use a (register or memory) and b (memory/immediate).
//   - One-operand functions (shifts, INC, DEC) work on a.
//   - ADC and SBC honour decimal (BCD) mode when dec = 1.
// The N and Z flags are derived from y by the CPU, so they are not outputs here.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module huc6280_alu
    import huc6280_pkg::*;
(
    input  alu_op_t     op,
    input  logic [7:0]  a,
    input  logic [7:0]  b,
    input  logic        c_in,       // carry flag in
    input  logic        dec,        // 1 = decimal mode (ADC / SBC only)
    output logic [7:0]  y,
    output logic        c_out,      // carry flag out
    output logic        v_out       // overflow flag out (binary ADC / SBC)
);

    // ---- binary add / subtract ----------------------------------------------
    logic [8:0] bin_add, bin_sub, bin_cmp;
    assign bin_add = {1'b0, a} + {1'b0, b} + {8'b0, c_in};
    assign bin_sub = {1'b0, a} - {1'b0, b} - {8'b0, ~c_in};
    assign bin_cmp = {1'b0, a} - {1'b0, b};

    // ---- decimal add: adjust each nibble that went past 9 -------------------
    logic [4:0] dadd_lo, dadd_hi, dadd_lo_adj, dadd_hi_adj;
    logic       dadd_lo_carry;
    always_comb begin
        dadd_lo       = {1'b0, a[3:0]} + {1'b0, b[3:0]} + {4'b0, c_in};
        dadd_lo_carry = (dadd_lo > 5'd9);
        dadd_lo_adj   = dadd_lo_carry ? (dadd_lo + 5'd6) : dadd_lo;
        dadd_hi       = {1'b0, a[7:4]} + {1'b0, b[7:4]} + {4'b0, dadd_lo_carry};
        dadd_hi_adj   = (dadd_hi > 5'd9) ? (dadd_hi + 5'd6) : dadd_hi;
    end

    // ---- decimal subtract: adjust each nibble that borrowed -----------------
    logic [4:0] dsub_lo, dsub_hi, dsub_lo_adj, dsub_hi_adj;
    always_comb begin
        dsub_lo     = {1'b0, a[3:0]} - {1'b0, b[3:0]} - {4'b0, ~c_in};
        dsub_lo_adj = dsub_lo[4] ? (dsub_lo - 5'd6) : dsub_lo;
        dsub_hi     = {1'b0, a[7:4]} - {1'b0, b[7:4]} - {4'b0, dsub_lo[4]};
        dsub_hi_adj = dsub_hi[4] ? (dsub_hi - 5'd6) : dsub_hi;
    end

    always_comb begin
        y     = b;
        c_out = c_in;
        v_out = 1'b0;

        unique case (op)
            ALU_PASS: y = b;

            ALU_ADC: begin
                if (dec) begin
                    y     = {dadd_hi_adj[3:0], dadd_lo_adj[3:0]};
                    c_out = (dadd_hi > 5'd9);
                end else begin
                    y     = bin_add[7:0];
                    c_out = bin_add[8];
                end
                // overflow: both inputs have the same sign and the sum does not
                v_out = (~(a[7] ^ b[7])) & (a[7] ^ bin_add[7]);
            end

            ALU_SBC: begin
                if (dec) y = {dsub_hi_adj[3:0], dsub_lo_adj[3:0]};
                else     y = bin_sub[7:0];
                c_out = ~bin_sub[8];            // carry = "no borrow" in both modes
                v_out = (a[7] ^ b[7]) & (a[7] ^ bin_sub[7]);
            end

            ALU_AND: y = a & b;
            ALU_ORA: y = a | b;
            ALU_EOR: y = a ^ b;

            ALU_CMP: begin
                y     = bin_cmp[7:0];
                c_out = ~bin_cmp[8];            // carry set when a >= b
            end

            ALU_ASL: begin y = {a[6:0], 1'b0}; c_out = a[7]; end
            ALU_LSR: begin y = {1'b0, a[7:1]}; c_out = a[0]; end
            ALU_ROL: begin y = {a[6:0], c_in}; c_out = a[7]; end
            ALU_ROR: begin y = {c_in, a[7:1]}; c_out = a[0]; end

            ALU_INC: y = a + 8'd1;
            ALU_DEC: y = a - 8'd1;

            default: y = b;
        endcase
    end

endmodule
