//------------------------------------------------------------------------------
// huc6280_cpu.sv
//
// CPU core of the Hudson HuC6280 (the TurboGrafx-16 / PC Engine processor).
// It is a 65C02 with extra instructions: block transfers, ST0/ST1/ST2, TAM/TMA,
// TST, BSR, register swaps and clears, CSL/CSH (speed) and SET (T flag).
//
// This module is ONLY the processor: registers, ALU hook-up and the control
// state machine.  The memory mapper, timer, interrupt controller and I/O port
// live in their own files and are wired together in huc6280.sv.
//
// How it runs
//   * One state of the FSM = one CPU bus cycle.  The FSM only advances on a
//     clock edge where ce = 1, so the CPU speed is set by how often ce pulses.
//   * In each cycle the CPU drives addr (and rd, or we + dout).  For a read it
//     samples din on the clock edge that ends the cycle.
//   * Every instruction takes exactly the number of cycles the real chip takes.
//     The bus accesses are done first, then the FSM idles in S_PAD until the
//     documented cycle count has passed ("rem" counts the cycles that are left).
//
// HUC_MODE = 0 turns the core into a plain 65C02 (zero page at $0000, stack at
// $0100, no T flag, 65C02 flag rules for BIT #imm / TSB / TRB).  That setting
// exists only so the public 6502/65C02 test suites can be run in simulation.
//------------------------------------------------------------------------------
`timescale 1ns / 1ps
module huc6280_cpu
    import huc6280_pkg::*;
#(
    parameter bit HUC_MODE = 1'b1
) (
    input  logic        clk,
    input  logic        reset,          // synchronous, active high
    input  logic        ce,             // 1 = finish the current bus cycle on this clock edge

    // ---- bus (logical 16-bit address; the MMU translates it outside) --------
    output logic [15:0] addr,
    output logic        rd,             // this cycle reads memory
    output logic        we,             // this cycle writes memory
    output logic [7:0]  dout,
    input  logic [7:0]  din,
    output logic        io_direct,      // ST0/ST1/ST2: addr is an offset in bank $FF (skip the MMU)

    // ---- mapping-register access for TAM / TMA ------------------------------
    output logic        mpr_we,         // TAM: write A into the selected register(s)
    output logic [7:0]  mpr_sel,        // one bit per mapping register
    output logic [7:0]  mpr_wdata,
    input  logic [7:0]  mpr_rdata,      // TMA: value of the selected register

    // ---- interrupt requests (level, active high, already masked) ------------
    input  logic        nmi,            // edge sensitive
    input  logic        irq_tiq,        // timer
    input  logic        irq1,           // video chip
    input  logic        irq2,           // expansion / BRK vector

    // ---- status and debug ---------------------------------------------------
    output logic        speed_hi,       // 1 after CSH (7.16 MHz), 0 after CSL or reset (1.79 MHz)
    output logic        sync,           // this cycle is an opcode fetch
    output logic [15:0] dbg_pc,
    output logic [7:0]  dbg_a,
    output logic [7:0]  dbg_x,
    output logic [7:0]  dbg_y,
    output logic [7:0]  dbg_s,
    output logic [7:0]  dbg_p,
    output logic [7:0]  dbg_ir
);

    // On the HuC6280 the zero page and the stack sit at logical $2000 and $2100.
    localparam logic [7:0] ZP_PAGE = HUC_MODE ? 8'h20 : 8'h00;
    localparam logic [7:0] SP_PAGE = HUC_MODE ? 8'h21 : 8'h01;

    // Vectors.  The 65C02 test mode uses the 6502 layout instead.
    localparam logic [15:0] V_RESET = HUC_MODE ? VEC_RESET : 16'hFFFC;
    localparam logic [15:0] V_NMI   = HUC_MODE ? VEC_NMI   : 16'hFFFA;
    localparam logic [15:0] V_TIMER = HUC_MODE ? VEC_TIMER : 16'hFFFE;
    localparam logic [15:0] V_IRQ1  = HUC_MODE ? VEC_IRQ1  : 16'hFFFE;
    localparam logic [15:0] V_IRQ2  = HUC_MODE ? VEC_IRQ2  : 16'hFFFE;   // also BRK

    //--------------------------------------------------------------------------
    // Control states (one per bus cycle)
    //--------------------------------------------------------------------------
    typedef enum logic [5:0] {
        S_FETCH,    // read the opcode
        S_IMPL,     // execute a register-only instruction
        S_OP1,      // read operand byte 1
        S_OP2,      // read operand byte 2
        S_TSTI,     // TST: read the immediate mask
        S_PTRL,     // read pointer low byte
        S_PTRH,     // read pointer high byte
        S_READ,     // read the memory operand
        S_WRITE,    // write the memory operand
        S_TREAD,    // T-flag mode: read  zero page [X]
        S_TWRITE,   // T-flag mode: write zero page [X]
        S_STW,      // ST0/1/2: write the immediate to the VDC
        S_PUSH,     // push a register
        S_PULL,     // pull a register
        S_JSRH,     // JSR/BSR: push PC high
        S_JSRL,     // JSR/BSR: push PC low
        S_RTIP,     // RTI: pull P
        S_RTSL,     // RTS/RTI: pull PC low
        S_RTSH,     // RTS/RTI: pull PC high
        S_BRK,      // BRK: skip the padding byte
        S_INTH,     // interrupt/BRK: push PC high
        S_INTL,     // interrupt/BRK: push PC low
        S_INTP,     // interrupt/BRK: push P
        S_VECL,     // read vector low byte
        S_VECH,     // read vector high byte
        S_BBREL,    // BBR/BBS: read the branch offset
        S_BLKOP,    // block transfer: read the 6 operand bytes
        S_BLKPY,    // block transfer: push Y
        S_BLKPA,    // block transfer: push A
        S_BLKPX,    // block transfer: push X
        S_BLKRD,    // block transfer: read a source byte
        S_BLKWR,    // block transfer: write the destination byte
        S_BLKWAIT,  // block transfer: 4 idle cycles per byte
        S_BLKLX,    // block transfer: pull X
        S_BLKLA,    // block transfer: pull A
        S_BLKLY,    // block transfer: pull Y
        S_PAD       // idle until the instruction's cycle count is used up
    } state_t;

    state_t state;

    //--------------------------------------------------------------------------
    // Programmer-visible registers
    //--------------------------------------------------------------------------
    logic [15:0] pc;
    logic [7:0]  a, x, y, s;
    logic        fn, fv, ft, fd, fi, fz, fc;    // P = N V T B D I Z C  (B exists only on the stack)

    //--------------------------------------------------------------------------
    // Internal registers
    //--------------------------------------------------------------------------
    logic [7:0]  ir;            // opcode being executed
    logic [7:0]  opl;           // first operand byte
    logic [15:0] ea;            // effective address / pointer address
    logic [7:0]  mdr;           // data latch
    logic [7:0]  imm_r;         // TST immediate mask
    logic [4:0]  rem;           // cycles left in this instruction, including the current one

    logic [15:0] vec;           // vector address for the interrupt sequence
    logic        brk_flag;      // value of the B bit pushed by the interrupt sequence
    logic        nmi_q, nmi_pend;
    logic        i_prev;        // I flag as it was before the previous instruction
    logic        i_delay;       // previous instruction was CLI / SEI / PLP

    logic [15:0] blk_src, blk_dst, blk_len;
    logic [2:0]  blk_i;         // operand byte index (S_BLKOP) / idle counter (S_BLKWAIT)
    logic        blk_alt;       // alternate bit for TIA / TAI

    //--------------------------------------------------------------------------
    // Instruction decode.  During S_FETCH the opcode is still on din.
    //--------------------------------------------------------------------------
    logic [7:0]  dec_ir;
    kind_t       d_kind;
    op_t         d_op;
    amode_t      d_mode;
    logic [3:0]  d_cycles;

    assign dec_ir = (state == S_FETCH) ? din : ir;

    huc6280_decode u_decode (
        .ir     (dec_ir),
        .kind   (d_kind),
        .op     (d_op),
        .mode   (d_mode),
        .cycles (d_cycles)
    );

    //--------------------------------------------------------------------------
    // Small helper signals
    //--------------------------------------------------------------------------
    // T-flag mode: ADC/AND/EOR/ORA work on zero page [X] instead of A
    logic t_mode;
    assign t_mode = HUC_MODE && ft &&
                    (d_op == OP_ADC || d_op == OP_AND || d_op == OP_EOR || d_op == OP_ORA);

    // decimal ADC / SBC take one extra cycle
    logic [2:0] dec_extra;
    assign dec_extra = (fd && (d_op == OP_ADC || d_op == OP_SBC)) ? 3'd1 : 3'd0;

    // conditional branch: opcode bits 7:6 pick the flag, bit 5 the value to match
    logic br_flag, br_taken;
    always_comb begin
        unique case (ir[7:6])
            2'b00:   br_flag = fn;
            2'b01:   br_flag = fv;
            2'b10:   br_flag = fc;
            default: br_flag = fz;
        endcase
        br_taken = (ir == 8'h80) ? 1'b1 : (br_flag == ir[5]);   // $80 = BRA
    end

    // sign-extended branch offsets
    logic [15:0] rel_din, rel_opl;
    assign rel_din = {{8{din[7]}}, din};
    assign rel_opl = {{8{opl[7]}}, opl};

    // BBRn / BBSn / RMBn / SMBn : bit number in opcode bits 6:4, set/clear in bit 7
    logic [7:0] bit_mask;
    assign bit_mask = 8'h01 << ir[6:4];

    // index register added to an absolute address
    logic [7:0] abs_index;
    assign abs_index = (d_mode == AM_ABX) ? x :
                       (d_mode == AM_ABY) ? y : 8'h00;

    // state that follows once the effective address is known
    state_t after_ea;
    always_comb begin
        if (d_kind == K_STORE) after_ea = S_WRITE;
        else                   after_ea = S_READ;
    end

    // block transfer type, straight from the opcode
    logic blk_tii, blk_tdd, blk_tin, blk_tia, blk_tai;
    assign blk_tii = (ir == 8'h73);
    assign blk_tdd = (ir == 8'hC3);
    assign blk_tin = (ir == 8'hD3);
    assign blk_tia = (ir == 8'hE3);
    assign blk_tai = (ir == 8'hF3);

    // Processor status byte as it goes on the stack.  The B bit only exists there:
    // PHP and BRK push B = 1, hardware interrupts push B = 0.
    // Bit 5 is the T flag on the HuC6280 (always read as 0 by PHP / BRK, because
    // every instruction clears T) and a constant 1 on a 65C02.
    logic [7:0] p_irq, p_brk;
    assign p_irq = {fn, fv, (HUC_MODE ? ft   : 1'b1), 1'b0, fd, fi, fz, fc};
    assign p_brk = {fn, fv, (HUC_MODE ? 1'b0 : 1'b1), 1'b1, fd, fi, fz, fc};

    //--------------------------------------------------------------------------
    // Interrupt recognition (checked once per instruction, in S_FETCH).
    // CLI, SEI and PLP change I one instruction late, as on the real chip.
    //--------------------------------------------------------------------------
    logic        i_eff, int_take;
    logic [15:0] int_vec;

    assign i_eff    = i_delay ? i_prev : fi;
    assign int_take = nmi_pend | ((irq_tiq | irq1 | irq2) & ~i_eff);

    always_comb begin
        if      (nmi_pend) int_vec = V_NMI;
        else if (irq_tiq)  int_vec = V_TIMER;
        else if (irq1)     int_vec = V_IRQ1;
        else               int_vec = V_IRQ2;
    end

    //--------------------------------------------------------------------------
    // ALU and its input selection
    //--------------------------------------------------------------------------
    alu_op_t    alu_op;
    logic [7:0] alu_a, alu_b, alu_y;
    logic       alu_c, alu_v;

    always_comb begin
        alu_a  = a;
        alu_b  = din;
        alu_op = ALU_PASS;

        // function
        unique case (d_op)
            OP_ADC:                  alu_op = ALU_ADC;
            OP_SBC:                  alu_op = ALU_SBC;
            OP_AND:                  alu_op = ALU_AND;
            OP_ORA:                  alu_op = ALU_ORA;
            OP_EOR:                  alu_op = ALU_EOR;
            OP_CMP, OP_CPX, OP_CPY:  alu_op = ALU_CMP;
            OP_ASL:                  alu_op = ALU_ASL;
            OP_LSR:                  alu_op = ALU_LSR;
            OP_ROL:                  alu_op = ALU_ROL;
            OP_ROR:                  alu_op = ALU_ROR;
            OP_INC, OP_INX, OP_INY:  alu_op = ALU_INC;
            OP_DEC, OP_DEX, OP_DEY:  alu_op = ALU_DEC;
            default:                 alu_op = ALU_PASS;
        endcase

        // operands
        if (state == S_TREAD) begin
            alu_a = din;                    // zero page [X]
            alu_b = mdr;                    // the instruction's operand
        end else if (d_kind == K_RMW) begin
            alu_a = din;                    // memory operand of a shift / INC / DEC
        end else begin
            unique case (d_op)
                OP_CPX, OP_INX, OP_DEX: alu_a = x;
                OP_CPY, OP_INY, OP_DEY: alu_a = y;
                default:                alu_a = a;
            endcase
        end
    end

    huc6280_alu u_alu (
        .op    (alu_op),
        .a     (alu_a),
        .b     (alu_b),
        .c_in  (fc),
        .dec   (fd),
        .y     (alu_y),
        .c_out (alu_c),
        .v_out (alu_v)
    );

    //--------------------------------------------------------------------------
    // Bus outputs (combinational, valid for the whole cycle)
    //--------------------------------------------------------------------------
    logic [7:0] s_inc;
    assign s_inc = s + 8'd1;

    always_comb begin
        addr      = pc;
        rd        = 1'b0;
        we        = 1'b0;
        dout      = mdr;
        io_direct = 1'b0;

        unique case (state)
            S_FETCH, S_OP1, S_OP2, S_TSTI, S_BRK, S_BBREL, S_BLKOP: begin
                addr = pc;
                rd   = 1'b1;
            end

            S_PTRL, S_PTRH, S_READ: begin
                addr = ea;
                rd   = 1'b1;
            end

            S_WRITE: begin
                addr = ea;
                we   = 1'b1;
                if (d_kind == K_STORE) begin
                    unique case (d_op)
                        OP_STA:  dout = a;
                        OP_STX:  dout = x;
                        OP_STY:  dout = y;
                        default: dout = 8'h00;      // STZ
                    endcase
                end
            end

            S_TREAD: begin
                addr = {ZP_PAGE, x};
                rd   = 1'b1;
            end

            S_TWRITE: begin
                addr = {ZP_PAGE, x};
                we   = 1'b1;
            end

            S_STW: begin
                // ST0 -> $0000, ST1 -> $0002, ST2 -> $0003 of the I/O bank
                addr      = {14'b0, (ir[5:4] != 2'b00), ir[5]};
                io_direct = 1'b1;
                we        = 1'b1;
            end

            S_PUSH: begin
                addr = {SP_PAGE, s};
                we   = 1'b1;
                unique case (d_op)
                    OP_PHA:  dout = a;
                    OP_PHX:  dout = x;
                    OP_PHY:  dout = y;
                    default: dout = p_brk;                  // PHP
                endcase
            end

            S_JSRH, S_INTH: begin addr = {SP_PAGE, s}; we = 1'b1; dout = pc[15:8]; end
            S_JSRL, S_INTL: begin addr = {SP_PAGE, s}; we = 1'b1; dout = pc[7:0];  end
            S_INTP:         begin addr = {SP_PAGE, s}; we = 1'b1; dout = brk_flag ? p_brk : p_irq; end
            S_BLKPY:        begin addr = {SP_PAGE, s}; we = 1'b1; dout = y; end
            S_BLKPA:        begin addr = {SP_PAGE, s}; we = 1'b1; dout = a; end
            S_BLKPX:        begin addr = {SP_PAGE, s}; we = 1'b1; dout = x; end

            S_PULL, S_RTIP, S_RTSL, S_RTSH, S_BLKLX, S_BLKLA, S_BLKLY: begin
                addr = {SP_PAGE, s_inc};
                rd   = 1'b1;
            end

            S_VECL: begin addr = vec;              rd = 1'b1; end
            S_VECH: begin addr = {vec[15:1], 1'b1}; rd = 1'b1; end

            S_BLKRD: begin
                addr = blk_src + {15'b0, (blk_tai & blk_alt)};
                rd   = 1'b1;
            end

            S_BLKWR: begin
                addr = blk_dst + {15'b0, (blk_tia & blk_alt)};
                we   = 1'b1;
            end

            default: ;      // S_IMPL, S_PAD, S_BLKWAIT: no bus access
        endcase
    end

    // TAM / TMA: the operand byte (on din) selects the mapping register(s)
    assign mpr_sel   = din;
    assign mpr_wdata = a;
    assign mpr_we    = (state == S_OP1) && (d_kind == K_TAM);

    //--------------------------------------------------------------------------
    // Sequential logic
    //--------------------------------------------------------------------------
    // N and Z from a result byte
    task automatic set_nz(input logic [7:0] v);
        fn <= v[7];
        fz <= (v == 8'h00);
    endtask

    // Last working cycle of an instruction: go back to S_FETCH, or idle in
    // S_PAD until the documented cycle count is reached.  "extra" adds cycles
    // (taken branch, decimal mode, T-flag mode).  Every instruction clears T.
    task automatic finish(input logic [2:0] extra);
        ft <= 1'b0;
        if ((rem + {2'b0, extra}) <= 5'd1) state <= S_FETCH;
        else                               state <= S_PAD;
        rem <= rem + {2'b0, extra} - 5'd1;
    endtask

    // K_READ instructions: the operand m is on the bus in this cycle
    task automatic exec_read(input logic [7:0] m);
        if (t_mode) begin
            mdr   <= m;                 // keep the operand, go fetch zero page [X]
            state <= S_TREAD;
        end else begin
            finish(dec_extra);
            unique case (d_op)
                OP_LDA: begin a <= m; set_nz(m); end
                OP_LDX: begin x <= m; set_nz(m); end
                OP_LDY: begin y <= m; set_nz(m); end

                OP_ADC, OP_SBC: begin
                    a  <= alu_y;
                    fc <= alu_c;
                    if (!fd) fv <= alu_v;       // V is left alone in decimal mode
                    set_nz(alu_y);
                end

                OP_AND, OP_ORA, OP_EOR: begin
                    a <= alu_y;
                    set_nz(alu_y);
                end

                OP_CMP, OP_CPX, OP_CPY: begin
                    fc <= alu_c;
                    set_nz(alu_y);
                end

                OP_BIT: begin
                    fz <= ((a & m) == 8'h00);
                    // a 65C02 leaves N and V alone for BIT #imm; the HuC6280 does not
                    if (HUC_MODE || d_mode != AM_IMM) begin
                        fn <= m[7];
                        fv <= m[6];
                    end
                end

                default: ;
            endcase
        end
    endtask

    always_ff @(posedge clk) begin
        // NMI is edge triggered: remember a rising edge until it is serviced
        nmi_q <= nmi;
        if (nmi & ~nmi_q) nmi_pend <= 1'b1;

        if (reset) begin
            state    <= S_VECL;         // come out of reset by loading PC from $FFFE
            vec      <= V_RESET;
            rem      <= 5'd2;
            pc       <= 16'h0000;
            a        <= 8'h00;
            x        <= 8'h00;
            y        <= 8'h00;
            s        <= 8'hFF;
            fn       <= 1'b0;
            fv       <= 1'b0;
            ft       <= 1'b0;
            fd       <= 1'b0;
            fi       <= 1'b1;
            fz       <= 1'b0;
            fc       <= 1'b0;
            ir       <= 8'hEA;
            opl      <= 8'h00;
            ea       <= 16'h0000;
            mdr      <= 8'h00;
            imm_r    <= 8'h00;
            brk_flag <= 1'b0;
            nmi_q    <= 1'b0;
            nmi_pend <= 1'b0;
            i_prev   <= 1'b1;
            i_delay  <= 1'b0;
            speed_hi <= 1'b0;           // the chip starts in low-speed mode
            blk_src  <= 16'h0000;
            blk_dst  <= 16'h0000;
            blk_len  <= 16'h0000;
            blk_i    <= 3'd0;
            blk_alt  <= 1'b0;
        end else if (ce) begin
            rem <= rem - 5'd1;          // default; finish() and S_FETCH override it

            unique case (state)

                //--------------------------------------------------------------
                S_FETCH: begin
                    if (int_take) begin
                        // Take the interrupt instead of running this opcode.
                        // PC still points at the instruction we skipped.
                        vec      <= int_vec;
                        brk_flag <= 1'b0;
                        i_delay  <= 1'b0;
                        if (nmi_pend) nmi_pend <= 1'b0;
                        rem      <= 5'd7;                   // 8 cycles in total
                        state    <= S_INTH;
                    end else begin
                        ir      <= din;
                        pc      <= pc + 16'd1;
                        rem     <= {1'b0, d_cycles} - 5'd1;
                        i_prev  <= fi;
                        i_delay <= (din == 8'h58) || (din == 8'h78) || (din == 8'h28);
                        blk_i   <= 3'd0;

                        unique case (d_kind)
                            K_IMPL:  state <= S_IMPL;
                            K_PUSH:  state <= S_PUSH;
                            K_PULL:  state <= S_PULL;
                            K_RTS:   state <= S_RTSL;
                            K_RTI:   state <= S_RTIP;
                            K_BRK:   state <= S_BRK;
                            K_TST:   state <= S_TSTI;
                            K_BLK:   state <= S_BLKOP;
                            default: state <= S_OP1;
                        endcase
                    end
                end

                //--------------------------------------------------------------
                // Register-only instructions
                S_IMPL: begin
                    finish(3'd0);
                    unique case (d_op)
                        OP_ASL, OP_LSR, OP_ROL, OP_ROR: begin
                            a  <= alu_y;
                            fc <= alu_c;
                            set_nz(alu_y);
                        end
                        OP_INC, OP_DEC: begin a <= alu_y; set_nz(alu_y); end
                        OP_INX, OP_DEX: begin x <= alu_y; set_nz(alu_y); end
                        OP_INY, OP_DEY: begin y <= alu_y; set_nz(alu_y); end

                        OP_TAX: begin x <= a; set_nz(a); end
                        OP_TAY: begin y <= a; set_nz(a); end
                        OP_TXA: begin a <= x; set_nz(x); end
                        OP_TYA: begin a <= y; set_nz(y); end
                        OP_TSX: begin x <= s; set_nz(s); end
                        OP_TXS: s <= x;

                        OP_CLC: fc <= 1'b0;
                        OP_SEC: fc <= 1'b1;
                        OP_CLI: fi <= 1'b0;
                        OP_SEI: fi <= 1'b1;
                        OP_CLD: fd <= 1'b0;
                        OP_SED: fd <= 1'b1;
                        OP_CLV: fv <= 1'b0;

                        OP_SXY: begin x <= y; y <= x; end
                        OP_SAX: begin a <= x; x <= a; end
                        OP_SAY: begin a <= y; y <= a; end
                        OP_CLA: a <= 8'h00;
                        OP_CLX: x <= 8'h00;
                        OP_CLY: y <= 8'h00;

                        OP_CSL: speed_hi <= 1'b0;
                        OP_CSH: speed_hi <= 1'b1;
                        OP_SET: ft <= HUC_MODE;     // overrides the clear in finish()

                        default: ;                  // NOP and undefined opcodes
                    endcase
                end

                //--------------------------------------------------------------
                // First operand byte
                S_OP1: begin
                    opl <= din;
                    unique case (d_mode)
                        AM_IMM: begin
                            pc <= pc + 16'd1;
                            unique case (d_kind)
                                K_READ:  exec_read(din);
                                K_ST:    begin mdr <= din; state <= S_STW; end
                                K_TAM:   finish(3'd0);                      // write happens in huc6280_mmu
                                K_TMA:   begin a <= mpr_rdata; finish(3'd0); end
                                default: finish(3'd0);
                            endcase
                        end

                        AM_REL: begin
                            if (d_kind == K_BSR) begin
                                state <= S_JSRH;            // PC stays on the offset byte
                            end else if (br_taken) begin
                                pc <= pc + 16'd1 + rel_din;
                                finish(3'd2);
                            end else begin
                                pc <= pc + 16'd1;
                                finish(3'd0);
                            end
                        end

                        AM_ZP:  begin pc <= pc + 16'd1; ea <= {ZP_PAGE, din};      state <= after_ea; end
                        AM_ZPX: begin pc <= pc + 16'd1; ea <= {ZP_PAGE, din + x};  state <= after_ea; end
                        AM_ZPY: begin pc <= pc + 16'd1; ea <= {ZP_PAGE, din + y};  state <= after_ea; end
                        AM_IZX: begin pc <= pc + 16'd1; ea <= {ZP_PAGE, din + x};  state <= S_PTRL;   end
                        AM_IZY,
                        AM_IZP: begin pc <= pc + 16'd1; ea <= {ZP_PAGE, din};      state <= S_PTRL;   end

                        default: begin                      // AM_ABS / AM_ABX / AM_ABY
                            pc    <= pc + 16'd1;
                            state <= S_OP2;
                        end
                    endcase
                end

                //--------------------------------------------------------------
                // Second operand byte (high byte of an absolute address)
                S_OP2: begin
                    unique case (d_kind)
                        K_JMP: begin
                            pc <= {din, opl};
                            finish(3'd0);
                        end
                        K_JSR: begin
                            ea    <= {din, opl};            // PC stays on the last operand byte
                            state <= S_JSRH;
                        end
                        K_JMPI: begin
                            pc    <= pc + 16'd1;
                            ea    <= {din, opl} + {8'h00, abs_index};
                            state <= S_PTRL;
                        end
                        default: begin
                            pc    <= pc + 16'd1;
                            ea    <= {din, opl} + {8'h00, abs_index};
                            state <= after_ea;
                        end
                    endcase
                end

                //--------------------------------------------------------------
                // TST #imm,addr : immediate first, then a normal address
                S_TSTI: begin
                    imm_r <= din;
                    pc    <= pc + 16'd1;
                    state <= S_OP1;
                end

                //--------------------------------------------------------------
                // Pointer fetch for (zp,X) (zp),Y (zp) and JMP (abs) / (abs,X)
                S_PTRL: begin
                    mdr <= din;
                    if (d_kind == K_JMPI) ea <= ea + 16'd1;
                    else                  ea <= {ea[15:8], ea[7:0] + 8'd1};    // stays in the zero page
                    state <= S_PTRH;
                end

                S_PTRH: begin
                    if (d_kind == K_JMPI) begin
                        pc <= {din, mdr};
                        finish(3'd0);
                    end else begin
                        ea    <= {din, mdr} + ((d_mode == AM_IZY) ? {8'h00, y} : 16'h0000);
                        state <= after_ea;
                    end
                end

                //--------------------------------------------------------------
                // Memory operand is on the bus
                S_READ: begin
                    unique case (d_kind)
                        K_READ: exec_read(din);

                        K_RMW: begin
                            state <= S_WRITE;
                            unique case (d_op)
                                OP_ASL, OP_LSR, OP_ROL, OP_ROR: begin
                                    mdr <= alu_y;
                                    fc  <= alu_c;
                                    set_nz(alu_y);
                                end
                                OP_INC, OP_DEC: begin
                                    mdr <= alu_y;
                                    set_nz(alu_y);
                                end
                                OP_TSB: begin
                                    mdr <= din | a;
                                    if (HUC_MODE) begin
                                        fn <= din[7];
                                        fv <= din[6];
                                        fz <= ((din | a) == 8'h00);
                                    end else begin
                                        fz <= ((din & a) == 8'h00);
                                    end
                                end
                                OP_TRB: begin
                                    mdr <= din & ~a;
                                    if (HUC_MODE) begin
                                        fn <= din[7];
                                        fv <= din[6];
                                        fz <= ((din & ~a) == 8'h00);
                                    end else begin
                                        fz <= ((din & a) == 8'h00);
                                    end
                                end
                                OP_RMB:  mdr <= din & ~bit_mask;
                                OP_SMB:  mdr <= din | bit_mask;
                                default: mdr <= din;
                            endcase
                        end

                        K_TST: begin
                            fn <= din[7];
                            fv <= din[6];
                            fz <= ((din & imm_r) == 8'h00);
                            finish(3'd0);
                        end

                        K_BBX: begin
                            mdr   <= din;
                            state <= S_BBREL;
                        end

                        default: finish(3'd0);
                    endcase
                end

                S_WRITE: finish(3'd0);

                //--------------------------------------------------------------
                // T-flag mode: zero page [X] takes the place of the accumulator
                S_TREAD: begin
                    mdr <= alu_y;
                    set_nz(alu_y);
                    if (d_op == OP_ADC) begin
                        fc <= alu_c;
                        if (!fd) fv <= alu_v;
                    end
                    state <= S_TWRITE;
                end

                S_TWRITE: finish(3'd3 + dec_extra);

                //--------------------------------------------------------------
                S_STW: finish(3'd0);

                //--------------------------------------------------------------
                // BBRn / BBSn : branch if the tested bit matches
                S_BBREL: begin
                    if (((mdr & bit_mask) != 8'h00) == ir[7]) begin
                        pc <= pc + 16'd1 + rel_din;
                        finish(3'd2);
                    end else begin
                        pc <= pc + 16'd1;
                        finish(3'd0);
                    end
                end

                //--------------------------------------------------------------
                // Stack
                S_PUSH: begin
                    s <= s - 8'd1;
                    finish(3'd0);
                end

                S_PULL: begin
                    s <= s_inc;
                    finish(3'd0);
                    unique case (d_op)
                        OP_PLA: begin a <= din; set_nz(din); end
                        OP_PLX: begin x <= din; set_nz(din); end
                        OP_PLY: begin y <= din; set_nz(din); end
                        default: begin                      // PLP
                            fn <= din[7];
                            fv <= din[6];
                            ft <= HUC_MODE & din[5];        // overrides the clear in finish()
                            fd <= din[3];
                            fi <= din[2];
                            fz <= din[1];
                            fc <= din[0];
                        end
                    endcase
                end

                //--------------------------------------------------------------
                // JSR abs / BSR rel : push the address of the last instruction byte
                S_JSRH: begin
                    s     <= s - 8'd1;
                    state <= S_JSRL;
                end

                S_JSRL: begin
                    s <= s - 8'd1;
                    if (d_kind == K_JSR) pc <= ea;
                    else                 pc <= pc + 16'd1 + rel_opl;
                    finish(3'd0);
                end

                //--------------------------------------------------------------
                // RTI pulls P first, then shares the PC pulls with RTS
                S_RTIP: begin
                    s  <= s_inc;
                    fn <= din[7];
                    fv <= din[6];
                    ft <= HUC_MODE & din[5];
                    fd <= din[3];
                    fi <= din[2];
                    fz <= din[1];
                    fc <= din[0];
                    state <= S_RTSL;
                end

                S_RTSL: begin
                    s     <= s_inc;
                    mdr   <= din;
                    state <= S_RTSH;
                end

                S_RTSH: begin
                    s <= s_inc;
                    finish(3'd0);
                    if (d_kind == K_RTI) begin
                        pc <= {din, mdr};
                        ft <= ft;                           // RTI keeps the T flag it pulled
                    end else begin
                        pc <= {din, mdr} + 16'd1;
                    end
                end

                //--------------------------------------------------------------
                // BRK and hardware interrupts share the push + vector sequence
                S_BRK: begin
                    pc       <= pc + 16'd1;                 // BRK has a padding byte
                    vec      <= V_IRQ2;
                    brk_flag <= 1'b1;
                    state    <= S_INTH;
                end

                S_INTH: begin s <= s - 8'd1; state <= S_INTL; end
                S_INTL: begin s <= s - 8'd1; state <= S_INTP; end

                S_INTP: begin
                    s     <= s - 8'd1;
                    fi    <= 1'b1;
                    fd    <= 1'b0;
                    ft    <= 1'b0;
                    state <= S_VECL;
                end

                S_VECL: begin
                    mdr   <= din;
                    state <= S_VECH;
                end

                S_VECH: begin
                    pc <= {din, mdr};
                    finish(3'd0);
                end

                //--------------------------------------------------------------
                // Block transfers: opcode, src, dst, len (little endian words).
                // 17 cycles of overhead plus 6 cycles per byte moved.
                S_BLKOP: begin
                    pc    <= pc + 16'd1;
                    blk_i <= blk_i + 3'd1;
                    unique case (blk_i)
                        3'd0:    blk_src[7:0]  <= din;
                        3'd1:    blk_src[15:8] <= din;
                        3'd2:    blk_dst[7:0]  <= din;
                        3'd3:    blk_dst[15:8] <= din;
                        3'd4:    blk_len[7:0]  <= din;
                        default: begin
                            blk_len[15:8] <= din;
                            blk_alt       <= 1'b0;
                            state         <= S_BLKPY;
                        end
                    endcase
                end

                S_BLKPY: begin s <= s - 8'd1; state <= S_BLKPA; end
                S_BLKPA: begin s <= s - 8'd1; state <= S_BLKPX; end
                S_BLKPX: begin s <= s - 8'd1; state <= S_BLKRD; end

                S_BLKRD: begin
                    mdr   <= din;
                    state <= S_BLKWR;
                end

                S_BLKWR: begin
                    // TII: src+ dst+   TDD: src- dst-   TIN: src+ dst fixed
                    // TIA: src+ dst alternates          TAI: src alternates dst+
                    if (blk_tii | blk_tin | blk_tia) blk_src <= blk_src + 16'd1;
                    if (blk_tdd)                     blk_src <= blk_src - 16'd1;
                    if (blk_tii | blk_tai)           blk_dst <= blk_dst + 16'd1;
                    if (blk_tdd)                     blk_dst <= blk_dst - 16'd1;
                    blk_alt <= ~blk_alt;
                    blk_len <= blk_len - 16'd1;             // a length of 0 means 65536
                    blk_i   <= 3'd3;
                    state   <= S_BLKWAIT;
                end

                S_BLKWAIT: begin
                    blk_i <= blk_i - 3'd1;
                    if (blk_i == 3'd0) begin
                        if (blk_len == 16'h0000) state <= S_BLKLX;     // all bytes moved
                        else                     state <= S_BLKRD;
                    end
                end

                S_BLKLX: begin s <= s_inc; x <= din; state <= S_BLKLA; end
                S_BLKLA: begin s <= s_inc; a <= din; state <= S_BLKLY; end

                S_BLKLY: begin
                    s     <= s_inc;
                    y     <= din;
                    ft    <= 1'b0;
                    rem   <= 5'd4;                          // 4 more idle cycles
                    state <= S_PAD;
                end

                //--------------------------------------------------------------
                S_PAD: begin
                    if (rem <= 5'd1) state <= S_FETCH;
                end

                default: state <= S_FETCH;
            endcase
        end
    end

    //--------------------------------------------------------------------------
    // Status and debug outputs
    //--------------------------------------------------------------------------
    assign sync   = (state == S_FETCH);
    assign dbg_pc = pc;
    assign dbg_a  = a;
    assign dbg_x  = x;
    assign dbg_y  = y;
    assign dbg_s  = s;
    assign dbg_p  = p_irq;
    assign dbg_ir = ir;

endmodule
