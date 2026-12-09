; sample06_timer16.asm
; 16-bit timer demo (ports 0x30 = low byte, 0x31 = ctrl/status, 0x32 = high byte).
; Clears + enables the timer, spins ~512 instructions so the count passes 0x0100
; (proving the high byte works), then reads the pair low-then-high (the low-byte
; read snapshots the high byte), pauses the timer and reads status.
;
; Timing note: the golden simulator counts one timer tick per retired
; instruction, so this program avoids SLOW_ECHO (port 0x40), which would stall
; the RTL for extra clocks and legitimately skew the count.
;
; Register use:
;   R1 control value   R2 constant 1   R3 spin counter
;   R4 count low byte  R5 count high byte (must be >= 1)   R6 status

        LDI  R1, 3         ; bit0 enable + bit1 clear
        OUT  0x31, R1      ; start counting from 0x0000
        LDI  R2, 1
        LDI  R3, 0         ; 0 - 1 wraps to 255 -> 256 loop iterations
SPIN:   SUB  R3, R3, R2
        BNE  SPIN
        IN   R4, 0x30      ; low byte (latches the high byte)
        IN   R5, 0x32      ; coherent high byte
        LDI  R1, 0
        OUT  0x31, R1      ; pause
        IN   R6, 0x31      ; status: enable=0, overflow=0 -> 0x00
        OUT  0x02, R5      ; show high byte on the LEDs
        HLT
