# Bug log

Required by Section 8.5 (R24) and worth marks under Verification
quality. Log every bug as you find it -- do not reconstruct this from
memory at the end of the semester. Keep the "found by" field honest;
the whole point is the pattern it reveals (bugs found by unit tests
cost minutes, bugs found at integration cost days).

| # | Date | Module | Symptom | Found by | Root cause | Time to fix | PR |
|---|------|--------|---------|----------|------------|--------------|----|
| 1 | | dsd8_cpu | ADD never set the carry flag (carry computed as `(a + b) > 8'hff` on 8-bit operands, always false) | inspection while lint-checking (CMPCONST warning); regression sample08_flags_carry added | 8-bit expression width: sum must be formed in 9 bits | minutes | |
| 2 | | io_bus / timer | Ports 0x30/0x31 decoded to 0x00 by io_bus; timer unreachable from firmware; golden sim never advanced the timer | review against spec page ("16-bit timer: in progress") | timer never instantiated; sim had no tick | -- | |

<!-- Add one row per bug. "Found by" must be one of the four categories
     above -- this is what your verification report's closure argument
     and the class-wide end-of-semester comparison depend on. -->
