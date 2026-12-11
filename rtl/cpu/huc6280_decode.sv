/*
This file was written manually, where each state was already implemented simialry in the software implementation,
and we simply rewrote it to fit in SystemVerilog context. (A non AI repeater tool was used in order to reduce the time extensive task)
*/

`timescale 1ns / 1ps

//huc6280 decode
//instruction decoder, one line for each opcode
//kind = which group of states the cpu goes through
//op = what the instruction does
//mode = addressing mode
//cycles = # of cpu cycles the instruction takes
//branches add 2 and block moves are counted by cpu

module huc6280_decode
    import huc6280_pkg::*;
(
    input  logic [7:0]  ir,          //opcode
    output kind_t       kind,        //instruction type
    output op_t         op,          //operation
    output amode_t      mode,        //addressing mode
    output logic [3:0]  cycles       //# of cpu cycles
);

    always_comb begin
        //anything not in table is a 2 cycle NOP
        kind   = K_IMPL;
        op     = OP_NOP;
        mode   = AM_IMP;
        cycles = 4'd2;

        case (ir)
            8'h00: begin kind = K_BRK;    op = OP_NOP;  mode = AM_IMP; cycles = 4'd8; end  //BRK
            8'h01: begin kind = K_READ;   op = OP_ORA;  mode = AM_IZX; cycles = 4'd7; end  //ORA (zp,X)
            8'h02: begin kind = K_IMPL;   op = OP_SXY;  mode = AM_IMP; cycles = 4'd3; end  //SXY
            8'h03: begin kind = K_ST;     op = OP_NOP;  mode = AM_IMM; cycles = 4'd4; end  //ST0 #imm
            8'h04: begin kind = K_RMW;    op = OP_TSB;  mode = AM_ZP;  cycles = 4'd6; end  //TSB zp
            8'h05: begin kind = K_READ;   op = OP_ORA;  mode = AM_ZP;  cycles = 4'd4; end  //ORA zp
            8'h06: begin kind = K_RMW;    op = OP_ASL;  mode = AM_ZP;  cycles = 4'd6; end  //ASL zp
            8'h07: begin kind = K_RMW;    op = OP_RMB;  mode = AM_ZP;  cycles = 4'd7; end  //RMB0 zp
            8'h08: begin kind = K_PUSH;   op = OP_PHP;  mode = AM_IMP; cycles = 4'd3; end  //PHP
            8'h09: begin kind = K_READ;   op = OP_ORA;  mode = AM_IMM; cycles = 4'd2; end  //ORA #imm
            8'h0A: begin kind = K_IMPL;   op = OP_ASL;  mode = AM_IMP; cycles = 4'd2; end  //ASL A
            8'h0C: begin kind = K_RMW;    op = OP_TSB;  mode = AM_ABS; cycles = 4'd7; end  //TSB abs
            8'h0D: begin kind = K_READ;   op = OP_ORA;  mode = AM_ABS; cycles = 4'd5; end  //ORA abs
            8'h0E: begin kind = K_RMW;    op = OP_ASL;  mode = AM_ABS; cycles = 4'd7; end  //ASL abs
            8'h0F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBR0 zp,rel
            8'h10: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BPL rel
            8'h11: begin kind = K_READ;   op = OP_ORA;  mode = AM_IZY; cycles = 4'd7; end  //ORA (zp),Y
            8'h12: begin kind = K_READ;   op = OP_ORA;  mode = AM_IZP; cycles = 4'd7; end  //ORA (zp)
            8'h13: begin kind = K_ST;     op = OP_NOP;  mode = AM_IMM; cycles = 4'd4; end  //ST1 #imm
            8'h14: begin kind = K_RMW;    op = OP_TRB;  mode = AM_ZP;  cycles = 4'd6; end  //TRB zp
            8'h15: begin kind = K_READ;   op = OP_ORA;  mode = AM_ZPX; cycles = 4'd4; end  //ORA zp,X
            8'h16: begin kind = K_RMW;    op = OP_ASL;  mode = AM_ZPX; cycles = 4'd6; end  //ASL zp,X
            8'h17: begin kind = K_RMW;    op = OP_RMB;  mode = AM_ZP;  cycles = 4'd7; end  //RMB1 zp
            8'h18: begin kind = K_IMPL;   op = OP_CLC;  mode = AM_IMP; cycles = 4'd2; end  //CLC
            8'h19: begin kind = K_READ;   op = OP_ORA;  mode = AM_ABY; cycles = 4'd5; end  //ORA abs,Y
            8'h1A: begin kind = K_IMPL;   op = OP_INC;  mode = AM_IMP; cycles = 4'd2; end  //INC A
            8'h1C: begin kind = K_RMW;    op = OP_TRB;  mode = AM_ABS; cycles = 4'd7; end  //TRB abs
            8'h1D: begin kind = K_READ;   op = OP_ORA;  mode = AM_ABX; cycles = 4'd5; end  //ORA abs,X
            8'h1E: begin kind = K_RMW;    op = OP_ASL;  mode = AM_ABX; cycles = 4'd7; end  //ASL abs,X
            8'h1F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBR1 zp,rel
            8'h20: begin kind = K_JSR;    op = OP_NOP;  mode = AM_ABS; cycles = 4'd7; end  //JSR abs
            8'h21: begin kind = K_READ;   op = OP_AND;  mode = AM_IZX; cycles = 4'd7; end  //AND (zp,X)
            8'h22: begin kind = K_IMPL;   op = OP_SAX;  mode = AM_IMP; cycles = 4'd3; end  //SAX
            8'h23: begin kind = K_ST;     op = OP_NOP;  mode = AM_IMM; cycles = 4'd4; end  //ST2 #imm
            8'h24: begin kind = K_READ;   op = OP_BIT;  mode = AM_ZP;  cycles = 4'd4; end  //BIT zp
            8'h25: begin kind = K_READ;   op = OP_AND;  mode = AM_ZP;  cycles = 4'd4; end  //AND zp
            8'h26: begin kind = K_RMW;    op = OP_ROL;  mode = AM_ZP;  cycles = 4'd6; end  //ROL zp
            8'h27: begin kind = K_RMW;    op = OP_RMB;  mode = AM_ZP;  cycles = 4'd7; end  //RMB2 zp
            8'h28: begin kind = K_PULL;   op = OP_PLP;  mode = AM_IMP; cycles = 4'd4; end  //PLP
            8'h29: begin kind = K_READ;   op = OP_AND;  mode = AM_IMM; cycles = 4'd2; end  //AND #imm
            8'h2A: begin kind = K_IMPL;   op = OP_ROL;  mode = AM_IMP; cycles = 4'd2; end  //ROL A
            8'h2C: begin kind = K_READ;   op = OP_BIT;  mode = AM_ABS; cycles = 4'd5; end  //BIT abs
            8'h2D: begin kind = K_READ;   op = OP_AND;  mode = AM_ABS; cycles = 4'd5; end  //AND abs
            8'h2E: begin kind = K_RMW;    op = OP_ROL;  mode = AM_ABS; cycles = 4'd7; end  //ROL abs
            8'h2F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBR2 zp,rel
            8'h30: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BMI rel
            8'h31: begin kind = K_READ;   op = OP_AND;  mode = AM_IZY; cycles = 4'd7; end  //AND (zp),Y
            8'h32: begin kind = K_READ;   op = OP_AND;  mode = AM_IZP; cycles = 4'd7; end  //AND (zp)
            8'h34: begin kind = K_READ;   op = OP_BIT;  mode = AM_ZPX; cycles = 4'd4; end  //BIT zp,X
            8'h35: begin kind = K_READ;   op = OP_AND;  mode = AM_ZPX; cycles = 4'd4; end  //AND zp,X
            8'h36: begin kind = K_RMW;    op = OP_ROL;  mode = AM_ZPX; cycles = 4'd6; end  //ROL zp,X
            8'h37: begin kind = K_RMW;    op = OP_RMB;  mode = AM_ZP;  cycles = 4'd7; end  //RMB3 zp
            8'h38: begin kind = K_IMPL;   op = OP_SEC;  mode = AM_IMP; cycles = 4'd2; end  //SEC
            8'h39: begin kind = K_READ;   op = OP_AND;  mode = AM_ABY; cycles = 4'd5; end  //AND abs,Y
            8'h3A: begin kind = K_IMPL;   op = OP_DEC;  mode = AM_IMP; cycles = 4'd2; end  //DEC A
            8'h3C: begin kind = K_READ;   op = OP_BIT;  mode = AM_ABX; cycles = 4'd5; end  //BIT abs,X
            8'h3D: begin kind = K_READ;   op = OP_AND;  mode = AM_ABX; cycles = 4'd5; end  //AND abs,X
            8'h3E: begin kind = K_RMW;    op = OP_ROL;  mode = AM_ABX; cycles = 4'd7; end  //ROL abs,X
            8'h3F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBR3 zp,rel
            8'h40: begin kind = K_RTI;    op = OP_NOP;  mode = AM_IMP; cycles = 4'd7; end  //RTI
            8'h41: begin kind = K_READ;   op = OP_EOR;  mode = AM_IZX; cycles = 4'd7; end  //EOR (zp,X)
            8'h42: begin kind = K_IMPL;   op = OP_SAY;  mode = AM_IMP; cycles = 4'd3; end  //SAY
            8'h43: begin kind = K_TMA;    op = OP_NOP;  mode = AM_IMM; cycles = 4'd4; end  //TMA #imm
            8'h44: begin kind = K_BSR;    op = OP_NOP;  mode = AM_REL; cycles = 4'd8; end  //BSR rel
            8'h45: begin kind = K_READ;   op = OP_EOR;  mode = AM_ZP;  cycles = 4'd4; end  //EOR zp
            8'h46: begin kind = K_RMW;    op = OP_LSR;  mode = AM_ZP;  cycles = 4'd6; end  //LSR zp
            8'h47: begin kind = K_RMW;    op = OP_RMB;  mode = AM_ZP;  cycles = 4'd7; end  //RMB4 zp
            8'h48: begin kind = K_PUSH;   op = OP_PHA;  mode = AM_IMP; cycles = 4'd3; end  //PHA
            8'h49: begin kind = K_READ;   op = OP_EOR;  mode = AM_IMM; cycles = 4'd2; end  //EOR #imm
            8'h4A: begin kind = K_IMPL;   op = OP_LSR;  mode = AM_IMP; cycles = 4'd2; end  //LSR A
            8'h4C: begin kind = K_JMP;    op = OP_NOP;  mode = AM_ABS; cycles = 4'd4; end  //JMP abs
            8'h4D: begin kind = K_READ;   op = OP_EOR;  mode = AM_ABS; cycles = 4'd5; end  //EOR abs
            8'h4E: begin kind = K_RMW;    op = OP_LSR;  mode = AM_ABS; cycles = 4'd7; end  //LSR abs
            8'h4F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBR4 zp,rel
            8'h50: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BVC rel
            8'h51: begin kind = K_READ;   op = OP_EOR;  mode = AM_IZY; cycles = 4'd7; end  //EOR (zp),Y
            8'h52: begin kind = K_READ;   op = OP_EOR;  mode = AM_IZP; cycles = 4'd7; end  //EOR (zp)
            8'h53: begin kind = K_TAM;    op = OP_NOP;  mode = AM_IMM; cycles = 4'd5; end  //TAM #imm
            8'h54: begin kind = K_IMPL;   op = OP_CSL;  mode = AM_IMP; cycles = 4'd3; end  //CSL
            8'h55: begin kind = K_READ;   op = OP_EOR;  mode = AM_ZPX; cycles = 4'd4; end  //EOR zp,X
            8'h56: begin kind = K_RMW;    op = OP_LSR;  mode = AM_ZPX; cycles = 4'd6; end  //LSR zp,X
            8'h57: begin kind = K_RMW;    op = OP_RMB;  mode = AM_ZP;  cycles = 4'd7; end  //RMB5 zp
            8'h58: begin kind = K_IMPL;   op = OP_CLI;  mode = AM_IMP; cycles = 4'd2; end  //CLI
            8'h59: begin kind = K_READ;   op = OP_EOR;  mode = AM_ABY; cycles = 4'd5; end  //EOR abs,Y
            8'h5A: begin kind = K_PUSH;   op = OP_PHY;  mode = AM_IMP; cycles = 4'd3; end  //PHY
            8'h5D: begin kind = K_READ;   op = OP_EOR;  mode = AM_ABX; cycles = 4'd5; end  //EOR abs,X
            8'h5E: begin kind = K_RMW;    op = OP_LSR;  mode = AM_ABX; cycles = 4'd7; end  //LSR abs,X
            8'h5F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBR5 zp,rel
            8'h60: begin kind = K_RTS;    op = OP_NOP;  mode = AM_IMP; cycles = 4'd7; end  //RTS
            8'h61: begin kind = K_READ;   op = OP_ADC;  mode = AM_IZX; cycles = 4'd7; end  //ADC (zp,X)
            8'h62: begin kind = K_IMPL;   op = OP_CLA;  mode = AM_IMP; cycles = 4'd2; end  //CLA
            8'h64: begin kind = K_STORE;  op = OP_STZ;  mode = AM_ZP;  cycles = 4'd4; end  //STZ zp
            8'h65: begin kind = K_READ;   op = OP_ADC;  mode = AM_ZP;  cycles = 4'd4; end  //ADC zp
            8'h66: begin kind = K_RMW;    op = OP_ROR;  mode = AM_ZP;  cycles = 4'd6; end  //ROR zp
            8'h67: begin kind = K_RMW;    op = OP_RMB;  mode = AM_ZP;  cycles = 4'd7; end  //RMB6 zp
            8'h68: begin kind = K_PULL;   op = OP_PLA;  mode = AM_IMP; cycles = 4'd4; end  //PLA
            8'h69: begin kind = K_READ;   op = OP_ADC;  mode = AM_IMM; cycles = 4'd2; end  //ADC #imm
            8'h6A: begin kind = K_IMPL;   op = OP_ROR;  mode = AM_IMP; cycles = 4'd2; end  //ROR A
            8'h6C: begin kind = K_JMPI;   op = OP_NOP;  mode = AM_ABS; cycles = 4'd7; end  //JMP (abs)
            8'h6D: begin kind = K_READ;   op = OP_ADC;  mode = AM_ABS; cycles = 4'd5; end  //ADC abs
            8'h6E: begin kind = K_RMW;    op = OP_ROR;  mode = AM_ABS; cycles = 4'd7; end  //ROR abs
            8'h6F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBR6 zp,rel
            8'h70: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BVS rel
            8'h71: begin kind = K_READ;   op = OP_ADC;  mode = AM_IZY; cycles = 4'd7; end  //ADC (zp),Y
            8'h72: begin kind = K_READ;   op = OP_ADC;  mode = AM_IZP; cycles = 4'd7; end  //ADC (zp)
            8'h73: begin kind = K_BLK;    op = OP_NOP;  mode = AM_IMP; cycles = 4'd0; end  //TII src,dst,len
            8'h74: begin kind = K_STORE;  op = OP_STZ;  mode = AM_ZPX; cycles = 4'd4; end  //STZ zp,X
            8'h75: begin kind = K_READ;   op = OP_ADC;  mode = AM_ZPX; cycles = 4'd4; end  //ADC zp,X
            8'h76: begin kind = K_RMW;    op = OP_ROR;  mode = AM_ZPX; cycles = 4'd6; end  //ROR zp,X
            8'h77: begin kind = K_RMW;    op = OP_RMB;  mode = AM_ZP;  cycles = 4'd7; end  //RMB7 zp
            8'h78: begin kind = K_IMPL;   op = OP_SEI;  mode = AM_IMP; cycles = 4'd2; end  //SEI
            8'h79: begin kind = K_READ;   op = OP_ADC;  mode = AM_ABY; cycles = 4'd5; end  //ADC abs,Y
            8'h7A: begin kind = K_PULL;   op = OP_PLY;  mode = AM_IMP; cycles = 4'd4; end  //PLY
            8'h7C: begin kind = K_JMPI;   op = OP_NOP;  mode = AM_ABX; cycles = 4'd7; end  //JMP (abs,X)
            8'h7D: begin kind = K_READ;   op = OP_ADC;  mode = AM_ABX; cycles = 4'd5; end  //ADC abs,X
            8'h7E: begin kind = K_RMW;    op = OP_ROR;  mode = AM_ABX; cycles = 4'd7; end  //ROR abs,X
            8'h7F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBR7 zp,rel
            8'h80: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BRA rel
            8'h81: begin kind = K_STORE;  op = OP_STA;  mode = AM_IZX; cycles = 4'd7; end  //STA (zp,X)
            8'h82: begin kind = K_IMPL;   op = OP_CLX;  mode = AM_IMP; cycles = 4'd2; end  //CLX
            8'h83: begin kind = K_TST;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd7; end  //TST #imm,zp
            8'h84: begin kind = K_STORE;  op = OP_STY;  mode = AM_ZP;  cycles = 4'd4; end  //STY zp
            8'h85: begin kind = K_STORE;  op = OP_STA;  mode = AM_ZP;  cycles = 4'd4; end  //STA zp
            8'h86: begin kind = K_STORE;  op = OP_STX;  mode = AM_ZP;  cycles = 4'd4; end  //STX zp
            8'h87: begin kind = K_RMW;    op = OP_SMB;  mode = AM_ZP;  cycles = 4'd7; end  //SMB0 zp
            8'h88: begin kind = K_IMPL;   op = OP_DEY;  mode = AM_IMP; cycles = 4'd2; end  //DEY
            8'h89: begin kind = K_READ;   op = OP_BIT;  mode = AM_IMM; cycles = 4'd2; end  //BIT #imm
            8'h8A: begin kind = K_IMPL;   op = OP_TXA;  mode = AM_IMP; cycles = 4'd2; end  //TXA
            8'h8C: begin kind = K_STORE;  op = OP_STY;  mode = AM_ABS; cycles = 4'd5; end  //STY abs
            8'h8D: begin kind = K_STORE;  op = OP_STA;  mode = AM_ABS; cycles = 4'd5; end  //STA abs
            8'h8E: begin kind = K_STORE;  op = OP_STX;  mode = AM_ABS; cycles = 4'd5; end  //STX abs
            8'h8F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBS0 zp,rel
            8'h90: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BCC rel
            8'h91: begin kind = K_STORE;  op = OP_STA;  mode = AM_IZY; cycles = 4'd7; end  //STA (zp),Y
            8'h92: begin kind = K_STORE;  op = OP_STA;  mode = AM_IZP; cycles = 4'd7; end  //STA (zp)
            8'h93: begin kind = K_TST;    op = OP_NOP;  mode = AM_ABS; cycles = 4'd8; end  //TST #imm,abs
            8'h94: begin kind = K_STORE;  op = OP_STY;  mode = AM_ZPX; cycles = 4'd4; end  //STY zp,X
            8'h95: begin kind = K_STORE;  op = OP_STA;  mode = AM_ZPX; cycles = 4'd4; end  //STA zp,X
            8'h96: begin kind = K_STORE;  op = OP_STX;  mode = AM_ZPY; cycles = 4'd4; end  //STX zp,Y
            8'h97: begin kind = K_RMW;    op = OP_SMB;  mode = AM_ZP;  cycles = 4'd7; end  //SMB1 zp
            8'h98: begin kind = K_IMPL;   op = OP_TYA;  mode = AM_IMP; cycles = 4'd2; end  //TYA
            8'h99: begin kind = K_STORE;  op = OP_STA;  mode = AM_ABY; cycles = 4'd5; end  //STA abs,Y
            8'h9A: begin kind = K_IMPL;   op = OP_TXS;  mode = AM_IMP; cycles = 4'd2; end  //TXS
            8'h9C: begin kind = K_STORE;  op = OP_STZ;  mode = AM_ABS; cycles = 4'd5; end  //STZ abs
            8'h9D: begin kind = K_STORE;  op = OP_STA;  mode = AM_ABX; cycles = 4'd5; end  //STA abs,X
            8'h9E: begin kind = K_STORE;  op = OP_STZ;  mode = AM_ABX; cycles = 4'd5; end  //STZ abs,X
            8'h9F: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBS1 zp,rel
            8'hA0: begin kind = K_READ;   op = OP_LDY;  mode = AM_IMM; cycles = 4'd2; end  //LDY #imm
            8'hA1: begin kind = K_READ;   op = OP_LDA;  mode = AM_IZX; cycles = 4'd7; end  //LDA (zp,X)
            8'hA2: begin kind = K_READ;   op = OP_LDX;  mode = AM_IMM; cycles = 4'd2; end  //LDX #imm
            8'hA3: begin kind = K_TST;    op = OP_NOP;  mode = AM_ZPX; cycles = 4'd7; end  //TST #imm,zp,X
            8'hA4: begin kind = K_READ;   op = OP_LDY;  mode = AM_ZP;  cycles = 4'd4; end  //LDY zp
            8'hA5: begin kind = K_READ;   op = OP_LDA;  mode = AM_ZP;  cycles = 4'd4; end  //LDA zp
            8'hA6: begin kind = K_READ;   op = OP_LDX;  mode = AM_ZP;  cycles = 4'd4; end  //LDX zp
            8'hA7: begin kind = K_RMW;    op = OP_SMB;  mode = AM_ZP;  cycles = 4'd7; end  //SMB2 zp
            8'hA8: begin kind = K_IMPL;   op = OP_TAY;  mode = AM_IMP; cycles = 4'd2; end  //TAY
            8'hA9: begin kind = K_READ;   op = OP_LDA;  mode = AM_IMM; cycles = 4'd2; end  //LDA #imm
            8'hAA: begin kind = K_IMPL;   op = OP_TAX;  mode = AM_IMP; cycles = 4'd2; end  //TAX
            8'hAC: begin kind = K_READ;   op = OP_LDY;  mode = AM_ABS; cycles = 4'd5; end  //LDY abs
            8'hAD: begin kind = K_READ;   op = OP_LDA;  mode = AM_ABS; cycles = 4'd5; end  //LDA abs
            8'hAE: begin kind = K_READ;   op = OP_LDX;  mode = AM_ABS; cycles = 4'd5; end  //LDX abs
            8'hAF: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBS2 zp,rel
            8'hB0: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BCS rel
            8'hB1: begin kind = K_READ;   op = OP_LDA;  mode = AM_IZY; cycles = 4'd7; end  //LDA (zp),Y
            8'hB2: begin kind = K_READ;   op = OP_LDA;  mode = AM_IZP; cycles = 4'd7; end  //LDA (zp)
            8'hB3: begin kind = K_TST;    op = OP_NOP;  mode = AM_ABX; cycles = 4'd8; end  //TST #imm,abs,X
            8'hB4: begin kind = K_READ;   op = OP_LDY;  mode = AM_ZPX; cycles = 4'd4; end  //LDY zp,X
            8'hB5: begin kind = K_READ;   op = OP_LDA;  mode = AM_ZPX; cycles = 4'd4; end  //LDA zp,X
            8'hB6: begin kind = K_READ;   op = OP_LDX;  mode = AM_ZPY; cycles = 4'd4; end  //LDX zp,Y
            8'hB7: begin kind = K_RMW;    op = OP_SMB;  mode = AM_ZP;  cycles = 4'd7; end  //SMB3 zp
            8'hB8: begin kind = K_IMPL;   op = OP_CLV;  mode = AM_IMP; cycles = 4'd2; end  //CLV
            8'hB9: begin kind = K_READ;   op = OP_LDA;  mode = AM_ABY; cycles = 4'd5; end  //LDA abs,Y
            8'hBA: begin kind = K_IMPL;   op = OP_TSX;  mode = AM_IMP; cycles = 4'd2; end  //TSX
            8'hBC: begin kind = K_READ;   op = OP_LDY;  mode = AM_ABX; cycles = 4'd5; end  //LDY abs,X
            8'hBD: begin kind = K_READ;   op = OP_LDA;  mode = AM_ABX; cycles = 4'd5; end  //LDA abs,X
            8'hBE: begin kind = K_READ;   op = OP_LDX;  mode = AM_ABY; cycles = 4'd5; end  //LDX abs,Y
            8'hBF: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBS3 zp,rel
            8'hC0: begin kind = K_READ;   op = OP_CPY;  mode = AM_IMM; cycles = 4'd2; end  //CPY #imm
            8'hC1: begin kind = K_READ;   op = OP_CMP;  mode = AM_IZX; cycles = 4'd7; end  //CMP (zp,X)
            8'hC2: begin kind = K_IMPL;   op = OP_CLY;  mode = AM_IMP; cycles = 4'd2; end  //CLY
            8'hC3: begin kind = K_BLK;    op = OP_NOP;  mode = AM_IMP; cycles = 4'd0; end  //TDD src,dst,len
            8'hC4: begin kind = K_READ;   op = OP_CPY;  mode = AM_ZP;  cycles = 4'd4; end  //CPY zp
            8'hC5: begin kind = K_READ;   op = OP_CMP;  mode = AM_ZP;  cycles = 4'd4; end  //CMP zp
            8'hC6: begin kind = K_RMW;    op = OP_DEC;  mode = AM_ZP;  cycles = 4'd6; end  //DEC zp
            8'hC7: begin kind = K_RMW;    op = OP_SMB;  mode = AM_ZP;  cycles = 4'd7; end  //SMB4 zp
            8'hC8: begin kind = K_IMPL;   op = OP_INY;  mode = AM_IMP; cycles = 4'd2; end  //INY
            8'hC9: begin kind = K_READ;   op = OP_CMP;  mode = AM_IMM; cycles = 4'd2; end  //CMP #imm
            8'hCA: begin kind = K_IMPL;   op = OP_DEX;  mode = AM_IMP; cycles = 4'd2; end  //DEX
            8'hCC: begin kind = K_READ;   op = OP_CPY;  mode = AM_ABS; cycles = 4'd5; end  //CPY abs
            8'hCD: begin kind = K_READ;   op = OP_CMP;  mode = AM_ABS; cycles = 4'd5; end  //CMP abs
            8'hCE: begin kind = K_RMW;    op = OP_DEC;  mode = AM_ABS; cycles = 4'd7; end  //DEC abs
            8'hCF: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBS4 zp,rel
            8'hD0: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BNE rel
            8'hD1: begin kind = K_READ;   op = OP_CMP;  mode = AM_IZY; cycles = 4'd7; end  //CMP (zp),Y
            8'hD2: begin kind = K_READ;   op = OP_CMP;  mode = AM_IZP; cycles = 4'd7; end  //CMP (zp)
            8'hD3: begin kind = K_BLK;    op = OP_NOP;  mode = AM_IMP; cycles = 4'd0; end  //TIN src,dst,len
            8'hD4: begin kind = K_IMPL;   op = OP_CSH;  mode = AM_IMP; cycles = 4'd3; end  //CSH
            8'hD5: begin kind = K_READ;   op = OP_CMP;  mode = AM_ZPX; cycles = 4'd4; end  //CMP zp,X
            8'hD6: begin kind = K_RMW;    op = OP_DEC;  mode = AM_ZPX; cycles = 4'd6; end  //DEC zp,X
            8'hD7: begin kind = K_RMW;    op = OP_SMB;  mode = AM_ZP;  cycles = 4'd7; end  //SMB5 zp
            8'hD8: begin kind = K_IMPL;   op = OP_CLD;  mode = AM_IMP; cycles = 4'd2; end  //CLD
            8'hD9: begin kind = K_READ;   op = OP_CMP;  mode = AM_ABY; cycles = 4'd5; end  //CMP abs,Y
            8'hDA: begin kind = K_PUSH;   op = OP_PHX;  mode = AM_IMP; cycles = 4'd3; end  //PHX
            8'hDD: begin kind = K_READ;   op = OP_CMP;  mode = AM_ABX; cycles = 4'd5; end  //CMP abs,X
            8'hDE: begin kind = K_RMW;    op = OP_DEC;  mode = AM_ABX; cycles = 4'd7; end  //DEC abs,X
            8'hDF: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBS5 zp,rel
            8'hE0: begin kind = K_READ;   op = OP_CPX;  mode = AM_IMM; cycles = 4'd2; end  //CPX #imm
            8'hE1: begin kind = K_READ;   op = OP_SBC;  mode = AM_IZX; cycles = 4'd7; end  //SBC (zp,X)
            8'hE3: begin kind = K_BLK;    op = OP_NOP;  mode = AM_IMP; cycles = 4'd0; end  //TIA src,dst,len
            8'hE4: begin kind = K_READ;   op = OP_CPX;  mode = AM_ZP;  cycles = 4'd4; end  //CPX zp
            8'hE5: begin kind = K_READ;   op = OP_SBC;  mode = AM_ZP;  cycles = 4'd4; end  //SBC zp
            8'hE6: begin kind = K_RMW;    op = OP_INC;  mode = AM_ZP;  cycles = 4'd6; end  //INC zp
            8'hE7: begin kind = K_RMW;    op = OP_SMB;  mode = AM_ZP;  cycles = 4'd7; end  //SMB6 zp
            8'hE8: begin kind = K_IMPL;   op = OP_INX;  mode = AM_IMP; cycles = 4'd2; end  //INX
            8'hE9: begin kind = K_READ;   op = OP_SBC;  mode = AM_IMM; cycles = 4'd2; end  //SBC #imm
            8'hEA: begin kind = K_IMPL;   op = OP_NOP;  mode = AM_IMP; cycles = 4'd2; end  //NOP
            8'hEC: begin kind = K_READ;   op = OP_CPX;  mode = AM_ABS; cycles = 4'd5; end  //CPX abs
            8'hED: begin kind = K_READ;   op = OP_SBC;  mode = AM_ABS; cycles = 4'd5; end  //SBC abs
            8'hEE: begin kind = K_RMW;    op = OP_INC;  mode = AM_ABS; cycles = 4'd7; end  //INC abs
            8'hEF: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBS6 zp,rel
            8'hF0: begin kind = K_BRANCH; op = OP_NOP;  mode = AM_REL; cycles = 4'd2; end  //BEQ rel
            8'hF1: begin kind = K_READ;   op = OP_SBC;  mode = AM_IZY; cycles = 4'd7; end  //SBC (zp),Y
            8'hF2: begin kind = K_READ;   op = OP_SBC;  mode = AM_IZP; cycles = 4'd7; end  //SBC (zp)
            8'hF3: begin kind = K_BLK;    op = OP_NOP;  mode = AM_IMP; cycles = 4'd0; end  //TAI src,dst,len
            8'hF4: begin kind = K_IMPL;   op = OP_SET;  mode = AM_IMP; cycles = 4'd2; end  //SET
            8'hF5: begin kind = K_READ;   op = OP_SBC;  mode = AM_ZPX; cycles = 4'd4; end  //SBC zp,X
            8'hF6: begin kind = K_RMW;    op = OP_INC;  mode = AM_ZPX; cycles = 4'd6; end  //INC zp,X
            8'hF7: begin kind = K_RMW;    op = OP_SMB;  mode = AM_ZP;  cycles = 4'd7; end  //SMB7 zp
            8'hF8: begin kind = K_IMPL;   op = OP_SED;  mode = AM_IMP; cycles = 4'd2; end  //SED
            8'hF9: begin kind = K_READ;   op = OP_SBC;  mode = AM_ABY; cycles = 4'd5; end  //SBC abs,Y
            8'hFA: begin kind = K_PULL;   op = OP_PLX;  mode = AM_IMP; cycles = 4'd4; end  //PLX
            8'hFD: begin kind = K_READ;   op = OP_SBC;  mode = AM_ABX; cycles = 4'd5; end  //SBC abs,X
            8'hFE: begin kind = K_RMW;    op = OP_INC;  mode = AM_ABX; cycles = 4'd7; end  //INC abs,X
            8'hFF: begin kind = K_BBX;    op = OP_NOP;  mode = AM_ZP;  cycles = 4'd6; end  //BBS7 zp,rel
            default: ;
        endcase
    end

endmodule
