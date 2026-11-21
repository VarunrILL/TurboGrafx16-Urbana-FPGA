; vdc_test.s
; tiles and sprites through the vdc
;
; palette entry n = color n, so the frame buffer holds the vdc index itself
; 16 solid tiles at vram $1000 (tile $100 + n is color n)
; bat 32 x 32: tile ($100 + ((x + y) and 15)), palette (y and 15)
; sprite 0: 16 x 16 color 7 block with a clear edge, at screen (120, 112)
; sprites 1 to 7: same block on screen line 200, sliding right
;
; d-pad scrolls the background, with SELECT held it moves sprite 0
; button I held turns the background off
; button II held splits the screen at line 120 (rcr irq), lower part moved 64 dots
;
; DBG_PORT0 = frame count, DBG_PORT1 = last vdc status

        .setcpu "HuC6280"
        .include "tg16.inc"

frame   = $00
pad     = $01
bxr_lo  = $02
bxr_hi  = $03
byr_lo  = $04
byr_hi  = $05
s0x_lo  = $06
s0x_hi  = $07
s0y_lo  = $08
s0y_hi  = $09
tmp     = $0A
tmp2    = $0B
status  = $0C
row     = $0D
col     = $0E
p0      = $10
p1      = $11
p2      = $12
p3      = $13
slide   = $14

SAT     = $7F00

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

        stz     DBG_PORT0
        stz     DBG_PORT1
        stz     frame
        stz     bxr_lo
        stz     bxr_hi
        stz     byr_lo
        stz     byr_hi
        stz     slide
        lda     #<(32 + 120)
        sta     s0x_lo
        lda     #>(32 + 120)
        sta     s0x_hi
        lda     #<(64 + 112)
        sta     s0y_lo
        lda     #>(64 + 112)
        sta     s0y_hi

        stz     VCE_CTRL        ; 5.37 MHz dot clock
        jsr     load_palette

        ; display off while loading
        st0     #$05
        st1     #$00
        st2     #$00

        ; timing for 256 x 240, the usual game values
        st0     #$0A
        st1     #$02
        st2     #$02
        st0     #$0B
        st1     #$1F
        st2     #$04
        st0     #$0C
        st1     #$02
        st2     #$0F
        st0     #$0D
        st1     #$EF
        st2     #$00
        st0     #$0E
        st1     #$04
        st2     #$00

        ; 32 x 32 bat, no scroll
        st0     #$09
        st1     #$00
        st2     #$00
        st0     #$07
        st1     #$00
        st2     #$00
        st0     #$08
        st1     #$00
        st2     #$00

        jsr     load_tiles
        jsr     load_bat
        jsr     load_sprite
        jsr     clear_sat

        ; sat at $7F00, copied every vblank
        st0     #$13
        st1     #<SAT
        st2     #>SAT
        st0     #$0F
        st1     #$10
        st2     #$00

        ; background, sprites, vblank irq
        st0     #$05
        st1     #$C8
        st2     #$00

        lda     #$05            ; only irq1 on
        sta     IRQ_MASK
        cli

main:
        bra     main

; color = entry number
load_palette:
        stz     VCE_ADDR_LO
        stz     VCE_ADDR_HI
        stz     tmp
        ldy     #$00
@loop:
        sty     VCE_DATA_LO
        lda     tmp
        sta     VCE_DATA_HI
        iny
        bne     @loop
        inc     tmp
        lda     tmp
        cmp     #$02
        bne     @loop
        rts

; mawr = A (low) X (high), then select vwr
set_mawr:
        st0     #$00
        sta     a:VDC_LO
        stx     a:VDC_HI
        st0     #$02
        rts

; 16 solid tiles, tile n is color n
load_tiles:
        lda     #$00
        ldx     #$10
        jsr     set_mawr
        ldx     #$00
@tile:
        txa
        and     #$01
        jsr     solid
        sta     p0
        txa
        and     #$02
        jsr     solid
        sta     p1
        txa
        and     #$04
        jsr     solid
        sta     p2
        txa
        and     #$08
        jsr     solid
        sta     p3
        ldy     #$08
@lo:
        lda     p0
        sta     a:VDC_LO
        lda     p1
        sta     a:VDC_HI
        dey
        bne     @lo
        ldy     #$08
@hi:
        lda     p2
        sta     a:VDC_LO
        lda     p3
        sta     a:VDC_HI
        dey
        bne     @hi
        inx
        cpx     #$10
        bne     @tile
        rts

; A = 0 gives 0, anything else gives $FF
solid:
        beq     @zero
        lda     #$FF
@zero:
        rts

; bat word: low = (x + y) and 15, high = ((y and 15) << 4) or 1
load_bat:
        lda     #$00
        ldx     #$00
        jsr     set_mawr
        stz     row
@row:
        lda     row
        and     #$0F
        asl     a
        asl     a
        asl     a
        asl     a
        ora     #$01
        sta     tmp2
        stz     col
@col:
        lda     col
        clc
        adc     row
        and     #$0F
        sta     a:VDC_LO
        lda     tmp2
        sta     a:VDC_HI
        inc     col
        lda     col
        cmp     #32
        bne     @col
        inc     row
        lda     row
        cmp     #32
        bne     @row
        rts

; sprite cell at $2000 (pattern $80), color 7 inside a clear 1 dot edge
load_sprite:
        lda     #$00
        ldx     #$20
        jsr     set_mawr
        ldx     #$03
@plane:
        stz     a:VDC_LO
        stz     a:VDC_HI
        ldy     #14
@row:
        lda     #$FE
        sta     a:VDC_LO
        lda     #$7F
        sta     a:VDC_HI
        dey
        bne     @row
        stz     a:VDC_LO
        stz     a:VDC_HI
        dex
        bne     @plane
        ldy     #16
@p3:
        stz     a:VDC_LO
        stz     a:VDC_HI
        dey
        bne     @p3
        rts

clear_sat:
        lda     #<SAT
        ldx     #>SAT
        jsr     set_mawr
        ldx     #$00
@loop:
        stz     a:VDC_LO
        stz     a:VDC_HI
        inx
        bne     @loop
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
        sta     tmp2
        lda     #$00
        sta     IO_PORT
        pha
        pla
        nop
        lda     IO_PORT         ; run select II I
        and     #$0F
        ora     tmp2
        eor     #$FF
        rts

irq1:
        pha
        phx
        phy
        lda     a:VDC_AR          ; status, reading it clears the irq
        sta     status

        ; rcr: lower part of the screen moved 64 dots
        and     #$04
        beq     @no_rcr
        st0     #$07
        lda     bxr_lo
        clc
        adc     #64
        sta     a:VDC_LO
        lda     bxr_hi
        adc     #$00
        sta     a:VDC_HI
@no_rcr:
        lda     status
        and     #$20
        bne     @vblank
        jmp     @done

@vblank:
        lda     status
        sta     DBG_PORT1
        inc     frame
        lda     frame
        sta     DBG_PORT0

        jsr     read_pad
        sta     pad
        and     #$04            ; select
        bne     @move_sprite

        lda     pad
        and     #$20            ; right
        beq     @not_right
        inc     bxr_lo
        bne     @not_right
        inc     bxr_hi
@not_right:
        lda     pad
        and     #$80            ; left
        beq     @not_left
        lda     bxr_lo
        bne     @left_lo
        dec     bxr_hi
@left_lo:
        dec     bxr_lo
@not_left:
        lda     pad
        and     #$40            ; down
        beq     @not_down
        inc     byr_lo
        bne     @not_down
        inc     byr_hi
@not_down:
        lda     pad
        and     #$10            ; up
        beq     @scroll_done
        lda     byr_lo
        bne     @up_lo
        dec     byr_hi
@up_lo:
        dec     byr_lo
@scroll_done:
        bra     @regs

@move_sprite:
        lda     pad
        and     #$20
        beq     @s_not_right
        inc     s0x_lo
@s_not_right:
        lda     pad
        and     #$80
        beq     @s_not_left
        dec     s0x_lo
@s_not_left:
        lda     pad
        and     #$40
        beq     @s_not_down
        inc     s0y_lo
@s_not_down:
        lda     pad
        and     #$10
        beq     @regs
        dec     s0y_lo

@regs:
        ; scroll
        st0     #$07
        lda     bxr_lo
        sta     a:VDC_LO
        lda     bxr_hi
        and     #$03
        sta     a:VDC_HI
        st0     #$08
        lda     byr_lo
        sta     a:VDC_LO
        lda     byr_hi
        and     #$01
        sta     a:VDC_HI

        ; cr: I held = background off, II held = rcr irq on
        lda     #$C8
        sta     tmp
        lda     pad
        and     #$01
        beq     @bg_on
        lda     tmp
        and     #$7F
        sta     tmp
@bg_on:
        lda     pad
        and     #$02
        beq     @no_split
        lda     tmp
        ora     #$04
        sta     tmp
        st0     #$06
        st1     #$B8            ; $40 + 120
        st2     #$00
@no_split:
        st0     #$05
        lda     tmp
        sta     a:VDC_LO
        st2     #$00

        ; sat: sprite 0, then sprites 1 to 7 on line 200
        lda     #<SAT
        ldx     #>SAT
        jsr     set_mawr
        lda     s0y_lo
        sta     a:VDC_LO
        lda     s0y_hi
        sta     a:VDC_HI
        lda     s0x_lo
        sta     a:VDC_LO
        lda     s0x_hi
        sta     a:VDC_HI
        st1     #$00            ; pattern $80
        st2     #$01
        st1     #$80            ; palette 0, in front
        st2     #$00

        inc     slide
        ldx     #$01
@sprites:
        st1     #<(64 + 200)
        st2     #>(64 + 200)
        txa
        asl     a
        asl     a
        asl     a
        asl     a
        asl     a
        clc
        adc     slide
        sta     a:VDC_LO
        st2     #$00
        st1     #$00
        st2     #$01
        txa
        ora     #$80
        sta     a:VDC_LO
        st2     #$00
        inx
        cpx     #$08
        bne     @sprites

@done:
        ply
        plx
        pla
        rti

no_irq:
        rti

        .segment "VECTORS"
        .word   no_irq          ; irq2 / brk
        .word   irq1            ; irq1
        .word   no_irq          ; timer
        .word   no_irq          ; nmi
        .word   reset
