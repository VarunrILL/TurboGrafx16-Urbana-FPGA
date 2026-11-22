; tg16.inc - hardware addresses with the hardware page ($FF) mapped at $0000

TIMER_RELOAD    = $0C00         ; write: reload value, read: counter
TIMER_CTRL      = $0C01         ; bit 0 = enable
IO_PORT         = $1000         ; write: bit0 SEL, bit1 CLR.  read: joypad nibble
IRQ_MASK        = $1402         ; bit0 IRQ2, bit1 IRQ1, bit2 timer (1 = disabled)
IRQ_STATUS      = $1403         ; read: pending, write: acknowledge timer

DBG_PORT0       = $1FF0         ; debug port, see rtl/board/tg16_cpu_system.sv
DBG_PORT1       = $1FF1

VCE_CTRL        = $0400
VCE_ADDR_LO     = $0402
VCE_ADDR_HI     = $0403
VCE_DATA_LO     = $0404
VCE_DATA_HI     = $0405

; the vdc sits in page 0, so write a:VDC_LO in code or ca65 makes it a
; zero page access, and zero page on the HuC6280 is ram at $2000
VDC_AR          = $0000         ; write: register number, read: status
VDC_LO          = $0002         ; low byte of the selected register
VDC_HI          = $0003         ; high byte, writing it does the action

; psg, registers 2 to 7 act on the channel picked in PSG_CH
PSG_CH          = $0800         ; channel select 0 to 5
PSG_MAIN        = $0801         ; main volume, left in 7:4, right in 3:0
PSG_FLO         = $0802         ; period low 8 bits
PSG_FHI         = $0803         ; period high 4 bits
PSG_CTRL        = $0804         ; bit7 on, bit6 dda, 4:0 volume
PSG_BAL         = $0805         ; channel volume, left in 7:4, right in 3:0
PSG_WAVE        = $0806         ; waveform sample, or the dda value
PSG_NOISE       = $0807         ; channels 4 and 5: bit7 on, 4:0 rate
PSG_LFOF        = $0808         ; lfo speed
PSG_LFOC        = $0809         ; lfo mode
