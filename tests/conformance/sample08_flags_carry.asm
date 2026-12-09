; sample08_flags_carry.asm
; Regression for the ADD carry / overflow flags and the C/V branches.
; (An earlier dsd8_cpu.v computed carry with an 8-bit comparison, so ADD never
; set C; this program fails against that version.)
;
; R7 accumulates a bit per check that behaved correctly; expected R7 = 0x3F.

        LDI  R7, 0
        LDI  R1, 200
        LDI  R2, 100
        ADD  R3, R1, R2     ; 300 -> 0x2C, C=1, V=0
        BCC  FAIL1
        LDI  R4, 1
        OR   R7, R7, R4     ; bit0: carry set on unsigned overflow
FAIL1:  LDI  R1, 100
        LDI  R2, 27
        ADD  R3, R1, R2     ; 127, C=0, V=0
        BCS  FAIL2
        LDI  R4, 2
        OR   R7, R7, R4     ; bit1: no carry when no wrap
FAIL2:  LDI  R1, 100
        LDI  R2, 100
        ADD  R3, R1, R2     ; 200: signed overflow, V=1, N=1
        BVC  FAIL3
        LDI  R4, 4
        OR   R7, R7, R4     ; bit2: V set on signed overflow
FAIL3:  LDI  R1, 5
        LDI  R2, 5
        SUB  R3, R1, R2     ; 0, C=1 (no borrow), Z=1
        BNE  FAIL4
        BCC  FAIL4
        LDI  R4, 8
        OR   R7, R7, R4     ; bit3: SUB sets Z and C
FAIL4:  LDI  R1, 3
        LDI  R2, 5
        SUB  R3, R1, R2     ; -2 = 0xFE, C=0 (borrow), N=1
        BCS  FAIL5
        BPL  FAIL5
        LDI  R4, 16
        OR   R7, R7, R4     ; bit4: borrow clears C, N set
FAIL5:  LDI  R1, 0x80
        SHL  R3, R1         ; 0, carry out of bit 7 -> C=1, Z=1
        BCC  FAIL6
        BNE  FAIL6
        LDI  R4, 32
        OR   R7, R7, R4     ; bit5: SHL carry out
FAIL6:  OUT  0x02, R7
        HLT
