; sample07_timer_overflow.asm
; Runs the 16-bit timer past a full 0xFFFF -> 0x0000 wrap and checks the sticky
; overflow flag (status bit 1), then clears the flag with control bit 2.
;
; The nested loop retires ~72,000 instructions (140 x 515), i.e. more than
; 65,536 clocks, so the counter wraps exactly once.
;
; Expected: R4 = 0x03 (enable + overflow flag), R6 = 0x01 (flag cleared,
; still enabled), R7 = 0x00 (timer paused).

        LDI  R1, 3
        OUT  0x31, R1      ; enable + clear count
        LDI  R2, 1
        LDI  R5, 140       ; outer loop count
OUTER:  LDI  R3, 0         ; inner counter: 256 iterations
INNER:  SUB  R3, R3, R2
        BNE  INNER
        SUB  R5, R5, R2
        BNE  OUTER
        IN   R4, 0x31      ; status -> 0x03
        LDI  R1, 5         ; enable + clr_ovf (bit 2)
        OUT  0x31, R1
        IN   R6, 0x31      ; status -> 0x01
        LDI  R1, 0
        OUT  0x31, R1      ; pause
        IN   R7, 0x31      ; status -> 0x00
        OUT  0x02, R4
        HLT
