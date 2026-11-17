;------------------------------------------------------------------------------
; huc_test.s - self-checking test of the HuC6280-only features
;
; Runs in simulation (sim/tb_tg16_cpu_system.sv).  Each test writes its number
; to DBG_PORT0 first, so a failure shows which test it was.  At the end the ROM
; writes $AA (pass) or $EE (fail) to DBG_PORT1 and stops.
;
; Assemble with the cc65 tools (see build_roms.sh / build_roms.bat).
;------------------------------------------------------------------------------
        .setcpu "HuC6280"
        .include "tg16.inc"

; zero page variables (logical $2000-$20FF on this CPU)
ticks   = $F0                   ; timer interrupts seen
brk_cnt = $F1                   ; BRK / IRQ2 handler runs
brk_p   = $F2                   ; P pushed by BRK
tmp     = $F3

.macro  test    n
        lda     #n
        sta     DBG_PORT0
.endmacro

.macro  expect_a val            ; A must equal val
        cmp     #val
        beq     :+
        jmp     fail
:
.endmacro

.macro  expect_p mask, val      ; (P & mask) must equal val.  Destroys A.
        php
        pla
        and     #mask
        cmp     #val
        beq     :+
        jmp     fail
:
.endmacro

P_N = $80
P_V = $40
P_T = $20
P_D = $08
P_I = $04
P_Z = $02
P_C = $01

        .segment "CODE"

;------------------------------------------------------------------------------
reset:
        sei
        csh                     ; high speed (7.16 MHz)
        cld
        ldx     #$FF
        txs
        lda     #$FF
        tam     #$01            ; MPR0 = $FF : hardware page at $0000-$1FFF
        lda     #$F8
        tam     #$02            ; MPR1 = $F8 : work RAM at $2000-$3FFF
        stz     ticks
        stz     brk_cnt

;------------------------------------------------------------------------------
; 1: mapping registers, TAM / TMA
        test    1
        tma     #$02
        expect_a $F8
        tma     #$80            ; MPR7 is $00 after reset
        expect_a $00
        lda     #$F8
        tam     #$44            ; two registers at once: MPR2 and MPR6
        lda     #$5A
        sta     $2200
        lda     $4200           ; same RAM byte through MPR2
        expect_a $5A
        lda     $C200           ; and through MPR6
        expect_a $5A
        lda     #$A5
        sta     $C201
        lda     $2201
        expect_a $A5
        tma     #$40
        expect_a $F8

;------------------------------------------------------------------------------
; 2: zero page lives at $2000, the stack at $2100
        test    2
        lda     #$3C
        sta     $10
        lda     $2010
        expect_a $3C
        lda     #$77
        pha
        lda     $21FF
        expect_a $77
        pla
        expect_a $77
        ldx     #$05
        lda     #$42
        sta     $2015
        lda     $10,x
        expect_a $42
        lda     #$00            ; (zp) : pointer at $2030 -> $2200
        sta     $30
        lda     #$22
        sta     $31
        lda     ($30)
        expect_a $5A
        ldy     #$01
        lda     ($30),y
        expect_a $A5

;------------------------------------------------------------------------------
; 3: register swaps and clears
        test    3
        lda     #$11
        ldx     #$22
        ldy     #$33
        sxy                     ; X=$33 Y=$22
        cpx     #$33
        beq     :+
        jmp     fail
:       cpy     #$22
        beq     :+
        jmp     fail
:       sax                     ; A=$33 X=$11
        expect_a $33
        cpx     #$11
        beq     :+
        jmp     fail
:       say                     ; A=$22 Y=$33
        expect_a $22
        cpy     #$33
        beq     :+
        jmp     fail
:       lda     #$FF
        cla
        expect_a $00
        ldx     #$FF
        clx
        cpx     #$00
        beq     :+
        jmp     fail
:       ldy     #$FF
        cly
        cpy     #$00
        beq     :+
        jmp     fail
:

;------------------------------------------------------------------------------
; 4: TST #imm,addr : Z from (mem AND imm), N and V from mem bits 7 and 6
        test    4
        lda     #$C0
        sta     $20
        tst     #$40, $20
        expect_p P_N|P_V|P_Z, P_N|P_V
        tst     #$01, $20
        expect_p P_N|P_V|P_Z, P_N|P_V|P_Z
        lda     #$01
        sta     $2240
        tst     #$01, $2240
        expect_p P_N|P_V|P_Z, 0
        ldx     #$02
        lda     #$80
        sta     $22
        tst     #$80, $20,x
        expect_p P_N|P_V|P_Z, P_N
        lda     #$40
        sta     $2242
        tst     #$BF, $2240,x
        expect_p P_N|P_V|P_Z, P_V|P_Z

;------------------------------------------------------------------------------
; 5: BIT #imm also loads N and V on this CPU
        test    5
        lda     #$FF
        clv
        bit     #$C0
        expect_p P_N|P_V|P_Z, P_N|P_V
        lda     #$0F
        bit     #$30
        expect_p P_N|P_V|P_Z, P_Z

;------------------------------------------------------------------------------
; 6: TSB / TRB : N and V from the old memory value, Z from the result
        test    6
        lda     #$C1
        sta     $24
        lda     #$01
        trb     $24
        expect_p P_N|P_V|P_Z, P_N|P_V
        lda     $24
        expect_a $C0
        lda     #$01
        sta     $24
        trb     $24
        expect_p P_N|P_V|P_Z, P_Z
        lda     #$80
        sta     $2250
        lda     #$01
        tsb     $2250
        expect_p P_N|P_V|P_Z, P_N
        lda     $2250
        expect_a $81
        stz     $24
        lda     #$00
        tsb     $24
        expect_p P_N|P_V|P_Z, P_Z

;------------------------------------------------------------------------------
; 7: RMBn / SMBn / BBRn / BBSn
        test    7
        lda     #$FF
        sta     $26
        rmb3    $26
        rmb7    $26
        lda     $26
        expect_a $77
        smb7    $26
        lda     $26
        expect_a $F7
        bbr3    $26, :+
        jmp     fail
:       bbs7    $26, :+
        jmp     fail
:       bbs3    $26, t7_bad
        bbr7    $26, t7_bad
        bra     t7_ok
t7_bad: jmp     fail
t7_ok:

;------------------------------------------------------------------------------
; 8: BSR
        test    8
        lda     #$00
        bsr     t8_sub
        expect_a $C3
        bra     t8_done
t8_sub: lda     #$C3
        rts
t8_done:

;------------------------------------------------------------------------------
; 9: block transfers.  Source = 16 bytes $00..$0F at $2280.
        test    9
        ldx     #$0F
:       txa
        sta     $2280,x
        dex
        bpl     :-

        tsx
        stx     tmp             ; remember S
        lda     #$11
        ldx     #$22
        ldy     #$33

        tii     $2280, $2300, $0010     ; plain copy
        tdd     $228F, $232F, $0010     ; copy backwards -> $2320..$232F
        tin     $2280, $2340, $0010     ; destination fixed
        tia     $2280, $2350, $0010     ; destination alternates $2350/$2351
        tai     $2280, $2360, $0010     ; source alternates $2280/$2281

        expect_a $11                    ; A, X, Y are preserved
        cpx     #$22
        beq     :+
        jmp     fail
:       cpy     #$33
        beq     :+
        jmp     fail
:       tsx
        cpx     tmp                     ; and so is S
        beq     :+
        jmp     fail
:
        ldx     #$0F
t9_chk: txa
        cmp     $2300,x                 ; TII
        beq     :+
        jmp     fail
:       cmp     $2320,x                 ; TDD
        beq     :+
        jmp     fail
:       txa
        and     #$01
        cmp     $2360,x                 ; TAI: 00 01 00 01 ...
        beq     :+
        jmp     fail
:       dex
        bpl     t9_chk
        lda     $2340                   ; TIN: last byte written wins
        expect_a $0F
        lda     $2350                   ; TIA: even bytes -> $2350
        expect_a $0E
        lda     $2351                   ;      odd bytes  -> $2351
        expect_a $0F
        lda     $2310                   ; nothing written past the end
        expect_a $00

;------------------------------------------------------------------------------
; 10: SET / T flag : the next ADC, AND, ORA or EOR works on zero page [X]
        test    10
        ldx     #$40
        lda     #$12
        sta     $40
        lda     #$99
        clc
        set
        adc     #$34
        expect_a $99                    ; A is not touched
        lda     $40
        expect_a $46
        lda     #$99
        set
        and     #$0F
        lda     $40
        expect_a $06
        lda     #$99
        set
        ora     #$80
        lda     $40
        expect_a $86
        lda     #$99
        set
        eor     #$FF
        lda     $40
        expect_a $79
        lda     #$05                    ; memory operand instead of immediate
        sta     $41
        lda     #$99
        clc
        set
        adc     $41
        expect_a $99
        lda     $40
        expect_a $7E
        clc                             ; T is gone after one instruction
        lda     #$01
        adc     #$01
        expect_a $02
        expect_p P_T, 0

;------------------------------------------------------------------------------
; 11: decimal mode
        test    11
        sed
        clc
        lda     #$19
        adc     #$28
        expect_a $47
        sec
        lda     #$50
        sbc     #$25
        expect_a $25
        clc
        lda     #$99
        adc     #$01
        expect_a $00
        expect_p P_C, P_C
        cld

;------------------------------------------------------------------------------
; 12: BRK goes through the IRQ2 vector with B set, RTI skips the padding byte
        test    12
        brk
        .byte   $EA                     ; padding byte
        lda     brk_cnt
        expect_a $01
        lda     brk_p
        and     #$10                    ; B flag in the pushed P
        expect_a $10

;------------------------------------------------------------------------------
; 13: I/O port and joypad.  The testbench holds pad = %10100110.
        test    13
        lda     #$01                    ; SEL = 1, CLR = 0 : directions
        sta     IO_PORT
        lda     IO_PORT
        expect_a $B5                    ; $B0 = no CD, US region; $5 = NOT %1010
        lda     #$00                    ; SEL = 0 : buttons
        sta     IO_PORT
        lda     IO_PORT
        and     #$0F
        expect_a $09                    ; NOT %0110
        lda     #$02                    ; CLR = 1 : all lines low
        sta     IO_PORT
        lda     IO_PORT
        and     #$0F
        expect_a $00
        stz     IO_PORT

;------------------------------------------------------------------------------
; 14: interrupt mask register reads back
        test    14
        lda     #$05
        sta     IRQ_MASK
        lda     IRQ_MASK
        and     #$07
        expect_a $05

;------------------------------------------------------------------------------
; 15: timer and timer interrupt
        test    15
        lda     #$03                    ; mask IRQ1 and IRQ2, allow the timer
        sta     IRQ_MASK
        stz     TIMER_RELOAD            ; reload 0 : one interrupt every 1024 cycles
        lda     #$01
        sta     TIMER_CTRL
        cli
        ldx     #$00
        ldy     #$00
t15_wait:
        lda     ticks
        cmp     #$03
        bcs     t15_ok
        inx
        bne     t15_wait
        iny
        bne     t15_wait
        jmp     fail                    ; no interrupts arrived
t15_ok: sei
        stz     TIMER_CTRL
        sta     IRQ_STATUS              ; acknowledge anything left over
        lda     IRQ_STATUS
        and     #$04
        expect_a $00

;------------------------------------------------------------------------------
; 16: ST0 / ST1 / ST2 write to the video chip address ($FF:0000, 0002, 0003)
;     even when the hardware page is not mapped.  The testbench checks the bus.
        test    16
        lda     #$00
        tam     #$01                    ; unmap the hardware page from $0000
        st0     #$05
        st1     #$34
        st2     #$12
        lda     #$FF
        tam     #$01                    ; map it back

;------------------------------------------------------------------------------
; 17: speed switch (the testbench watches speed_hi)
        test    17
        csl
        nop
        csh

;------------------------------------------------------------------------------
pass:   lda     #$AA
        sta     DBG_PORT1
:       bra     :-

fail:   lda     #$EE
        sta     DBG_PORT1
:       bra     :-

;------------------------------------------------------------------------------
; interrupt handlers
timer_irq:
        pha
        sta     IRQ_STATUS              ; any write acknowledges the timer
        inc     ticks
        pla
        rti

brk_irq:
        pha
        phx
        inc     brk_cnt
        tsx
        lda     $2103,x                 ; P pushed by the BRK
        sta     brk_p
        plx
        pla
        rti

unused_irq:
        rti

        .segment "VECTORS"
        .word   brk_irq                 ; $FFF6  IRQ2 / BRK
        .word   unused_irq              ; $FFF8  IRQ1 (video)
        .word   timer_irq               ; $FFFA  timer
        .word   unused_irq              ; $FFFC  NMI
        .word   reset                   ; $FFFE  reset
