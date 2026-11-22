`timescale 1ns / 1ps

//huc6280 cpu
//cpu core of the huc6280, the tg16 processor
//it is a 65C02 with extra instructions
//block moves, ST0 ST1 ST2, TAM TMA, TST, BSR, register swaps and clears,
//CSL CSH for the speed and SET for the T flag
//
//this file is only the processor, registers, alu and the state machine
//the mapper, timer, interrupts and io port are in their own files
//and get wired together in huc6280.sv
//
//how it runs
//one state of the state machine is one bus cycle
//the state machine only moves when ce is 1 so ce sets the cpu speed
//every cycle the cpu puts out addr and rd, or we and dout
//for a read it takes din on the clock edge that ends the cycle
//every instruction takes the same number of cycles as the real chip
//the bus cycles happen first and then it waits in S_PAD until the count is used up
//rem is the number of cycles left
//
//HUC_MODE = 0 makes it a normal 65C02
//zero page at $0000, stack at $0100, no T flag
//that is only there so the 6502 and 65C02 test programs can run in simulation

module huc6280_cpu
    import huc6280_pkg::*;
#(
    parameter HUC_MODE = 1'b1            //1 is huc6280, 0 is plain 65C02
) (
    input  logic        clk,             //cpu clock
    input  logic        reset,           //reset, active high
    input  logic        ce,              //finish the bus cycle on this clock

    //bus, 16 bit logical address, the mapper changes it outside
    output logic [15:0] addr,            //address
    output logic        rd,              //read cycle
    output logic        we,              //write cycle
    output logic [7:0]  dout,            //write data
    input  logic [7:0]  din,             //read data
    output logic        io_direct,       //ST0 ST1 ST2, address is in bank $FF

    //mapping registers for TAM and TMA
    output logic        mpr_we,          //TAM writes A to the picked registers
    output logic [7:0]  mpr_sel,         //one bit per register
    output logic [7:0]  mpr_wdata,       //A
    input  logic [7:0]  mpr_rdata,       //register for TMA

    //interrupt requests, already masked
    input  logic        nmi,             //edge triggered
    input  logic        irq_tiq,         //timer
    input  logic        irq1,            //vdc
    input  logic        irq2,            //expansion and BRK

    //status and debug
    output logic        speed_hi,        //1 after CSH (7.16 MHz), 0 after CSL or reset (1.79 MHz)
    output logic        sync,            //opcode fetch cycle
    output logic [15:0] dbg_pc,
    output logic [7:0]  dbg_a,
    output logic [7:0]  dbg_x,
    output logic [7:0]  dbg_y,
    output logic [7:0]  dbg_s,
    output logic [7:0]  dbg_p,
    output logic [7:0]  dbg_ir
);

    //on the huc6280 the zero page is at $2000 and the stack is at $2100
    localparam logic [7:0] ZP_PAGE = HUC_MODE ? 8'h20 : 8'h00;
    localparam logic [7:0] SP_PAGE = HUC_MODE ? 8'h21 : 8'h01;

    //vectors, the 65C02 test mode uses the 6502 ones
    localparam logic [15:0] V_RESET = HUC_MODE ? VEC_RESET : 16'hFFFC;
    localparam logic [15:0] V_NMI   = HUC_MODE ? VEC_NMI   : 16'hFFFA;
    localparam logic [15:0] V_TIMER = HUC_MODE ? VEC_TIMER : 16'hFFFE;
    localparam logic [15:0] V_IRQ1  = HUC_MODE ? VEC_IRQ1  : 16'hFFFE;
    localparam logic [15:0] V_IRQ2  = HUC_MODE ? VEC_IRQ2  : 16'hFFFE;   //also BRK

    //states, one for each bus cycle
    typedef enum logic [5:0] {
        S_FETCH,    //read the opcode
        S_IMPL,     //run a register only instruction
        S_OP1,      //read operand byte 1
        S_OP2,      //read operand byte 2
        S_TSTI,     //TST, read the mask
        S_PTRL,     //read pointer low byte
        S_PTRH,     //read pointer high byte
        S_READ,     //read the memory operand
        S_WRITE,    //write the memory operand
        S_TREAD,    //T flag mode, read zero page [X]
        S_TWRITE,   //T flag mode, write zero page [X]
        S_STW,      //ST0 ST1 ST2, write to the vdc
        S_PUSH,     //push a register
        S_PULL,     //pull a register
        S_JSRH,     //JSR BSR, push pc high
        S_JSRL,     //JSR BSR, push pc low
        S_RTIP,     //RTI, pull the flags
        S_RTSL,     //RTS RTI, pull pc low
        S_RTSH,     //RTS RTI, pull pc high
        S_BRK,      //BRK, skip the extra byte
        S_INTH,     //interrupt, push pc high
        S_INTL,     //interrupt, push pc low
        S_INTP,     //interrupt, push the flags
        S_VECL,     //read vector low byte
        S_VECH,     //read vector high byte
        S_BBREL,    //BBR BBS, read the branch offset
        S_BLKOP,    //block move, read the 6 operand bytes
        S_BLKPY,    //block move, push Y
        S_BLKPA,    //block move, push A
        S_BLKPX,    //block move, push X
        S_BLKRD,    //block move, read a byte
        S_BLKWR,    //block move, write a byte
        S_BLKWAIT,  //block move, 4 idle cycles per byte
        S_BLKLX,    //block move, pull X
        S_BLKLA,    //block move, pull A
        S_BLKLY,    //block move, pull Y
        S_PAD       //wait until the cycle count is used up
    } state_t;

    state_t state;

    //registers the programmer sees
    logic [15:0] pc;                     //program counter
    logic [7:0]  a, x, y, s;             //accumulator, index registers, stack pointer
    logic        fn, fv, ft, fd, fi, fz, fc;     //flags N V T D I Z C, B only exists on the stack

    //inside registers
    logic [7:0]  ir;                     //opcode being run
    logic [7:0]  opl;                    //first operand byte
    logic [15:0] ea;                     //effective address
    logic [7:0]  mdr;                    //data holding register
    logic [7:0]  imm_r;                  //TST mask
    logic [4:0]  rem;                    //cycles left including this one

    logic [15:0] vec;                    //vector for the interrupt
    logic        brk_flag;               //B bit to push
    logic        nmi_q;                  //nmi last clock
    logic        nmi_pend;               //nmi waiting
    logic        i_prev;                 //I flag before the last instruction
    logic        i_delay;                //last instruction was CLI, SEI or PLP

    logic [15:0] blk_src, blk_dst, blk_len;     //block move source, destination, length
    logic [2:0]  blk_i;                  //operand byte number or idle counter
    logic        blk_alt;                //flips each byte for TIA and TAI

    //decode
    //in S_FETCH the opcode is still on din
    logic [7:0]  dec_ir;                 //opcode to decode
    kind_t       d_kind;
    op_t         d_op;
    amode_t      d_mode;
    logic [3:0]  d_cycles;

    always_comb begin
        if (state == S_FETCH)
            dec_ir = din;
        else
            dec_ir = ir;
    end

    huc6280_decode u_decode (
        .ir     (dec_ir),
        .kind   (d_kind),
        .op     (d_op),
        .mode   (d_mode),
        .cycles (d_cycles)
    );

    //T flag mode
    //ADC, AND, EOR, ORA use zero page [X] in place of A
    logic t_mode;
    assign t_mode = HUC_MODE && ft &&
                    (d_op == OP_ADC || d_op == OP_AND || d_op == OP_EOR || d_op == OP_ORA);

    //decimal ADC and SBC take one more cycle
    logic [2:0] dec_extra;
    always_comb begin
        if (fd && (d_op == OP_ADC || d_op == OP_SBC))
            dec_extra = 3'd1;
        else
            dec_extra = 3'd0;
    end

    //branches
    //opcode bits 7:6 pick the flag and bit 5 is the value it has to be
    logic br_flag;
    logic br_taken;
    always_comb begin
        if (ir[7:6] == 2'b00)
            br_flag = fn;
        else if (ir[7:6] == 2'b01)
            br_flag = fv;
        else if (ir[7:6] == 2'b10)
            br_flag = fc;
        else
            br_flag = fz;

        if (ir == 8'h80)
            br_taken = 1'b1;                 //BRA always goes
        else
            br_taken = (br_flag == ir[5]);
    end

    //branch offsets with the sign copied up
    logic [15:0] rel_din, rel_opl;
    assign rel_din = {{8{din[7]}}, din};
    assign rel_opl = {{8{opl[7]}}, opl};

    //BBR BBS RMB SMB, bit number is opcode bits 6:4
    logic [7:0] bit_mask;
    assign bit_mask = 8'h01 << ir[6:4];

    //index register for absolute addresses
    logic [7:0] abs_index;
    always_comb begin
        if (d_mode == AM_ABX)
            abs_index = x;
        else if (d_mode == AM_ABY)
            abs_index = y;
        else
            abs_index = 8'h00;
    end

    //where to go after the address is known
    state_t after_ea;
    always_comb begin
        if (d_kind == K_STORE)
            after_ea = S_WRITE;
        else
            after_ea = S_READ;
    end

    //block move type from the opcode
    logic blk_tii, blk_tdd, blk_tin, blk_tia, blk_tai;
    assign blk_tii = (ir == 8'h73);
    assign blk_tdd = (ir == 8'hC3);
    assign blk_tin = (ir == 8'hD3);
    assign blk_tia = (ir == 8'hE3);
    assign blk_tai = (ir == 8'hF3);

    //flags byte for the stack
    //PHP and BRK push B = 1, interrupts push B = 0
    //bit 5 is T on the huc6280 and always 1 on a 65C02
    logic [7:0] p_irq;                   //flags pushed by an interrupt
    logic [7:0] p_brk;                   //flags pushed by PHP and BRK
    always_comb begin
        if (HUC_MODE) begin
            p_irq = {fn, fv, ft,   1'b0, fd, fi, fz, fc};
            p_brk = {fn, fv, 1'b0, 1'b1, fd, fi, fz, fc};
        end
        else begin
            p_irq = {fn, fv, 1'b1, 1'b0, fd, fi, fz, fc};
            p_brk = {fn, fv, 1'b1, 1'b1, fd, fi, fz, fc};
        end
    end

    //interrupts, checked once per instruction in S_FETCH
    //CLI, SEI and PLP change I one instruction late like the real chip
    logic        i_eff;                  //I flag that counts right now
    logic        int_take;               //take an interrupt
    logic [15:0] int_vec;                //which vector

    always_comb begin
        if (i_delay)
            i_eff = i_prev;
        else
            i_eff = fi;
    end

    assign int_take = nmi_pend | ((irq_tiq | irq1 | irq2) & ~i_eff);

    always_comb begin
        if (nmi_pend)
            int_vec = V_NMI;
        else if (irq_tiq)
            int_vec = V_TIMER;
        else if (irq1)
            int_vec = V_IRQ1;
        else
            int_vec = V_IRQ2;
    end

    //alu
    alu_op_t    alu_op;
    logic [7:0] alu_a, alu_b, alu_y;
    logic       alu_c, alu_v;

    always_comb begin
        alu_a  = a;
        alu_b  = din;
        alu_op = ALU_PASS;

        //pick the function
        case (d_op)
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

        //pick the operands
        if (state == S_TREAD) begin
            alu_a = din;                     //zero page [X]
            alu_b = mdr;                     //the operand
        end
        else if (d_kind == K_RMW) begin
            alu_a = din;                     //memory for shifts and inc dec
        end
        else begin
            if (d_op == OP_CPX || d_op == OP_INX || d_op == OP_DEX)
                alu_a = x;
            else if (d_op == OP_CPY || d_op == OP_INY || d_op == OP_DEY)
                alu_a = y;
            else
                alu_a = a;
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

    //bus outputs for each state
    logic [7:0] s_inc;                   //stack pointer plus 1
    assign s_inc = s + 8'd1;

    always_comb begin
        addr      = pc;
        rd        = 1'b0;
        we        = 1'b0;
        dout      = mdr;
        io_direct = 1'b0;

        case (state)
            //reads at pc
            S_FETCH, S_OP1, S_OP2, S_TSTI, S_BRK, S_BBREL, S_BLKOP: begin
                addr = pc;
                rd   = 1'b1;
            end

            //reads at the effective address
            S_PTRL, S_PTRH, S_READ: begin
                addr = ea;
                rd   = 1'b1;
            end

            //write to the effective address
            S_WRITE: begin
                addr = ea;
                we   = 1'b1;
                if (d_kind == K_STORE) begin
                    if (d_op == OP_STA)
                        dout = a;
                    else if (d_op == OP_STX)
                        dout = x;
                    else if (d_op == OP_STY)
                        dout = y;
                    else
                        dout = 8'h00;        //STZ
                end
            end

            //T flag mode
            S_TREAD: begin
                addr = {ZP_PAGE, x};
                rd   = 1'b1;
            end

            S_TWRITE: begin
                addr = {ZP_PAGE, x};
                we   = 1'b1;
            end

            //ST0 goes to $0000, ST1 to $0002 and ST2 to $0003 of the io bank
            S_STW: begin
                addr      = {14'b0, (ir[5:4] != 2'b00), ir[5]};
                io_direct = 1'b1;
                we        = 1'b1;
            end

            //push
            S_PUSH: begin
                addr = {SP_PAGE, s};
                we   = 1'b1;
                if (d_op == OP_PHA)
                    dout = a;
                else if (d_op == OP_PHX)
                    dout = x;
                else if (d_op == OP_PHY)
                    dout = y;
                else
                    dout = p_brk;            //PHP
            end

            S_JSRH, S_INTH: begin
                addr = {SP_PAGE, s};
                we   = 1'b1;
                dout = pc[15:8];             //pc high
            end

            S_JSRL, S_INTL: begin
                addr = {SP_PAGE, s};
                we   = 1'b1;
                dout = pc[7:0];              //pc low
            end

            S_INTP: begin
                addr = {SP_PAGE, s};
                we   = 1'b1;
                if (brk_flag)
                    dout = p_brk;
                else
                    dout = p_irq;
            end

            S_BLKPY: begin
                addr = {SP_PAGE, s};
                we   = 1'b1;
                dout = y;
            end

            S_BLKPA: begin
                addr = {SP_PAGE, s};
                we   = 1'b1;
                dout = a;
            end

            S_BLKPX: begin
                addr = {SP_PAGE, s};
                we   = 1'b1;
                dout = x;
            end

            //pulls read one above the stack pointer
            S_PULL, S_RTIP, S_RTSL, S_RTSH, S_BLKLX, S_BLKLA, S_BLKLY: begin
                addr = {SP_PAGE, s_inc};
                rd   = 1'b1;
            end

            //vector
            S_VECL: begin
                addr = vec;
                rd   = 1'b1;
            end

            S_VECH: begin
                addr = {vec[15:1], 1'b1};
                rd   = 1'b1;
            end

            //block move read, TAI flips between src and src + 1
            S_BLKRD: begin
                addr = blk_src + {15'b0, (blk_tai & blk_alt)};
                rd   = 1'b1;
            end

            //block move write, TIA flips between dst and dst + 1
            S_BLKWR: begin
                addr = blk_dst + {15'b0, (blk_tia & blk_alt)};
                we   = 1'b1;
            end

            default: ;                       //S_IMPL, S_PAD, S_BLKWAIT do not use the bus
        endcase
    end

    //TAM and TMA, the operand byte on din picks the registers
    assign mpr_sel   = din;
    assign mpr_wdata = a;
    assign mpr_we    = (state == S_OP1) && (d_kind == K_TAM);

    //state machine
    //when an instruction is on its last real cycle it clears T and goes to
    //S_FETCH, or to S_PAD if it still has cycles left
    //extra cycles get added to rem for taken branches, decimal mode and T mode
    always_ff @(posedge clk) begin
        //nmi is edge triggered, remember a rising edge until it is taken
        nmi_q <= nmi;
        if (nmi & ~nmi_q)
            nmi_pend <= 1'b1;

        if (reset) begin
            state    <= S_VECL;              //start by loading pc from the reset vector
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
            fi       <= 1'b1;                //interrupts off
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
            speed_hi <= 1'b0;                //starts in slow mode
            blk_src  <= 16'h0000;
            blk_dst  <= 16'h0000;
            blk_len  <= 16'h0000;
            blk_i    <= 3'd0;
            blk_alt  <= 1'b0;
        end
        else if (ce) begin
            rem <= rem - 5'd1;               //one cycle used, states below can change this

            case (state)

                //opcode fetch
                S_FETCH: begin
                    if (int_take) begin
                        //take the interrupt and skip this opcode
                        //pc still points at it so it runs after the interrupt
                        vec      <= int_vec;
                        brk_flag <= 1'b0;
                        i_delay  <= 1'b0;
                        if (nmi_pend)
                            nmi_pend <= 1'b0;
                        rem      <= 5'd7;            //8 cycles total
                        state    <= S_INTH;
                    end
                    else begin
                        ir      <= din;              //save the opcode
                        pc      <= pc + 16'd1;
                        rem     <= {1'b0, d_cycles} - 5'd1;
                        i_prev  <= fi;
                        i_delay <= (din == 8'h58) || (din == 8'h78) || (din == 8'h28);   //CLI SEI PLP
                        blk_i   <= 3'd0;

                        //first state of the instruction
                        case (d_kind)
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

                //register only instructions
                S_IMPL: begin
                    //last cycle
                    ft  <= 1'b0;
                    rem <= rem - 5'd1;
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;

                    case (d_op)
                        //shifts on A
                        OP_ASL, OP_LSR, OP_ROL, OP_ROR: begin
                            a  <= alu_y;
                            fc <= alu_c;
                            fn <= alu_y[7];
                            fz <= (alu_y == 8'h00);
                        end
                        //inc and dec
                        OP_INC, OP_DEC: begin
                            a  <= alu_y;
                            fn <= alu_y[7];
                            fz <= (alu_y == 8'h00);
                        end
                        OP_INX, OP_DEX: begin
                            x  <= alu_y;
                            fn <= alu_y[7];
                            fz <= (alu_y == 8'h00);
                        end
                        OP_INY, OP_DEY: begin
                            y  <= alu_y;
                            fn <= alu_y[7];
                            fz <= (alu_y == 8'h00);
                        end

                        //transfers
                        OP_TAX: begin
                            x  <= a;
                            fn <= a[7];
                            fz <= (a == 8'h00);
                        end
                        OP_TAY: begin
                            y  <= a;
                            fn <= a[7];
                            fz <= (a == 8'h00);
                        end
                        OP_TXA: begin
                            a  <= x;
                            fn <= x[7];
                            fz <= (x == 8'h00);
                        end
                        OP_TYA: begin
                            a  <= y;
                            fn <= y[7];
                            fz <= (y == 8'h00);
                        end
                        OP_TSX: begin
                            x  <= s;
                            fn <= s[7];
                            fz <= (s == 8'h00);
                        end
                        OP_TXS: s <= x;

                        //flags
                        OP_CLC: fc <= 1'b0;
                        OP_SEC: fc <= 1'b1;
                        OP_CLI: fi <= 1'b0;
                        OP_SEI: fi <= 1'b1;
                        OP_CLD: fd <= 1'b0;
                        OP_SED: fd <= 1'b1;
                        OP_CLV: fv <= 1'b0;

                        //swaps and clears
                        OP_SXY: begin
                            x <= y;
                            y <= x;
                        end
                        OP_SAX: begin
                            a <= x;
                            x <= a;
                        end
                        OP_SAY: begin
                            a <= y;
                            y <= a;
                        end
                        OP_CLA: a <= 8'h00;
                        OP_CLX: x <= 8'h00;
                        OP_CLY: y <= 8'h00;

                        //speed and T flag
                        OP_CSL: speed_hi <= 1'b0;
                        OP_CSH: speed_hi <= 1'b1;
                        OP_SET: ft <= HUC_MODE;      //comes after the clear above so it wins

                        default: ;                   //NOP
                    endcase
                end

                //first operand byte
                S_OP1: begin
                    opl <= din;
                    case (d_mode)
                        //immediate
                        AM_IMM: begin
                            pc <= pc + 16'd1;
                            case (d_kind)
                                K_READ: begin
                                    if (t_mode) begin
                                        //T mode, keep the operand and go read zero page [X]
                                        mdr   <= din;
                                        state <= S_TREAD;
                                    end
                                    else begin
                                        //last cycle, plus 1 for decimal mode
                                        ft  <= 1'b0;
                                        rem <= rem + {2'b0, dec_extra} - 5'd1;
                                        if ((rem + {2'b0, dec_extra}) <= 5'd1)
                                            state <= S_FETCH;
                                        else
                                            state <= S_PAD;

                                        case (d_op)
                                            OP_LDA: begin
                                                a  <= din;
                                                fn <= din[7];
                                                fz <= (din == 8'h00);
                                            end
                                            OP_LDX: begin
                                                x  <= din;
                                                fn <= din[7];
                                                fz <= (din == 8'h00);
                                            end
                                            OP_LDY: begin
                                                y  <= din;
                                                fn <= din[7];
                                                fz <= (din == 8'h00);
                                            end
                                            OP_ADC, OP_SBC: begin
                                                a  <= alu_y;
                                                fc <= alu_c;
                                                if (!fd)
                                                    fv <= alu_v;     //V stays the same in decimal mode
                                                fn <= alu_y[7];
                                                fz <= (alu_y == 8'h00);
                                            end
                                            OP_AND, OP_ORA, OP_EOR: begin
                                                a  <= alu_y;
                                                fn <= alu_y[7];
                                                fz <= (alu_y == 8'h00);
                                            end
                                            OP_CMP, OP_CPX, OP_CPY: begin
                                                fc <= alu_c;
                                                fn <= alu_y[7];
                                                fz <= (alu_y == 8'h00);
                                            end
                                            OP_BIT: begin
                                                fz <= ((a & din) == 8'h00);
                                                //a 65C02 leaves N and V alone for BIT #imm, the huc6280 does not
                                                if (HUC_MODE || d_mode != AM_IMM) begin
                                                    fn <= din[7];
                                                    fv <= din[6];
                                                end
                                            end
                                            default: ;
                                        endcase
                                    end
                                end

                                K_ST: begin
                                    mdr   <= din;            //value for the vdc
                                    state <= S_STW;
                                end

                                K_TAM: begin
                                    //the write happens in huc6280_mmu
                                    ft  <= 1'b0;
                                    rem <= rem - 5'd1;
                                    if (rem <= 5'd1)
                                        state <= S_FETCH;
                                    else
                                        state <= S_PAD;
                                end

                                K_TMA: begin
                                    a   <= mpr_rdata;
                                    ft  <= 1'b0;
                                    rem <= rem - 5'd1;
                                    if (rem <= 5'd1)
                                        state <= S_FETCH;
                                    else
                                        state <= S_PAD;
                                end

                                default: begin
                                    ft  <= 1'b0;
                                    rem <= rem - 5'd1;
                                    if (rem <= 5'd1)
                                        state <= S_FETCH;
                                    else
                                        state <= S_PAD;
                                end
                            endcase
                        end

                        //branch offset
                        AM_REL: begin
                            if (d_kind == K_BSR) begin
                                state <= S_JSRH;             //pc stays on the offset byte
                            end
                            else if (br_taken) begin
                                pc  <= pc + 16'd1 + rel_din; //jump
                                //last cycle, plus 2 for a taken branch
                                ft  <= 1'b0;
                                rem <= rem + 5'd2 - 5'd1;
                                if ((rem + 5'd2) <= 5'd1)
                                    state <= S_FETCH;
                                else
                                    state <= S_PAD;
                            end
                            else begin
                                pc  <= pc + 16'd1;           //not taken
                                ft  <= 1'b0;
                                rem <= rem - 5'd1;
                                if (rem <= 5'd1)
                                    state <= S_FETCH;
                                else
                                    state <= S_PAD;
                            end
                        end

                        //zero page
                        AM_ZP: begin
                            pc    <= pc + 16'd1;
                            ea    <= {ZP_PAGE, din};
                            state <= after_ea;
                        end
                        AM_ZPX: begin
                            pc    <= pc + 16'd1;
                            ea    <= {ZP_PAGE, din + x};     //wraps inside the zero page
                            state <= after_ea;
                        end
                        AM_ZPY: begin
                            pc    <= pc + 16'd1;
                            ea    <= {ZP_PAGE, din + y};
                            state <= after_ea;
                        end

                        //pointers in the zero page
                        AM_IZX: begin
                            pc    <= pc + 16'd1;
                            ea    <= {ZP_PAGE, din + x};
                            state <= S_PTRL;
                        end
                        AM_IZY, AM_IZP: begin
                            pc    <= pc + 16'd1;
                            ea    <= {ZP_PAGE, din};
                            state <= S_PTRL;
                        end

                        //absolute, need the second byte
                        default: begin
                            pc    <= pc + 16'd1;
                            state <= S_OP2;
                        end
                    endcase
                end

                //second operand byte, high byte of an absolute address
                S_OP2: begin
                    case (d_kind)
                        K_JMP: begin
                            pc  <= {din, opl};
                            ft  <= 1'b0;
                            rem <= rem - 5'd1;
                            if (rem <= 5'd1)
                                state <= S_FETCH;
                            else
                                state <= S_PAD;
                        end
                        K_JSR: begin
                            ea    <= {din, opl};             //pc stays on the last operand byte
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

                //TST, the mask comes first then a normal address
                S_TSTI: begin
                    imm_r <= din;
                    pc    <= pc + 16'd1;
                    state <= S_OP1;
                end

                //pointer low byte
                S_PTRL: begin
                    mdr <= din;
                    if (d_kind == K_JMPI)
                        ea <= ea + 16'd1;
                    else
                        ea <= {ea[15:8], ea[7:0] + 8'd1};    //stays in the zero page
                    state <= S_PTRH;
                end

                //pointer high byte
                S_PTRH: begin
                    if (d_kind == K_JMPI) begin
                        pc  <= {din, mdr};
                        ft  <= 1'b0;
                        rem <= rem - 5'd1;
                        if (rem <= 5'd1)
                            state <= S_FETCH;
                        else
                            state <= S_PAD;
                    end
                    else begin
                        if (d_mode == AM_IZY)
                            ea <= {din, mdr} + {8'h00, y};   //(zp),Y adds Y
                        else
                            ea <= {din, mdr};
                        state <= after_ea;
                    end
                end

                //memory operand is on din
                S_READ: begin
                    case (d_kind)
                        K_READ: begin
                            if (t_mode) begin
                                mdr   <= din;
                                state <= S_TREAD;
                            end
                            else begin
                                ft  <= 1'b0;
                                rem <= rem + {2'b0, dec_extra} - 5'd1;
                                if ((rem + {2'b0, dec_extra}) <= 5'd1)
                                    state <= S_FETCH;
                                else
                                    state <= S_PAD;

                                case (d_op)
                                    OP_LDA: begin
                                        a  <= din;
                                        fn <= din[7];
                                        fz <= (din == 8'h00);
                                    end
                                    OP_LDX: begin
                                        x  <= din;
                                        fn <= din[7];
                                        fz <= (din == 8'h00);
                                    end
                                    OP_LDY: begin
                                        y  <= din;
                                        fn <= din[7];
                                        fz <= (din == 8'h00);
                                    end
                                    OP_ADC, OP_SBC: begin
                                        a  <= alu_y;
                                        fc <= alu_c;
                                        if (!fd)
                                            fv <= alu_v;
                                        fn <= alu_y[7];
                                        fz <= (alu_y == 8'h00);
                                    end
                                    OP_AND, OP_ORA, OP_EOR: begin
                                        a  <= alu_y;
                                        fn <= alu_y[7];
                                        fz <= (alu_y == 8'h00);
                                    end
                                    OP_CMP, OP_CPX, OP_CPY: begin
                                        fc <= alu_c;
                                        fn <= alu_y[7];
                                        fz <= (alu_y == 8'h00);
                                    end
                                    OP_BIT: begin
                                        fz <= ((a & din) == 8'h00);
                                        if (HUC_MODE || d_mode != AM_IMM) begin
                                            fn <= din[7];
                                            fv <= din[6];
                                        end
                                    end
                                    default: ;
                                endcase
                            end
                        end

                        //read modify write, the new value goes to mdr and S_WRITE writes it
                        K_RMW: begin
                            state <= S_WRITE;
                            case (d_op)
                                OP_ASL, OP_LSR, OP_ROL, OP_ROR: begin
                                    mdr <= alu_y;
                                    fc  <= alu_c;
                                    fn  <= alu_y[7];
                                    fz  <= (alu_y == 8'h00);
                                end
                                OP_INC, OP_DEC: begin
                                    mdr <= alu_y;
                                    fn  <= alu_y[7];
                                    fz  <= (alu_y == 8'h00);
                                end
                                OP_TSB: begin
                                    mdr <= din | a;          //set the bits of A
                                    if (HUC_MODE) begin
                                        fn <= din[7];
                                        fv <= din[6];
                                        fz <= ((din | a) == 8'h00);
                                    end
                                    else begin
                                        fz <= ((din & a) == 8'h00);
                                    end
                                end
                                OP_TRB: begin
                                    mdr <= din & ~a;         //clear the bits of A
                                    if (HUC_MODE) begin
                                        fn <= din[7];
                                        fv <= din[6];
                                        fz <= ((din & ~a) == 8'h00);
                                    end
                                    else begin
                                        fz <= ((din & a) == 8'h00);
                                    end
                                end
                                OP_RMB: mdr <= din & ~bit_mask;  //clear one bit
                                OP_SMB: mdr <= din | bit_mask;   //set one bit
                                default: mdr <= din;
                            endcase
                        end

                        //TST
                        K_TST: begin
                            fn  <= din[7];
                            fv  <= din[6];
                            fz  <= ((din & imm_r) == 8'h00);
                            ft  <= 1'b0;
                            rem <= rem - 5'd1;
                            if (rem <= 5'd1)
                                state <= S_FETCH;
                            else
                                state <= S_PAD;
                        end

                        //BBR BBS, keep the byte and read the offset
                        K_BBX: begin
                            mdr   <= din;
                            state <= S_BBREL;
                        end

                        default: begin
                            ft  <= 1'b0;
                            rem <= rem - 5'd1;
                            if (rem <= 5'd1)
                                state <= S_FETCH;
                            else
                                state <= S_PAD;
                        end
                    endcase
                end

                //write done
                S_WRITE: begin
                    ft  <= 1'b0;
                    rem <= rem - 5'd1;
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;
                end

                //T mode, zero page [X] in place of A
                S_TREAD: begin
                    mdr <= alu_y;
                    fn  <= alu_y[7];
                    fz  <= (alu_y == 8'h00);
                    if (d_op == OP_ADC) begin
                        fc <= alu_c;
                        if (!fd)
                            fv <= alu_v;
                    end
                    state <= S_TWRITE;
                end

                //T mode write done, plus 3 cycles and 1 more in decimal mode
                S_TWRITE: begin
                    ft  <= 1'b0;
                    rem <= rem + {2'b0, (3'd3 + dec_extra)} - 5'd1;
                    if ((rem + {2'b0, (3'd3 + dec_extra)}) <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;
                end

                //ST0 ST1 ST2 write done
                S_STW: begin
                    ft  <= 1'b0;
                    rem <= rem - 5'd1;
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;
                end

                //BBR BBS, branch if the bit matches
                S_BBREL: begin
                    if (((mdr & bit_mask) != 8'h00) == ir[7]) begin
                        pc  <= pc + 16'd1 + rel_din;
                        ft  <= 1'b0;
                        rem <= rem + 5'd2 - 5'd1;
                        if ((rem + 5'd2) <= 5'd1)
                            state <= S_FETCH;
                        else
                            state <= S_PAD;
                    end
                    else begin
                        pc  <= pc + 16'd1;
                        ft  <= 1'b0;
                        rem <= rem - 5'd1;
                        if (rem <= 5'd1)
                            state <= S_FETCH;
                        else
                            state <= S_PAD;
                    end
                end

                //push
                S_PUSH: begin
                    s   <= s - 8'd1;
                    ft  <= 1'b0;
                    rem <= rem - 5'd1;
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;
                end

                //pull
                S_PULL: begin
                    s   <= s_inc;
                    ft  <= 1'b0;
                    rem <= rem - 5'd1;
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;

                    case (d_op)
                        OP_PLA: begin
                            a  <= din;
                            fn <= din[7];
                            fz <= (din == 8'h00);
                        end
                        OP_PLX: begin
                            x  <= din;
                            fn <= din[7];
                            fz <= (din == 8'h00);
                        end
                        OP_PLY: begin
                            y  <= din;
                            fn <= din[7];
                            fz <= (din == 8'h00);
                        end
                        default: begin
                            //PLP
                            fn <= din[7];
                            fv <= din[6];
                            ft <= HUC_MODE & din[5]; //comes after the clear so it wins
                            fd <= din[3];
                            fi <= din[2];
                            fz <= din[1];
                            fc <= din[0];
                        end
                    endcase
                end

                //JSR and BSR push the address of the last byte of the instruction
                S_JSRH: begin
                    s     <= s - 8'd1;
                    state <= S_JSRL;
                end

                S_JSRL: begin
                    s <= s - 8'd1;
                    if (d_kind == K_JSR)
                        pc <= ea;                        //JSR
                    else
                        pc <= pc + 16'd1 + rel_opl;      //BSR
                    ft  <= 1'b0;
                    rem <= rem - 5'd1;
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;
                end

                //RTI pulls the flags first then does the same as RTS
                S_RTIP: begin
                    s     <= s_inc;
                    fn    <= din[7];
                    fv    <= din[6];
                    ft    <= HUC_MODE & din[5];
                    fd    <= din[3];
                    fi    <= din[2];
                    fz    <= din[1];
                    fc    <= din[0];
                    state <= S_RTSL;
                end

                S_RTSL: begin
                    s     <= s_inc;
                    mdr   <= din;                        //pc low
                    state <= S_RTSH;
                end

                S_RTSH: begin
                    s   <= s_inc;
                    ft  <= 1'b0;
                    rem <= rem - 5'd1;
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;
                    if (d_kind == K_RTI) begin
                        pc <= {din, mdr};
                        ft <= ft;                        //RTI keeps the T flag it pulled
                    end
                    else begin
                        pc <= {din, mdr} + 16'd1;        //RTS goes one past
                    end
                end

                //BRK uses the same push and vector states as interrupts
                S_BRK: begin
                    pc       <= pc + 16'd1;              //BRK has an extra byte
                    vec      <= V_IRQ2;
                    brk_flag <= 1'b1;
                    state    <= S_INTH;
                end

                S_INTH: begin
                    s     <= s - 8'd1;
                    state <= S_INTL;
                end

                S_INTL: begin
                    s     <= s - 8'd1;
                    state <= S_INTP;
                end

                S_INTP: begin
                    s     <= s - 8'd1;
                    fi    <= 1'b1;                       //interrupts off
                    fd    <= 1'b0;
                    ft    <= 1'b0;
                    state <= S_VECL;
                end

                S_VECL: begin
                    mdr   <= din;                        //vector low
                    state <= S_VECH;
                end

                S_VECH: begin
                    pc  <= {din, mdr};                   //jump to the vector
                    ft  <= 1'b0;
                    rem <= rem - 5'd1;
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                    else
                        state <= S_PAD;
                end

                //block moves
                //opcode, source, destination, length, low byte first
                //17 cycles to start and end plus 6 cycles per byte
                S_BLKOP: begin
                    pc    <= pc + 16'd1;
                    blk_i <= blk_i + 3'd1;
                    if (blk_i == 3'd0)
                        blk_src[7:0] <= din;
                    else if (blk_i == 3'd1)
                        blk_src[15:8] <= din;
                    else if (blk_i == 3'd2)
                        blk_dst[7:0] <= din;
                    else if (blk_i == 3'd3)
                        blk_dst[15:8] <= din;
                    else if (blk_i == 3'd4)
                        blk_len[7:0] <= din;
                    else begin
                        blk_len[15:8] <= din;            //last operand byte
                        blk_alt       <= 1'b0;
                        state         <= S_BLKPY;
                    end
                end

                //save Y, A, X on the stack
                S_BLKPY: begin
                    s     <= s - 8'd1;
                    state <= S_BLKPA;
                end

                S_BLKPA: begin
                    s     <= s - 8'd1;
                    state <= S_BLKPX;
                end

                S_BLKPX: begin
                    s     <= s - 8'd1;
                    state <= S_BLKRD;
                end

                //read a byte
                S_BLKRD: begin
                    mdr   <= din;
                    state <= S_BLKWR;
                end

                //write the byte and move the addresses
                //TII src up dst up, TDD src down dst down, TIN src up dst stays
                //TIA src up dst flips, TAI src flips dst up
                S_BLKWR: begin
                    if (blk_tii | blk_tin | blk_tia)
                        blk_src <= blk_src + 16'd1;
                    if (blk_tdd)
                        blk_src <= blk_src - 16'd1;
                    if (blk_tii | blk_tai)
                        blk_dst <= blk_dst + 16'd1;
                    if (blk_tdd)
                        blk_dst <= blk_dst - 16'd1;
                    blk_alt <= ~blk_alt;
                    blk_len <= blk_len - 16'd1;          //a length of 0 moves 65536 bytes
                    blk_i   <= 3'd3;
                    state   <= S_BLKWAIT;
                end

                //4 idle cycles per byte
                S_BLKWAIT: begin
                    blk_i <= blk_i - 3'd1;
                    if (blk_i == 3'd0) begin
                        if (blk_len == 16'h0000)
                            state <= S_BLKLX;            //all bytes moved
                        else
                            state <= S_BLKRD;            //next byte
                    end
                end

                //get X, A, Y back
                S_BLKLX: begin
                    s     <= s_inc;
                    x     <= din;
                    state <= S_BLKLA;
                end

                S_BLKLA: begin
                    s     <= s_inc;
                    a     <= din;
                    state <= S_BLKLY;
                end

                S_BLKLY: begin
                    s     <= s_inc;
                    y     <= din;
                    ft    <= 1'b0;
                    rem   <= 5'd4;                       //4 more idle cycles
                    state <= S_PAD;
                end

                //wait out the rest of the instruction
                S_PAD: begin
                    if (rem <= 5'd1)
                        state <= S_FETCH;
                end

                default: state <= S_FETCH;
            endcase
        end
    end

    //status and debug outputs
    assign sync   = (state == S_FETCH);
    assign dbg_pc = pc;
    assign dbg_a  = a;
    assign dbg_x  = x;
    assign dbg_y  = y;
    assign dbg_s  = s;
    assign dbg_p  = p_irq;
    assign dbg_ir = ir;

endmodule
