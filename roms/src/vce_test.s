; vce_test.s
; loads all 512 palette entries with color = entry number, reads them back,
; then inverts the palette while button I is held
;
; DBG_PORT0 = $EE while checking, then the number of mismatches (00 = pass)
; DBG_PORT1 = joypad byte

        .setcpu "HuC6280"
        .include "tg16.inc"

invert  = $00                   ; $00 normal, $FF inverted
tmp_hi  = $01
tmp_lo  = $02
expect  = $03
errors  = $04
pad     = $05

        .segment "CODE"

reset:
        sei
        csh
        cld
        ldx     #$FF
        txs
        lda     #$FF
        tam     #$01            ; hardware page at $0000
        lda     #$F8
        tam     #$02            ; ram at $2000

        lda     #$EE
        sta     DBG_PORT0
        stz     VCE_CTRL        ; 5.37 MHz dot clock

        stz     invert
        jsr     load_palette
        jsr     check_palette
        lda     errors
        sta     DBG_PORT0

main:
        jsr     read_pad
        sta     pad
        sta     DBG_PORT1
        lda     pad
        and     #$01            ; button I
        beq     @released
        lda     #$FF
        bra     @set
@released:
        lda     #$00
@set:
        cmp     invert
        beq     main
        sta     invert
        jsr     load_palette
        bra     main

; color = entry number xor invert
load_palette:
        stz     VCE_ADDR_LO
        stz     VCE_ADDR_HI
        stz     tmp_hi
        ldy     #$00
@loop:
        tya
        eor     invert
        sta     VCE_DATA_LO
        lda     tmp_hi
        eor     invert
        and     #$01
        sta     VCE_DATA_HI     ; address goes up by one
        iny
        bne     @loop
        inc     tmp_hi
        lda     tmp_hi
        cmp     #$02
        bne     @loop
        rts

; counts mismatches in errors, stops counting at $FF
check_palette:
        stz     errors
        stz     VCE_ADDR_LO
        stz     VCE_ADDR_HI
        stz     tmp_hi
        ldy     #$00
@loop:
        lda     VCE_DATA_LO
        sta     tmp_lo
        tya
        cmp     tmp_lo
        beq     @lo_ok
        jsr     add_error
@lo_ok:
        lda     tmp_hi
        ora     #$FE            ; upper 7 bits read back as 1
        sta     expect
        lda     VCE_DATA_HI     ; address goes up by one
        cmp     expect
        beq     @hi_ok
        jsr     add_error
@hi_ok:
        iny
        bne     @loop
        inc     tmp_hi
        lda     tmp_hi
        cmp     #$02
        bne     @loop
        rts

add_error:
        inc     errors
        bne     @done
        dec     errors
@done:
        rts

; returns the 8 buttons in A, 1 = pressed
read_pad:
        lda     #$01
        sta     IO_PORT
        lda     #$03
        sta     IO_PORT
        lda     #$01
        sta     IO_PORT
        pha
        pla
        nop
        lda     IO_PORT         ; left down right up
        asl     a
        asl     a
        asl     a
        asl     a
        sta     pad
        lda     #$00
        sta     IO_PORT
        pha
        pla
        nop
        lda     IO_PORT         ; run select II I
        and     #$0F
        ora     pad
        eor     #$FF
        rts

no_irq:
        rti

        .segment "VECTORS"
        .word   no_irq          ; irq2 / brk
        .word   no_irq          ; irq1
        .word   no_irq          ; timer
        .word   no_irq          ; nmi
        .word   reset
