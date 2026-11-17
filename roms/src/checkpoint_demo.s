;------------------------------------------------------------------------------
; checkpoint_demo.s - program for the mid-checkpoint demo on the Urbana board
;
; What it does, forever:
;   * reads the joypad the way a real game does (SEL / CLR on the I/O port)
;   * writes the 8 button bits to DBG_PORT0   (shown on the hex display)
;   * counts timer interrupts and writes the count to DBG_PORT1
;
; So one glance at the board shows: the CPU runs code from ROM, the mapper,
; RAM, stack, timer interrupt and I/O port work, and USB keys reach the CPU.
;
; Button byte:  bit0 I  bit1 II  bit2 SELECT  bit3 RUN
;               bit4 UP bit5 RIGHT bit6 DOWN  bit7 LEFT     (1 = pressed)
;------------------------------------------------------------------------------
        .setcpu "HuC6280"
        .include "tg16.inc"

ticks   = $00                   ; zero page (logical $2000)
slow    = $01
pad     = $02

        .segment "CODE"

reset:
        sei
        csh                     ; 7.16 MHz
        cld
        ldx     #$FF
        txs
        lda     #$FF
        tam     #$01            ; MPR0 = $FF : hardware page at $0000
        lda     #$F8
        tam     #$02            ; MPR1 = $F8 : RAM at $2000 (zero page + stack)
        stz     ticks
        stz     slow
        stz     pad

        lda     #$03            ; allow only the timer interrupt
        sta     IRQ_MASK
        lda     #$7F            ; longest period: 128 * 1024 cycles = 18.3 ms
        sta     TIMER_RELOAD
        lda     #$01
        sta     TIMER_CTRL
        cli

main:
        jsr     read_pad
        sta     pad
        sta     DBG_PORT0
        lda     ticks
        sta     DBG_PORT1
        bra     main

;------------------------------------------------------------------------------
; read_pad: returns the 8 buttons in A, 1 = pressed
read_pad:
        lda     #$01            ; SEL = 1, CLR = 0
        sta     IO_PORT
        lda     #$03            ; pulse CLR
        sta     IO_PORT
        lda     #$01
        sta     IO_PORT
        pha                     ; short delay, as games do
        pla
        nop
        lda     IO_PORT         ; LEFT DOWN RIGHT UP (active low)
        asl     a
        asl     a
        asl     a
        asl     a
        sta     pad
        lda     #$00            ; SEL = 0
        sta     IO_PORT
        pha
        pla
        nop
        lda     IO_PORT         ; RUN SELECT II I (active low)
        and     #$0F
        ora     pad
        eor     #$FF            ; make 1 = pressed
        rts

;------------------------------------------------------------------------------
; timer interrupt: about 54.6 per second.  ticks goes up once every 8 of them
; so the number on the display is slow enough to read (about 7 per second).
timer_irq:
        pha
        sta     IRQ_STATUS      ; acknowledge
        inc     slow
        lda     slow
        and     #$07
        bne     :+
        inc     ticks
:       pla
        rti

other_irq:
        rti

        .segment "VECTORS"
        .word   other_irq       ; $FFF6  IRQ2 / BRK
        .word   other_irq       ; $FFF8  IRQ1 (video)
        .word   timer_irq       ; $FFFA  timer
        .word   other_irq       ; $FFFC  NMI
        .word   reset           ; $FFFE  reset
