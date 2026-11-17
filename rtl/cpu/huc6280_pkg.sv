//------------------------------------------------------------------------------
// huc6280_pkg.sv
//
// Shared type definitions for the HuC6280 CPU core (TurboGrafx-16 / PC Engine).
// Compile this file FIRST: every other huc6280_*.sv file imports it.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
package huc6280_pkg;

    //--------------------------------------------------------------------------
    // Addressing modes (how the instruction finds its operand)
    //--------------------------------------------------------------------------
    typedef enum logic [3:0] {
        AM_IMP,     // implied / accumulator : no operand bytes
        AM_IMM,     // #imm                  : operand is the next byte
        AM_ZP,      // zp                    : zero page
        AM_ZPX,     // zp,X
        AM_ZPY,     // zp,Y
        AM_ABS,     // abs                   : 16-bit address
        AM_ABX,     // abs,X
        AM_ABY,     // abs,Y
        AM_IZX,     // (zp,X)                : pointer in zero page, X added first
        AM_IZY,     // (zp),Y                : pointer in zero page, Y added after
        AM_IZP,     // (zp)                  : pointer in zero page, no index
        AM_REL      // rel                   : signed 8-bit branch offset
    } amode_t;

    //--------------------------------------------------------------------------
    // Instruction kind (which sequence of bus cycles the control FSM runs)
    //--------------------------------------------------------------------------
    typedef enum logic [4:0] {
        K_IMPL,     // register-only instruction, no operand bytes
        K_READ,     // read an operand, then update a register and/or flags
        K_STORE,    // write a register to memory
        K_RMW,      // read memory, modify it, write it back
        K_PUSH,     // push a register
        K_PULL,     // pull a register
        K_BRANCH,   // conditional branch (and BRA)
        K_JMP,      // JMP abs
        K_JMPI,     // JMP (abs) and JMP (abs,X)
        K_JSR,      // JSR abs
        K_BSR,      // BSR rel
        K_RTS,
        K_RTI,
        K_BRK,
        K_BBX,      // BBRn / BBSn zp,rel
        K_ST,       // ST0 / ST1 / ST2 : write immediate straight to the VDC
        K_TAM,      // TAM #mask : A -> mapping register(s)
        K_TMA,      // TMA #mask : mapping register -> A
        K_TST,      // TST #imm,addr
        K_BLK       // block transfers TII / TDD / TIN / TIA / TAI
    } kind_t;

    //--------------------------------------------------------------------------
    // Operation (what K_IMPL / K_READ / K_STORE / K_RMW / K_PUSH / K_PULL do)
    //--------------------------------------------------------------------------
    typedef enum logic [5:0] {
        OP_NOP,
        // K_READ
        OP_LDA, OP_LDX, OP_LDY,
        OP_ADC, OP_SBC, OP_AND, OP_ORA, OP_EOR,
        OP_CMP, OP_CPX, OP_CPY, OP_BIT,
        // K_STORE
        OP_STA, OP_STX, OP_STY, OP_STZ,
        // K_RMW on memory, K_IMPL on the accumulator
        OP_ASL, OP_LSR, OP_ROL, OP_ROR, OP_INC, OP_DEC,
        // K_RMW only
        OP_TSB, OP_TRB, OP_RMB, OP_SMB,
        // K_IMPL
        OP_INX, OP_INY, OP_DEX, OP_DEY,
        OP_TAX, OP_TAY, OP_TXA, OP_TYA, OP_TXS, OP_TSX,
        OP_CLC, OP_SEC, OP_CLI, OP_SEI, OP_CLD, OP_SED, OP_CLV,
        OP_SXY, OP_SAX, OP_SAY, OP_CLA, OP_CLX, OP_CLY,
        OP_CSL, OP_CSH, OP_SET,
        // K_PUSH / K_PULL
        OP_PHA, OP_PHX, OP_PHY, OP_PHP,
        OP_PLA, OP_PLX, OP_PLY, OP_PLP
    } op_t;

    //--------------------------------------------------------------------------
    // ALU functions
    //--------------------------------------------------------------------------
    typedef enum logic [3:0] {
        ALU_PASS,   // y = b
        ALU_ADC,    // y = a + b + c      (binary or decimal)
        ALU_SBC,    // y = a - b - !c     (binary or decimal)
        ALU_AND,    // y = a & b
        ALU_ORA,    // y = a | b
        ALU_EOR,    // y = a ^ b
        ALU_CMP,    // y = a - b          (carry = a >= b)
        ALU_ASL,    // y = a << 1
        ALU_LSR,    // y = a >> 1
        ALU_ROL,    // y = {a[6:0], c}
        ALU_ROR,    // y = {c, a[7:1]}
        ALU_INC,    // y = a + 1
        ALU_DEC     // y = a - 1
    } alu_op_t;

    //--------------------------------------------------------------------------
    // Interrupt vectors (logical addresses)
    //--------------------------------------------------------------------------
    localparam logic [15:0] VEC_IRQ2  = 16'hFFF6;   // IRQ2 and BRK
    localparam logic [15:0] VEC_IRQ1  = 16'hFFF8;   // IRQ1 (video chip)
    localparam logic [15:0] VEC_TIMER = 16'hFFFA;   // internal timer
    localparam logic [15:0] VEC_NMI   = 16'hFFFC;
    localparam logic [15:0] VEC_RESET = 16'hFFFE;

endpackage
