#!/usr/bin/env python3
"""Generates rtl/cpu/huc6280_decode.sv from the opcode matrix below.

Run:  python3 tools/gen_decode.py > rtl/cpu/huc6280_decode.sv
"""
import sys

# 16 x 16 opcode matrix.  Entry = "MNEMONIC mode"; "-" = undefined (treated as a 2-cycle NOP).
M = """
BRK imp|ORA izx|SXY imp|ST0 imm|TSB zp |ORA zp |ASL zp |RMB zp |PHP imp|ORA imm|ASL acc|-      |TSB abs|ORA abs|ASL abs|BBR zp
BPL rel|ORA izy|ORA izp|ST1 imm|TRB zp |ORA zpx|ASL zpx|RMB zp |CLC imp|ORA aby|INC acc|-      |TRB abs|ORA abx|ASL abx|BBR zp
JSR abs|AND izx|SAX imp|ST2 imm|BIT zp |AND zp |ROL zp |RMB zp |PLP imp|AND imm|ROL acc|-      |BIT abs|AND abs|ROL abs|BBR zp
BMI rel|AND izy|AND izp|-      |BIT zpx|AND zpx|ROL zpx|RMB zp |SEC imp|AND aby|DEC acc|-      |BIT abx|AND abx|ROL abx|BBR zp
RTI imp|EOR izx|SAY imp|TMA imm|BSR rel|EOR zp |LSR zp |RMB zp |PHA imp|EOR imm|LSR acc|-      |JMP abs|EOR abs|LSR abs|BBR zp
BVC rel|EOR izy|EOR izp|TAM imm|CSL imp|EOR zpx|LSR zpx|RMB zp |CLI imp|EOR aby|PHY imp|-      |-      |EOR abx|LSR abx|BBR zp
RTS imp|ADC izx|CLA imp|-      |STZ zp |ADC zp |ROR zp |RMB zp |PLA imp|ADC imm|ROR acc|-      |JMI abs|ADC abs|ROR abs|BBR zp
BVS rel|ADC izy|ADC izp|TII blk|STZ zpx|ADC zpx|ROR zpx|RMB zp |SEI imp|ADC aby|PLY imp|-      |JMI abx|ADC abx|ROR abx|BBR zp
BRA rel|STA izx|CLX imp|TST zp |STY zp |STA zp |STX zp |SMB zp |DEY imp|BIT imm|TXA imp|-      |STY abs|STA abs|STX abs|BBS zp
BCC rel|STA izy|STA izp|TST abs|STY zpx|STA zpx|STX zpy|SMB zp |TYA imp|STA aby|TXS imp|-      |STZ abs|STA abx|STZ abx|BBS zp
LDY imm|LDA izx|LDX imm|TST zpx|LDY zp |LDA zp |LDX zp |SMB zp |TAY imp|LDA imm|TAX imp|-      |LDY abs|LDA abs|LDX abs|BBS zp
BCS rel|LDA izy|LDA izp|TST abx|LDY zpx|LDA zpx|LDX zpy|SMB zp |CLV imp|LDA aby|TSX imp|-      |LDY abx|LDA abx|LDX aby|BBS zp
CPY imm|CMP izx|CLY imp|TDD blk|CPY zp |CMP zp |DEC zp |SMB zp |INY imp|CMP imm|DEX imp|-      |CPY abs|CMP abs|DEC abs|BBS zp
BNE rel|CMP izy|CMP izp|TIN blk|CSH imp|CMP zpx|DEC zpx|SMB zp |CLD imp|CMP aby|PHX imp|-      |-      |CMP abx|DEC abx|BBS zp
CPX imm|SBC izx|-      |TIA blk|CPX zp |SBC zp |INC zp |SMB zp |INX imp|SBC imm|NOP imp|-      |CPX abs|SBC abs|INC abs|BBS zp
BEQ rel|SBC izy|SBC izp|TAI blk|SET imp|SBC zpx|INC zpx|SMB zp |SED imp|SBC aby|PLX imp|-      |-      |SBC abx|INC abx|BBS zp
"""

READ  = "LDA LDX LDY ADC SBC AND ORA EOR CMP CPX CPY BIT".split()
STORE = "STA STX STY STZ".split()
RMW   = "ASL LSR ROL ROR INC DEC TSB TRB RMB SMB".split()
IMPL  = ("INX INY DEX DEY TAX TAY TXA TYA TXS TSX CLC SEC CLI SEI CLD SED CLV "
         "SXY SAX SAY CLA CLX CLY CSL CSH SET NOP").split()
PUSH  = "PHA PHX PHY PHP".split()
PULL  = "PLA PLX PLY PLP".split()
BRANCH = "BPL BMI BVC BVS BCC BCS BNE BEQ BRA".split()
AM = dict(imp="AM_IMP", acc="AM_IMP", imm="AM_IMM", zp="AM_ZP", zpx="AM_ZPX", zpy="AM_ZPY",
          abs="AM_ABS", abx="AM_ABX", aby="AM_ABY", izx="AM_IZX", izy="AM_IZY", izp="AM_IZP",
          rel="AM_REL", blk="AM_IMP")

def classify(mn, mode):
    """returns (kind, op, cycles)"""
    if mn == "-":      return ("K_IMPL", "OP_NOP", 2)
    if mn in READ:
        cyc = {"imm": 2, "zp": 4, "zpx": 4, "zpy": 4, "abs": 5, "abx": 5, "aby": 5}.get(mode, 7)
        return ("K_READ", "OP_" + mn, cyc)
    if mn in STORE:
        cyc = {"zp": 4, "zpx": 4, "zpy": 4, "abs": 5, "abx": 5, "aby": 5}.get(mode, 7)
        return ("K_STORE", "OP_" + mn, cyc)
    if mn in RMW:
        if mode == "acc": return ("K_IMPL", "OP_" + mn, 2)
        if mn in ("RMB", "SMB"): return ("K_RMW", "OP_" + mn, 7)
        return ("K_RMW", "OP_" + mn, 6 if mode in ("zp", "zpx") else 7)
    if mn in IMPL:
        cyc = 3 if mn in ("SXY", "SAX", "SAY", "CSL", "CSH") else 2
        return ("K_IMPL", "OP_" + mn, cyc)
    if mn in PUSH:     return ("K_PUSH", "OP_" + mn, 3)
    if mn in PULL:     return ("K_PULL", "OP_" + mn, 4)
    if mn in BRANCH:   return ("K_BRANCH", "OP_NOP", 2)       # +2 when taken
    if mn == "JMP":    return ("K_JMP",  "OP_NOP", 4)
    if mn == "JMI":    return ("K_JMPI", "OP_NOP", 7)
    if mn == "JSR":    return ("K_JSR",  "OP_NOP", 7)
    if mn == "BSR":    return ("K_BSR",  "OP_NOP", 8)
    if mn == "RTS":    return ("K_RTS",  "OP_NOP", 7)
    if mn == "RTI":    return ("K_RTI",  "OP_NOP", 7)
    if mn == "BRK":    return ("K_BRK",  "OP_NOP", 8)
    if mn in ("BBR", "BBS"): return ("K_BBX", "OP_NOP", 6)    # +2 when taken
    if mn in ("ST0", "ST1", "ST2"): return ("K_ST", "OP_NOP", 4)  # +1 from the VDC bus stretch
    if mn == "TAM":    return ("K_TAM", "OP_NOP", 5)
    if mn == "TMA":    return ("K_TMA", "OP_NOP", 4)
    if mn == "TST":    return ("K_TST", "OP_NOP", 7 if mode in ("zp", "zpx") else 8)
    if mn in ("TII", "TDD", "TIN", "TIA", "TAI"): return ("K_BLK", "OP_NOP", 0)  # 17 + 6n, counted by the FSM
    raise SystemExit("unknown mnemonic " + mn)

def table():
    rows = [r for r in M.strip().splitlines()]
    assert len(rows) == 16
    out = {}
    for hi, r in enumerate(rows):
        cells = [c.strip() for c in r.split("|")]
        assert len(cells) == 16, (hi, len(cells))
        for lo, c in enumerate(cells):
            if c == "-":
                mn, mode = "-", "imp"
            else:
                mn, mode = c.split()
            out[hi * 16 + lo] = (mn, mode) + classify(mn, mode)
    return out

def comment(mn, mode, code):
    if mn == "-": return "(undefined: NOP)"
    name = {"JMI": "JMP"}.get(mn, mn)
    if mn in ("RMB", "SMB", "BBR", "BBS"): name += str((code >> 4) & 7)
    operand = {"imp": "", "acc": "A", "imm": "#imm", "zp": "zp", "zpx": "zp,X", "zpy": "zp,Y",
               "abs": "abs", "abx": "abs,X", "aby": "abs,Y", "izx": "(zp,X)", "izy": "(zp),Y",
               "izp": "(zp)", "rel": "rel", "blk": "src,dst,len"}[mode]
    if mn == "JMI": operand = "(abs)" if mode == "abs" else "(abs,X)"
    if mn in ("BBR", "BBS"): operand = "zp,rel"
    if mn == "TST": operand = "#imm," + operand
    return (name + " " + operand).strip()

HEADER = """//------------------------------------------------------------------------------
// huc6280_decode.sv
//
// Instruction decoder for the HuC6280: one line per opcode.
//   kind   : which bus-cycle sequence the control FSM runs
//   op     : the operation inside that sequence
//   mode   : addressing mode of the memory operand
//   cycles : total length of the instruction in CPU cycles
//            (branches add 2 when taken; block transfers are counted by the FSM)
//
// THIS FILE IS GENERATED by tools/gen_decode.py from the opcode matrix in that
// script.  Edit the matrix and re-run the script instead of editing this file.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps

module huc6280_decode
    import huc6280_pkg::*;
(
    input  logic [7:0]  ir,
    output kind_t       kind,
    output op_t         op,
    output amode_t      mode,
    output logic [3:0]  cycles
);

    always_comb begin
        // default = 2-cycle NOP (also used by every undefined opcode)
        kind   = K_IMPL;
        op     = OP_NOP;
        mode   = AM_IMP;
        cycles = 4'd2;

        unique case (ir)
"""

FOOTER = """            default: ;
        endcase
    end

endmodule
"""

def main():
    t = table()
    w = sys.stdout.write
    w(HEADER)
    for code in range(256):
        mn, mode, kind, op, cyc = t[code]
        if mn == "-":
            continue
        w("            8'h%02X: begin kind = %-9s op = %-8s mode = %-7s cycles = 4'd%d; end  // %s\n"
          % (code, kind + ";", op + ";", AM[mode] + ";", cyc, comment(mn, mode, code)))
    w(FOOTER)

if __name__ == "__main__":
    main()
