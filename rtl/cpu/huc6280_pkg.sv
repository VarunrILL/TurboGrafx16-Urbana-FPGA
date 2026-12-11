/* 
We decided to approach designing and implementing the CPU by first writing as many submodules as we could on our own, then for some of the more complex files that
require SystemVerilog knowledge far outside what we believed was the scope of this class, we decided to let AI generate it.
In order to combine all these modules, AI created this file for us as well, a package file which gave us names that we would need in some or all of the files
and we used these logic names when coding the files
*/

`timescale 1ns / 1ps

//huc6280 package
//names shared by all the cpu files
//this file has to be compiled first because the other cpu files import it

package huc6280_pkg;

    //addressing modes, how an instruction finds its operand
    typedef enum logic [3:0] {
        AM_IMP,     //implied or accumulator, no operand bytes
        AM_IMM,     //#imm, operand is the next byte
        AM_ZP,      //zero page
        AM_ZPX,     //zero page plus X
        AM_ZPY,     //zero page plus Y
        AM_ABS,     //16 bit address
        AM_ABX,     //16 bit address plus X
        AM_ABY,     //16 bit address plus Y
        AM_IZX,     //(zp,X) pointer in zero page, X added first
        AM_IZY,     //(zp),Y pointer in zero page, Y added after
        AM_IZP,     //(zp) pointer in zero page
        AM_REL      //branch offset
    } amode_t;

    //instruction kinds, picks which group of states the cpu goes through
    typedef enum logic [4:0] {
        K_IMPL,     //only uses registers
        K_READ,     //reads an operand
        K_STORE,    //writes a register to memory
        K_RMW,      //reads memory, changes it, writes it back
        K_PUSH,     //push a register
        K_PULL,     //pull a register
        K_BRANCH,   //branches and BRA
        K_JMP,      //JMP abs
        K_JMPI,     //JMP (abs) and JMP (abs,X)
        K_JSR,      //JSR abs
        K_BSR,      //BSR rel
        K_RTS,      //return from subroutine
        K_RTI,      //return from interrupt
        K_BRK,      //break
        K_BBX,      //BBRn and BBSn, branch on a bit
        K_ST,       //ST0, ST1, ST2 write straight to the vdc
        K_TAM,      //TAM, A to the mapping registers
        K_TMA,      //TMA, mapping register to A
        K_TST,      //TST, test bits in memory
        K_BLK       //block moves TII, TDD, TIN, TIA, TAI
    } kind_t;

    //operations, what the instruction does
    typedef enum logic [5:0] {
        OP_NOP,
        //reads
        OP_LDA, OP_LDX, OP_LDY,
        OP_ADC, OP_SBC, OP_AND, OP_ORA, OP_EOR,
        OP_CMP, OP_CPX, OP_CPY, OP_BIT,
        //stores
        OP_STA, OP_STX, OP_STY, OP_STZ,
        //shifts and inc dec, on memory or on A
        OP_ASL, OP_LSR, OP_ROL, OP_ROR, OP_INC, OP_DEC,
        //memory bit changes
        OP_TSB, OP_TRB, OP_RMB, OP_SMB,
        //register only
        OP_INX, OP_INY, OP_DEX, OP_DEY,
        OP_TAX, OP_TAY, OP_TXA, OP_TYA, OP_TXS, OP_TSX,
        OP_CLC, OP_SEC, OP_CLI, OP_SEI, OP_CLD, OP_SED, OP_CLV,
        OP_SXY, OP_SAX, OP_SAY, OP_CLA, OP_CLX, OP_CLY,
        OP_CSL, OP_CSH, OP_SET,
        //stack
        OP_PHA, OP_PHX, OP_PHY, OP_PHP,
        OP_PLA, OP_PLX, OP_PLY, OP_PLP
    } op_t;

    //alu functions
    typedef enum logic [3:0] {
        ALU_PASS,   //y = b
        ALU_ADC,    //y = a + b + c
        ALU_SBC,    //y = a minus b minus not c
        ALU_AND,    //y = a and b
        ALU_ORA,    //y = a or b
        ALU_EOR,    //y = a xor b
        ALU_CMP,    //y = a minus b, carry is a >= b
        ALU_ASL,    //shift left
        ALU_LSR,    //shift right
        ALU_ROL,    //rotate left through carry
        ALU_ROR,    //rotate right through carry
        ALU_INC,    //y = a + 1
        ALU_DEC     //y = a minus 1
    } alu_op_t;

    //interrupt vector addresses
    localparam logic [15:0] VEC_IRQ2  = 16'hFFF6;   //irq2 and BRK
    localparam logic [15:0] VEC_IRQ1  = 16'hFFF8;   //irq1 from the vdc
    localparam logic [15:0] VEC_TIMER = 16'hFFFA;   //timer
    localparam logic [15:0] VEC_NMI   = 16'hFFFC;   //nmi
    localparam logic [15:0] VEC_RESET = 16'hFFFE;   //reset

endpackage
