/*
This file was written by AI, where we gave it the HUC6280 documentation and the prompt attachted at the end of this. Note that this file is the biggest in the project,
and while it was our intention that this core file would be created manually, given the time constraints of the final project, we would not have been able to write this
code by hand and still expect to get anything else done, like the video, audio, etc. This file is over 500 lines long.

*/
`timescale 1ns / 1ps

//huc6280 cpu core
//a 65C02 plus the huc6280 extras: block moves, ST0 ST1 ST2, TAM TMA, TST, BSR,
//register swaps and clears, CSL CSH and SET (T flag)
//one state is one bus cycle and the fsm only moves when ce is 1
//the bus cycles run first, then S_PAD idles until the real cycle count is used up
//HUC_MODE = 0 gives a plain 65C02 (zero page $0000, stack $0100, no T flag)
//so the Klaus Dormann test programs can run in simulation

module huc6280_cpu
    import huc6280_pkg::*;
#(
    parameter bit HUC_MODE = 1'b1
) (
    input  logic        clk, reset, ce,
    output logic [15:0] addr,
    output logic        rd, we,
    output logic [7:0]  dout,
    input  logic [7:0]  din,
    output logic        io_direct,                  //ST0 ST1 ST2 go straight to bank $FF
    output logic        mpr_we,                     //TAM
    output logic [7:0]  mpr_sel, mpr_wdata,
    input  logic [7:0]  mpr_rdata,                  //TMA
    input  logic        nmi, irq_tiq, irq1, irq2,
    output logic        speed_hi, sync,
    output logic [15:0] dbg_pc,
    output logic [7:0]  dbg_a, dbg_x, dbg_y, dbg_s, dbg_p, dbg_ir
);

    localparam logic [7:0]  ZP = HUC_MODE ? 8'h20 : 8'h00;     //zero page
    localparam logic [7:0]  SP = HUC_MODE ? 8'h21 : 8'h01;     //stack page
    localparam logic [15:0] V_RESET = HUC_MODE ? VEC_RESET : 16'hFFFC;
    localparam logic [15:0] V_NMI   = HUC_MODE ? VEC_NMI   : 16'hFFFA;
    localparam logic [15:0] V_TIMER = HUC_MODE ? VEC_TIMER : 16'hFFFE;
    localparam logic [15:0] V_IRQ1  = HUC_MODE ? VEC_IRQ1  : 16'hFFFE;
    localparam logic [15:0] V_IRQ2  = HUC_MODE ? VEC_IRQ2  : 16'hFFFE;

    typedef enum logic [5:0] {
        S_FETCH, S_IMPL, S_OP1, S_OP2, S_TSTI, S_PTRL, S_PTRH, S_READ, S_WRITE,
        S_TREAD, S_TWRITE, S_STW, S_PUSH, S_PULL, S_JSRH, S_JSRL, S_RTIP, S_RTSL, S_RTSH,
        S_BRK, S_INTH, S_INTL, S_INTP, S_VECL, S_VECH, S_BBREL,
        S_BLKOP, S_BLKPY, S_BLKPA, S_BLKPX, S_BLKRD, S_BLKWR, S_BLKWAIT, S_BLKLX, S_BLKLA, S_BLKLY,
        S_PAD
    } state_t;

    //status register, B only exists on the stack so p.b stays 0
    typedef struct packed {logic n, v, t, b, d, i, z, c;} flags_t;

    //block move operands in the order they are read: src, dst, len (low byte first)
    typedef struct packed {logic [15:0] len, dst, src;} blk_t;

    state_t      state;
    logic [15:0] pc, ea, vec;
    logic [7:0]  a, x, y, s, ir, opl, mdr, imm_r;
    flags_t      p;
    logic [4:0]  rem;                              //cycles left including this one
    logic        brk_flag, nmi_q, nmi_pend, i_prev, i_delay;
    blk_t        blk;
    logic [2:0]  blk_i;                            //operand byte count or idle count
    logic        blk_alt;                          //flips each byte for TIA and TAI

    //decode, the opcode is still on din during S_FETCH
    kind_t      d_kind;
    op_t        d_op;
    amode_t     d_mode;
    logic [3:0] d_cycles;
    huc6280_decode u_decode (.ir(state == S_FETCH ? din : ir), .kind(d_kind), .op(d_op), .mode(d_mode), .cycles(d_cycles));

    //status byte for the stack: PHP and BRK push B = 1, interrupts push B = 0
    //bit 5 is T on the huc6280 (0 for PHP and BRK since T is always clear by then), 1 on a 65C02
    function automatic logic [7:0] pack_p(input logic brk);
        return {p.n, p.v, HUC_MODE ? (p.t & ~brk) : 1'b1, brk, p.d, p.i, p.z, p.c};
    endfunction

    function automatic flags_t unpack_p(input logic [7:0] m);
        return '{n: m[7], v: m[6], t: HUC_MODE & m[5], b: 1'b0, d: m[3], i: m[2], z: m[1], c: m[0]};
    endfunction

    //helper signals
    logic        t_mode, br_taken;
    logic [2:0]  dec_extra;
    logic [3:0]  br_flags;
    logic [7:0]  bit_mask, s_inc, zp_index, abs_index, tb_res;
    logic [15:0] rel_din, rel_opl;
    state_t      after_ea;

    assign t_mode    = HUC_MODE && p.t && (d_op inside {OP_ADC, OP_AND, OP_EOR, OP_ORA});   //work on zp[X] not A
    assign dec_extra = 3'(p.d && (d_op inside {OP_ADC, OP_SBC}));                          //decimal takes 1 more
    assign br_flags  = {p.z, p.c, p.v, p.n};                                               //opcode bits 7:6 pick one
    assign br_taken  = (ir == 8'h80) || (br_flags[ir[7:6]] == ir[5]);                     //$80 is BRA
    assign bit_mask  = 8'h01 << ir[6:4];                                                   //BBR BBS RMB SMB bit
    assign s_inc     = s + 8'd1;
    assign zp_index  = (d_mode inside {AM_ZPX, AM_IZX}) ? x : (d_mode == AM_ZPY) ? y : 8'h00;
    assign abs_index = (d_mode == AM_ABX) ? x : (d_mode == AM_ABY) ? y : 8'h00;
    assign tb_res    = (d_op == OP_TSB) ? (din | a) : (din & ~a);                          //TSB and TRB result
    assign rel_din   = {{8{din[7]}}, din};
    assign rel_opl   = {{8{opl[7]}}, opl};
    assign after_ea  = (d_kind == K_STORE) ? S_WRITE : S_READ;

    //block move address steps: TII src+ dst+, TDD src- dst-, TIN src+,
    //TIA src+ with dst flipping, TAI dst+ with src flipping
    logic src_up, src_dn, dst_up, dst_dn, blk_tia, blk_tai;
    assign blk_tia = (ir == 8'hE3);
    assign blk_tai = (ir == 8'hF3);
    assign src_up  = ir inside {8'h73, 8'hD3, 8'hE3};
    assign dst_up  = ir inside {8'h73, 8'hF3};
    assign src_dn  = (ir == 8'hC3);
    assign dst_dn  = (ir == 8'hC3);

    //interrupts are checked once per instruction, CLI SEI PLP act one instruction late
    logic        int_take;
    logic [15:0] int_vec;
    assign int_take = nmi_pend | ((irq_tiq | irq1 | irq2) & ~(i_delay ? i_prev : p.i));
    assign int_vec  = nmi_pend ? V_NMI : irq_tiq ? V_TIMER : irq1 ? V_IRQ1 : V_IRQ2;

    //alu
    alu_op_t    alu_op;
    logic [7:0] alu_a, alu_b, alu_y;
    logic       alu_c, alu_v;

    always_comb begin
        unique case (d_op)
            OP_ADC:                 alu_op = ALU_ADC;
            OP_SBC:                 alu_op = ALU_SBC;
            OP_AND:                 alu_op = ALU_AND;
            OP_ORA:                 alu_op = ALU_ORA;
            OP_EOR:                 alu_op = ALU_EOR;
            OP_CMP, OP_CPX, OP_CPY: alu_op = ALU_CMP;
            OP_ASL:                 alu_op = ALU_ASL;
            OP_LSR:                 alu_op = ALU_LSR;
            OP_ROL:                 alu_op = ALU_ROL;
            OP_ROR:                 alu_op = ALU_ROR;
            OP_INC, OP_INX, OP_INY: alu_op = ALU_INC;
            OP_DEC, OP_DEX, OP_DEY: alu_op = ALU_DEC;
            default:                alu_op = ALU_PASS;
        endcase
        alu_a = (state == S_TREAD || d_kind == K_RMW)     ? din :
                (d_op inside {OP_CPX, OP_INX, OP_DEX})    ? x   :
                (d_op inside {OP_CPY, OP_INY, OP_DEY})    ? y   : a;
        alu_b = (state == S_TREAD) ? mdr : din;
    end

    huc6280_alu u_alu (.op(alu_op), .a(alu_a), .b(alu_b), .c_in(p.c), .dec(p.d), .y(alu_y), .c_out(alu_c), .v_out(alu_v));

    //bus outputs for each state
    logic [7:0] st_data, push_data;

    always_comb begin
        unique case (d_op)
            OP_STA:  st_data = a;
            OP_STX:  st_data = x;
            OP_STY:  st_data = y;
            default: st_data = 8'h00;                     //STZ
        endcase
        unique case (state)
            S_PUSH:         push_data = (d_op == OP_PHA) ? a : (d_op == OP_PHX) ? x : (d_op == OP_PHY) ? y : pack_p(1'b1);
            S_JSRH, S_INTH: push_data = pc[15:8];
            S_JSRL, S_INTL: push_data = pc[7:0];
            S_INTP:         push_data = pack_p(brk_flag);
            S_BLKPY:        push_data = y;
            S_BLKPA:        push_data = a;
            default:        push_data = x;               //S_BLKPX
        endcase

        {addr, rd, we, io_direct} = {pc, 3'b000};
        dout = mdr;
        unique case (state)
            S_FETCH, S_OP1, S_OP2, S_TSTI, S_BRK, S_BBREL, S_BLKOP:
                rd = 1'b1;
            S_PTRL, S_PTRH, S_READ:
                {addr, rd} = {ea, 1'b1};
            S_WRITE: begin
                {addr, we} = {ea, 1'b1};
                if (d_kind == K_STORE) dout = st_data;
            end
            S_TREAD:  {addr, rd} = {ZP, x, 1'b1};
            S_TWRITE: {addr, we} = {ZP, x, 1'b1};
            S_STW:    {addr, we, io_direct} = {14'b0, ir[5:4] != 2'b00, ir[5], 2'b11};   //ST0 $0000, ST1 $0002, ST2 $0003
            S_PUSH, S_JSRH, S_JSRL, S_INTH, S_INTL, S_INTP, S_BLKPY, S_BLKPA, S_BLKPX:
                {addr, we, dout} = {SP, s, 1'b1, push_data};
            S_PULL, S_RTIP, S_RTSL, S_RTSH, S_BLKLX, S_BLKLA, S_BLKLY:
                {addr, rd} = {SP, s_inc, 1'b1};                 //pulls read one above S
            S_VECL:  {addr, rd} = {vec, 1'b1};
            S_VECH:  {addr, rd} = {vec[15:1], 2'b11};
            S_BLKRD: {addr, rd} = {blk.src + 16'(blk_tai & blk_alt), 1'b1};
            S_BLKWR: {addr, we} = {blk.dst + 16'(blk_tia & blk_alt), 1'b1};
            default: ;                                          //S_IMPL, S_PAD, S_BLKWAIT
        endcase
    end

    //TAM and TMA, the operand byte picks the mapping registers
    assign mpr_sel   = din;
    assign mpr_wdata = a;
    assign mpr_we    = (state == S_OP1) && (d_kind == K_TAM);

    //N and Z from a result
    task automatic set_nz(input logic [7:0] v);
        p.n <= v[7];
        p.z <= (v == 8'h00);
    endtask

    //last real cycle: back to S_FETCH or wait in S_PAD, extra adds cycles, T always clears
    task automatic finish(input logic [2:0] extra);
        p.t   <= 1'b0;
        state <= (rem + 5'(extra) <= 5'd1) ? S_FETCH : S_PAD;
        rem   <= rem + 5'(extra) - 5'd1;
    endtask

    //conditional branch, a taken branch costs 2 more cycles
    task automatic branch(input logic taken, input logic [15:0] off);
        pc <= pc + 16'd1 + (taken ? off : 16'd0);
        finish(taken ? 3'd2 : 3'd0);
    endtask

    //read type instructions, m is the operand on the bus this cycle
    task automatic exec_read(input logic [7:0] m);
        if (t_mode) begin
            mdr   <= m;                                  //go read zp[X] instead of using A
            state <= S_TREAD;
        end else begin
            finish(dec_extra);
            unique case (d_op)
                OP_LDA:                 begin a <= m; set_nz(m); end
                OP_LDX:                 begin x <= m; set_nz(m); end
                OP_LDY:                 begin y <= m; set_nz(m); end
                OP_ADC, OP_SBC:         begin a <= alu_y; p.c <= alu_c; if (!p.d) p.v <= alu_v; set_nz(alu_y); end
                OP_AND, OP_ORA, OP_EOR: begin a <= alu_y; set_nz(alu_y); end
                OP_CMP, OP_CPX, OP_CPY: begin p.c <= alu_c; set_nz(alu_y); end
                OP_BIT: begin
                    p.z <= ((a & m) == 8'h00);
                    if (HUC_MODE || d_mode != AM_IMM) {p.n, p.v} <= m[7:6];   //65C02 BIT #imm keeps N and V
                end
                default: ;
            endcase
        end
    endtask

    always_ff @(posedge clk) begin
        nmi_q <= nmi;                                    //nmi is edge triggered
        if (nmi & ~nmi_q) nmi_pend <= 1'b1;

        if (reset) begin
            state <= S_VECL;                             //start by reading the reset vector
            vec   <= V_RESET;
            rem   <= 5'd2;
            {pc, ea, a, x, y, opl, mdr, imm_r} <= '0;
            s     <= 8'hFF;
            ir    <= 8'hEA;
            p     <= '{i: 1'b1, default: 1'b0};
            {brk_flag, nmi_q, nmi_pend, i_delay, speed_hi, blk_alt} <= '0;
            i_prev <= 1'b1;
            blk   <= '0;
            blk_i <= '0;
        end else if (ce) begin
            rem <= rem - 5'd1;                           //finish() and S_FETCH override this

            unique case (state)
                S_FETCH: begin
                    if (int_take) begin
                        //skip this opcode, PC still points at it so it runs after the interrupt
                        vec      <= int_vec;
                        brk_flag <= 1'b0;
                        i_delay  <= 1'b0;
                        if (nmi_pend) nmi_pend <= 1'b0;   //a new edge this clock still counts
                        rem      <= 5'd7;                //8 cycles total
                        state    <= S_INTH;
                    end else begin
                        ir      <= din;
                        pc      <= pc + 16'd1;
                        rem     <= 5'(d_cycles) - 5'd1;
                        i_prev  <= p.i;
                        i_delay <= din inside {8'h58, 8'h78, 8'h28};      //CLI SEI PLP
                        blk_i   <= '0;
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

                S_IMPL: begin
                    finish(3'd0);
                    unique case (d_op)
                        OP_ASL, OP_LSR, OP_ROL, OP_ROR: begin a <= alu_y; p.c <= alu_c; set_nz(alu_y); end
                        OP_INC, OP_DEC: begin a <= alu_y; set_nz(alu_y); end
                        OP_INX, OP_DEX: begin x <= alu_y; set_nz(alu_y); end
                        OP_INY, OP_DEY: begin y <= alu_y; set_nz(alu_y); end
                        OP_TAX: begin x <= a; set_nz(a); end
                        OP_TAY: begin y <= a; set_nz(a); end
                        OP_TXA: begin a <= x; set_nz(x); end
                        OP_TYA: begin a <= y; set_nz(y); end
                        OP_TSX: begin x <= s; set_nz(s); end
                        OP_TXS: s <= x;
                        OP_CLC: p.c <= 1'b0;
                        OP_SEC: p.c <= 1'b1;
                        OP_CLI: p.i <= 1'b0;
                        OP_SEI: p.i <= 1'b1;
                        OP_CLD: p.d <= 1'b0;
                        OP_SED: p.d <= 1'b1;
                        OP_CLV: p.v <= 1'b0;
                        OP_SXY: {x, y} <= {y, x};
                        OP_SAX: {a, x} <= {x, a};
                        OP_SAY: {a, y} <= {y, a};
                        OP_CLA: a <= 8'h00;
                        OP_CLX: x <= 8'h00;
                        OP_CLY: y <= 8'h00;
                        OP_CSL: speed_hi <= 1'b0;
                        OP_CSH: speed_hi <= 1'b1;
                        OP_SET: p.t <= HUC_MODE;                  //overrides the clear in finish()
                        default: ;                                //NOP and undefined opcodes
                    endcase
                end

                S_OP1: begin
                    opl <= din;
                    if (d_mode == AM_REL) begin
                        if (d_kind == K_BSR) state <= S_JSRH;     //PC stays on the offset byte
                        else                 branch(br_taken, rel_din);
                    end else begin
                        pc <= pc + 16'd1;
                        unique case (d_mode)
                            AM_IMM: unique case (d_kind)
                                K_READ:  exec_read(din);
                                K_ST:    begin mdr <= din; state <= S_STW; end
                                K_TMA:   begin a <= mpr_rdata; finish(3'd0); end
                                default: finish(3'd0);            //TAM writes in huc6280_mmu
                            endcase
                            AM_ZP, AM_ZPX, AM_ZPY: begin ea <= {ZP, din + zp_index}; state <= after_ea; end
                            AM_IZX, AM_IZY, AM_IZP: begin ea <= {ZP, din + zp_index}; state <= S_PTRL; end
                            default: state <= S_OP2;              //absolute modes
                        endcase
                    end
                end

                S_OP2: begin
                    unique case (d_kind)
                        K_JMP:   begin pc <= {din, opl}; finish(3'd0); end
                        K_JSR:   begin ea <= {din, opl}; state <= S_JSRH; end        //PC stays on the last byte
                        default: begin
                            pc    <= pc + 16'd1;
                            ea    <= {din, opl} + 16'(abs_index);
                            state <= (d_kind == K_JMPI) ? S_PTRL : after_ea;
                        end
                    endcase
                end

                S_TSTI: begin                                    //TST mask comes before the address
                    imm_r <= din;
                    pc    <= pc + 16'd1;
                    state <= S_OP1;
                end

                S_PTRL: begin
                    mdr   <= din;
                    ea    <= (d_kind == K_JMPI) ? ea + 16'd1 : {ea[15:8], ea[7:0] + 8'd1};   //zp pointers wrap
                    state <= S_PTRH;
                end

                S_PTRH: begin
                    if (d_kind == K_JMPI) begin
                        pc <= {din, mdr};
                        finish(3'd0);
                    end else begin
                        ea    <= {din, mdr} + ((d_mode == AM_IZY) ? 16'(y) : 16'h0000);
                        state <= after_ea;
                    end
                end

                S_READ: begin
                    unique case (d_kind)
                        K_READ: exec_read(din);
                        K_RMW: begin
                            state <= S_WRITE;
                            unique case (d_op)
                                OP_ASL, OP_LSR, OP_ROL, OP_ROR: begin mdr <= alu_y; p.c <= alu_c; set_nz(alu_y); end
                                OP_INC, OP_DEC: begin mdr <= alu_y; set_nz(alu_y); end
                                OP_TSB, OP_TRB: begin
                                    mdr <= tb_res;
                                    if (HUC_MODE) {p.n, p.v, p.z} <= {din[7:6], tb_res == 8'h00};
                                    else          p.z <= ((din & a) == 8'h00);
                                end
                                OP_RMB:  mdr <= din & ~bit_mask;
                                OP_SMB:  mdr <= din | bit_mask;
                                default: mdr <= din;
                            endcase
                        end
                        K_TST: begin
                            {p.n, p.v, p.z} <= {din[7:6], (din & imm_r) == 8'h00};
                            finish(3'd0);
                        end
                        K_BBX: begin mdr <= din; state <= S_BBREL; end
                        default: finish(3'd0);
                    endcase
                end

                S_WRITE, S_STW: finish(3'd0);

                //T mode, zero page [X] takes the place of A
                S_TREAD: begin
                    mdr <= alu_y;
                    set_nz(alu_y);
                    if (d_op == OP_ADC) begin
                        p.c <= alu_c;
                        if (!p.d) p.v <= alu_v;
                    end
                    state <= S_TWRITE;
                end

                S_TWRITE: finish(3'd3 + dec_extra);

                S_BBREL: branch((|(mdr & bit_mask)) == ir[7], rel_din);

                S_PUSH: begin s <= s - 8'd1; finish(3'd0); end

                S_PULL: begin
                    s <= s_inc;
                    finish(3'd0);
                    unique case (d_op)
                        OP_PLA:  begin a <= din; set_nz(din); end
                        OP_PLX:  begin x <= din; set_nz(din); end
                        OP_PLY:  begin y <= din; set_nz(din); end
                        default: p <= unpack_p(din);             //PLP, overrides the T clear
                    endcase
                end

                //JSR and BSR push the address of the last instruction byte
                S_JSRH: begin s <= s - 8'd1; state <= S_JSRL; end
                S_JSRL: begin
                    s  <= s - 8'd1;
                    pc <= (d_kind == K_JSR) ? ea : pc + 16'd1 + rel_opl;
                    finish(3'd0);
                end

                //RTI pulls the flags then shares the PC pulls with RTS
                S_RTIP: begin s <= s_inc; p <= unpack_p(din); state <= S_RTSL; end
                S_RTSL: begin s <= s_inc; mdr <= din; state <= S_RTSH; end
                S_RTSH: begin
                    s <= s_inc;
                    finish(3'd0);
                    if (d_kind == K_RTI) begin pc <= {din, mdr}; p.t <= p.t; end   //RTI keeps the T it pulled
                    else                       pc <= {din, mdr} + 16'd1;
                end

                //BRK and interrupts share the push and vector states
                S_BRK: begin
                    pc       <= pc + 16'd1;                      //BRK has a padding byte
                    vec      <= V_IRQ2;
                    brk_flag <= 1'b1;
                    state    <= S_INTH;
                end
                S_INTH: begin s <= s - 8'd1; state <= S_INTL; end
                S_INTL: begin s <= s - 8'd1; state <= S_INTP; end
                S_INTP: begin s <= s - 8'd1; {p.i, p.d, p.t} <= 3'b100; state <= S_VECL; end
                S_VECL: begin mdr <= din; state <= S_VECH; end
                S_VECH: begin pc <= {din, mdr}; finish(3'd0); end

                //block moves, 17 cycles plus 6 per byte
                S_BLKOP: begin
                    pc    <= pc + 16'd1;
                    blk   <= {din, blk[47:8]};                   //shift the 6 operand bytes in
                    blk_i <= blk_i + 3'd1;
                    if (blk_i == 3'd5) begin blk_alt <= 1'b0; state <= S_BLKPY; end
                end
                S_BLKPY: begin s <= s - 8'd1; state <= S_BLKPA; end
                S_BLKPA: begin s <= s - 8'd1; state <= S_BLKPX; end
                S_BLKPX: begin s <= s - 8'd1; state <= S_BLKRD; end
                S_BLKRD: begin mdr <= din; state <= S_BLKWR; end
                S_BLKWR: begin
                    blk.src <= blk.src + {{15{src_dn}}, src_up | src_dn};   //+1, -1 or stay
                    blk.dst <= blk.dst + {{15{dst_dn}}, dst_up | dst_dn};
                    blk.len <= blk.len - 16'd1;                  //a length of 0 moves 65536 bytes
                    blk_alt <= ~blk_alt;
                    blk_i   <= 3'd3;
                    state   <= S_BLKWAIT;
                end
                S_BLKWAIT: begin                                 //4 idle cycles per byte
                    blk_i <= blk_i - 3'd1;
                    if (blk_i == 3'd0) state <= (blk.len == 16'h0000) ? S_BLKLX : S_BLKRD;
                end
                S_BLKLX: begin s <= s_inc; x <= din; state <= S_BLKLA; end
                S_BLKLA: begin s <= s_inc; a <= din; state <= S_BLKLY; end
                S_BLKLY: begin
                    s     <= s_inc;
                    y     <= din;
                    p.t   <= 1'b0;
                    rem   <= 5'd4;                               //4 more idle cycles
                    state <= S_PAD;
                end

                S_PAD: if (rem <= 5'd1) state <= S_FETCH;

                default: state <= S_FETCH;
            endcase
        end
    end

    //status and debug
    assign sync = (state == S_FETCH);
    assign {dbg_pc, dbg_a, dbg_x, dbg_y, dbg_s, dbg_p, dbg_ir} = {pc, a, x, y, s, pack_p(1'b0), ir};

endmodule

