# DSD-8 Processor

**A time-aware and fault-recoverable 8-bit Harvard processor in Verilog: a 16-bit programmable timer and a watchdog counter on the I/O bus**

Digital System Design · course project · Sukkur IBA University · Team **Bit Builders**: **Shiffa Munir (A)**, **Aliza Fazal (B)**, **Noshaba Parveen (C)**

**The project at a glance.** *How to read it:* the processor sits at the top; the I/O bus below it is the only path to the two peripherals we added; the left branch is the timer (counts up, measures time) and the right branch is the watchdog (counts down, detects a hung program and can reset the CPU).

![DSD-8 system overview](doc/img/system-overview.png)

> Example: a program writes `OUT 0x44, R0` to start the timer and `OUT 0x53, R3` (R3 = 0xA5) to kick the watchdog. Both are ordinary `OUT` instructions. The instruction set was not changed.

| Check | Command | Result (run on Icarus Verilog 12.0, Verilator 5.020) |
|---|---|---|
| Unit testbenches | `make test` | **12 / 12 pass** |
| Conformance programs (5 supplied + 1 new regression) | `make conformance` | **6 / 6 pass**, after the two fixes in [Section 10](#10-reported-bugs-and-how-they-were-resolved) |
| Conformance programs exactly as first shipped | `make conformance` | 0 / 5 (runner could not compile `timer16.v`, bug #2) |
| Lint (Verilator `-Wall`) | `make lint` | **29 warnings, 0 latch or width errors** (style warnings only, see [Section 16](#16-known-limitations-and-open-items)) |
| Average CPI over the 6 programs | measured from the RTL | **1.02** (one instruction per clock edge) |
| Official instructor T01–T40 suite | not in our files | pending |

Every number marked "measured" in this README was produced by running the scripts in this repository. Items we could not measure or that are still pending are listed in Section 16.

---

## Contents

1. [Team and delegation of tasks](#1-team-and-delegation-of-tasks)
2. [Project implementation Gantt chart](#2-project-implementation-gantt-chart)
3. [Tools used](#3-tools-used)
4. [Introduction](#4-introduction)
5. [System design requirements and architecture](#5-system-design-requirements-and-architecture)
6. [Introduction to our additional part: 16-bit Timer and Watchdog Counter](#6-introduction-to-our-additional-part-16-bit-timer-and-watchdog-counter)
7. [Process of development](#7-process-of-development)
8. [Module-by-module implementation and gradual integration](#8-module-by-module-implementation-and-gradual-integration)
9. [Timing diagrams: how instructions and peripherals execute](#9-timing-diagrams-how-instructions-and-peripherals-execute)
10. [Reported bugs and how they were resolved](#10-reported-bugs-and-how-they-were-resolved)
11. [Testbench design strategy](#11-testbench-design-strategy)
12. [Performance on our testbenches](#12-performance-on-our-testbenches)
13. [Performance on testbenches written by others](#13-performance-on-testbenches-written-by-others)
14. [CPI, bottlenecks and possible design improvements](#14-cpi-bottlenecks-and-possible-design-improvements)
15. [Key takeaways, development cycle, challenges and lessons learned](#15-key-takeaways-development-cycle-challenges-and-lessons-learned)
16. [Known limitations and open items](#16-known-limitations-and-open-items)
17. [References](#17-references)
18. [How to run everything](#18-how-to-run-everything)
19. [Video](#19-video)
20. [Repository layout](#20-repository-layout)

---

## 1. Team and delegation of tasks

**Figure 1.1 – Who owns what.** *How to read it:* one row per member; the first column is the set of frozen spec modules the member owns and is examined on, the second is what that member did for our additional part, the third is verification and documents.

| Member | Spec modules (RTL + testbench) | Additional part (timer and watchdog) | Verification and documents |
|---|---|---|---|
| **A · Shiffa Munir** | `prog_counter`, `instr_memory`, `instr_decoder` | `timer16.v` (16-bit timer, prescaler, snapshot read, overflow flag) and `tb_timer16.v`; `examples/timer_demo.asm` | unit testbenches for her three spec modules; `tb_timer16.v`; the timer part of this report |
| **B · Aliza Fazal** | `register_file`, `alu`, `flags_reg` | `watchdog_timer.v` (down-counter, key 0xA5, sticky expiry, reset request) and `tb_watchdog_timer.v` | unit testbenches for her three spec modules; `sample04_watchdog_normal` and `sample05_watchdog_hang`; the watchdog part of this report |
| **C · Noshaba Parveen** | `data_memory`, `control_unit`, `io_bus` | `io_bus` port decode for 0x44–0x48 and 0x50–0x55, `dsd8_top` watchdog reset path and LED 7 wiring | unit testbenches for her three spec modules; system testbenches `tb_timer16_system.v` and `tb_dsd8_top_watchdog.v`; `Makefile`, `scripts/lint.sh`, CI and pre-push hook; `scripts/run_conformance.py` fixes |

> The A/B/C split of the eleven frozen modules follows the course specification (§4.2). The split of the additional part follows the module each member's spec modules touch most closely (C owns `io_bus`, so C owns the port decode and the top-level wiring) and matches the Gantt chart in Section 2.

**Working agreement** (from [`CONTRIBUTING.md`](CONTRIBUTING.md), `.github/CODEOWNERS` and the pre-push hook):

- One branch per module or feature, then a pull request into `main`.
- A pull request touching a member's module needs that member's approval (CODEOWNERS).
- `./scripts/install_hooks.sh` installs a pre-push hook that runs `make lint && make test`.
- Every bug is logged with an honest *found by* ([`doc/bug_log_template.md`](doc/bug_log_template.md)).

---

## 2. Project implementation Gantt chart

**Figure 2.1 – Implementation schedule by course week, following the milestone weeks of the specification (M1 end of W11 … M6 in W16).** *How to read it:* one row per task, one column per week, read left to right; the sections show the owner. The extension ran in parallel from M3. Bars show course weeks, not calendar dates.

```mermaid
gantt
title DSD-8 implementation by course week
dateFormat X
axisFormat ""
section A - Shiffa
prog_counter, instr_memory, instr_decoder + unit TBs :a1, 0, 2w
Core fetching, trace format (M3)                     :a2, 1209600, 1w
Timer16 RTL + tb_timer16 + timer demo                :a3, 1814400, 2w
section B - Aliza
register_file, alu, flags_reg + unit TBs             :b1, 0, 2w
Watchdog timer RTL + testbench + watchdog samples    :b2, 1814400, 2w
section C - Noshaba
data_memory, control_unit, io_bus + unit TBs         :c1, 0, 3w
I/O decode 0x44-0x48 / 0x50-0x55, top wiring, system TBs :c2, 1814400, 2w
section Whole team
M1 ownership, control table, repo + CI               :m1, 0, 1w
M2 ALU, regfile, decoder with TBs                    :m2, 604800, 1w
M3 core integrated, bring-up                         :m3, 1209600, 1w
M4 programs passing, bug log                         :m4, 1814400, 1w
M5 conformance + verification report                 :m5, 2419200, 1w
M6 demo, report, oral defence                        :m6, 3024000, 1w
```

> Example: the bar *Timer16 RTL + tb_timer16 + timer demo* starts after core integration (M3), because the timer is only useful once the base CPU matches the golden trace.

| Milestone | Required by the specification | Our evidence |
|---|---|---|
| M1 | team, ownership, control-signal table, repository with CI | `CONTRIBUTING.md`, `.github/`, templates in `doc/` |
| M2 | `alu`, `register_file`, `instr_decoder` with self-checking testbenches | `tb_alu_example.v`, `tb_register_file.v`, `tb_instr_decoder.v` |
| M3 | core integrated, trace in the correct format | `dsd8_cpu.v`, harness `tb_dsd8.v` |
| M4 | instruction groups passing, bug log populated | [Section 10](#10-reported-bugs-and-how-they-were-resolved) |
| M5 | conformance passing, verification report, partner design review | [Sections 12–13](#12-performance-on-our-testbenches) |
| M6 | repository, report, demonstration, oral defence | this README, video, `examples/timer_demo.asm` |

---

## 3. Tools used

**Figure 3.1 – The tool flow.** *How to read it:* left to right; each step names the tool and what it produces.

```mermaid
flowchart LR
    A[VS Code<br/>edit .v .asm .py] --> B[dsd8asm.py<br/>assembler]
    B --> C[program.hex]
    C --> D[Icarus Verilog + vvp<br/>RTL simulation]
    C --> E[dsd8sim.py<br/>golden model]
    D --> F[dut.trace / .vcd]
    E --> G[gold.trace]
    F --> H{diff}
    G --> H
    H --> I[PASS or<br/>first differing line]
    F --> J[GTKWave<br/>waveforms]
    A --> K[Verilator<br/>lint]
    A --> L[Git + GitHub<br/>PR, CODEOWNERS, CI]
```

| Tool | What we used it for | Why |
|---|---|---|
| **Visual Studio Code** | editing Verilog, assembly, Python, Markdown; Git | one editor for every file type |
| **Icarus Verilog 12.0** (`iverilog`, `vvp`) | compiling and simulating every testbench and the conformance harness | free, scriptable from Python, same commands locally and in CI |
| **GTKWave** | viewing the saved waveforms `cpu_waveform.vcd`, `fibonacci_waveform.vcd` and the VCDs written by `tb_timer16*.v`; layouts in `*.gtkw` | opens Icarus VCD dumps directly |
| **Verilator 5.020** (`--lint-only -Wall`) | static checks (`scripts/lint.sh`) | catches width, unused-signal and latch problems that simulation does not |
| **Python 3** | `tools/dsd8asm.py` assembler, `tools/dsd8sim.py` golden simulator, `scripts/run_unit_tests.py`, `scripts/run_conformance.py` | the supplied tools were Python |
| **Make** | `make lint`, `make test`, `make conformance` | one command per check |
| **Git + GitHub** | version control, pull requests, CODEOWNERS, pre-push hook | required by the course workflow |
| **ModelSim, EDA Playground** | not used | Icarus Verilog runs offline, is scriptable from Python and runs unchanged in CI and in the pre-push hook, which mattered more to us than a graphical simulator or a browser tool |

---

## 4. Introduction

DSD-8 is an educational 8-bit Harvard processor defined by the course specification. The specification fixed the architecture; our job was to implement and verify it, and then add something useful on top.

- **ISA:** 16 opcodes, 5 instruction formats, every instruction exactly 16 bits.
- **Registers:** eight 8-bit registers R0–R7 (none is special), a 9-bit program counter, four flags Z N C V.
- **Memory:** 512 × 16 read-only instruction memory, 256 × 8 data memory.
- **I/O:** 256 ports in a separate address space, reached only by `IN` and `OUT`, with an `io_ready` handshake.
- **Verification contract:** every retired instruction writes a ten-field trace line that is diffed against a golden simulator.

**Our additional part** answers a practical embedded-systems question: how does a controller *measure time* and *recover when its own software hangs*? We added two peripherals on the I/O bus, with no change to the instruction set:

- a **16-bit programmable timer** (an up-counter with a prescaler, a byte-safe snapshot read and a sticky overflow flag);
- a **watchdog counter** (a down-counter that software must kick with a key value, which latches an alarm, lights LED 7 and can reset the CPU).

### What was fixed and what we built

| Fixed by the specification (given) | Built or changed by our team |
|---|---|
| ISA, encodings, flag rules, memory sizes | RTL of the core and its modules, integrated in `dsd8_top` |
| Port lists of the frozen modules, trace format | `timer16.v`, `watchdog_timer.v`, port decode for 0x44–0x48 and 0x50–0x55 in `io_bus.v` |
| Assembler, golden simulator, conformance harness `tb_dsd8.v`, reference peripherals (UART, timer, SLOW_ECHO) | unit testbenches, `tb_timer16.v`, `tb_timer16_system.v`, `tb_dsd8_top_watchdog.v`, five conformance programs, the timer demo |
| The I/O port map and handshake rules | watchdog reset path and LED 7 alarm in the board top |

### The instruction set (fixed)

| Format | Bits 15–12 | 11–9 | 8–0 | Used by |
|---|---|---|---|---|
| R | opcode | rd | rs1 (8:6), rs2 (5:3), reserved 000 | ADD SUB AND OR XOR SHL SHR CMP |
| I | opcode | rd | 0, imm8 (7:0) | LDI |
| M | opcode | rd (or data for ST) | rs1 (8:6) = address, reserved | LD, ST |
| J | opcode | cond | addr9 (8:0) | JMP, Bcc |
| P | opcode | rd / rs | dir (8), port (7:0) | IN (dir 0), OUT (dir 1) |

| op | instr | operation | op | instr | operation |
|---|---|---|---|---|---|
| 0 | NOP | — | 8 | XOR | rd ← rs1 ^ rs2 |
| 1 | LDI | rd ← imm8 | 9 | SHL | rd ← rs1 << 1, C = old bit 7 |
| 2 | LD | rd ← DMEM[R[rs1]] | A | SHR | rd ← rs1 >> 1 (logical), C = old bit 0 |
| 3 | ST | DMEM[R[rs1]] ← R[rd] | B | CMP | flags of rs1 − rs2, no register write |
| 4 | ADD | rd ← rs1 + rs2 | C | JMP | PC ← addr9 |
| 5 | SUB | rd ← rs1 − rs2 | D | Bcc | if cond: PC ← addr9 (BEQ BNE BCS BCC BMI BPL BVS BVC) |
| 6 | AND | rd ← rs1 & rs2 | E | IN / OUT | rd ↔ port, waits for `io_ready` |
| 7 | OR | rd ← rs1 \| rs2 | F | HLT | stop, assert `halted` |

Only ADD, SUB, AND, OR, XOR, SHL, SHR and CMP change the flags. After SUB or CMP, **C = 1 means no borrow** (so BCS means unsigned ≥).

### Byte-level decoding examples

The values come from our assembler (`tools/dsd8asm.py`) and were re-checked in this verification run.

| Assembly | Hex | Binary fields | What the hardware does |
|---|---|---|---|
| `LDI R2, 13` | `140D` | `0001 010 0 00001101` | R2 ← 0x0D |
| `ADD R3, R3, R1` | `46C8` | `0100 011 011 001 000` | R3 ← R3 + R1, all flags written |
| `CMP R2, R5` | `B0A8` | `1011 000 010 101 000` | flags ← R2 − R5, no register write |
| `OUT 0x44, R0` | `E144` | `1110 000 1 01000100` | timer control ← R0 |
| `OUT 0x45, R0` | `E145` | `1110 000 1 01000101` | timer prescaler ← R0 |
| `IN R1, 0x46` | `E246` | `1110 001 0 01000110` | R1 ← timer low byte (and snapshot the high byte) |
| `OUT 0x53, R3` | `E753` | `1110 011 1 01010011` | watchdog kick ← R3 |
| `IN R7, 0x54` | `EE54` | `1110 111 0 01010100` | R7 ← watchdog status |

---

## 5. System design requirements and architecture

The specification fixes the architecture, module names and ports, the I/O protocol and the trace format. The table lists the requirements that shaped the design and our honest status for each.

| Req | Requirement | How the design meets it | Status / verified by |
|---|---|---|---|
| R1–R2 | 8 general-purpose 8-bit registers, R0 not special | `register_file` 8 × 8; `regs[]` in `dsd8_cpu` | met; `tb_register_file`, samples |
| R3 | exactly 8 instructions change flags | flags written only in the ALU / CMP cases of the core | met; sample traces, `sample06` |
| R4–R5 | IMEM 512 × 16 read-only, DMEM 256 × 8 | `instr_memory` (`$readmemh`), `dmem[]` | met; `tb_data_memory` |
| R6, R16 | data memory cleared at reset | cleared by an `initial` block only | **partial**: not cleared by a later reset (Section 16) |
| R8–R9 | HLT stops, nothing changes afterwards | `halt_pending`, `halted_r` | met for registers, flags, memory; PC moves one past HLT (Section 16) |
| R11, R19–R21 | `IN`/`OUT` wait for `io_ready`; unmapped ports read 0x00 | core executes IN/OUT only when `io_ready`; `io_bus` default 0x00 | met; stall path exercised through the harness's SLOW_ECHO model |
| R13, R22 | in-order retirement, one trace line per instruction | one instruction per clock edge; registered `retire_*` | met; every trace diff |
| R15 | one 9-bit adder for ADD/SUB; C = 1 means no borrow | `alu.v` uses `add9`/`sub9`; core uses `a >= b` for SUB/CMP | met after bug #1 |
| R17–R18 | branch from cond + flags; ST data from rd | `case (cond)` in the core; `regs[rd]` for ST | met; sample traces; standalone `tb_control_unit` |
| R23 | unused trace fields forced to zero | trace registers cleared every instruction | met; trace diffs |
| R24–R25 | unit TB per module; constrained-random ALU test with corner coverage | 12 unit testbenches; **random ALU test not yet written** | **open** (Section 16) |

### System illustration

**Figure 5.1 – System architecture.** *How to read it:* follow the arrows from the program through the CPU and the I/O bus to the timer and the watchdog.

![System architecture](doc/system-architecture.svg)

> Example: `IN R7, 0x54` travels CPU → I/O bus (`io_port = 0x54`, `io_rd = 1`) → watchdog status register → back on `io_rdata` into R7, in one clock because the watchdog answers with `io_ready = 1`.

**Figure 5.2 – Execution flow of one instruction.** *How to read it:* left to right, from assembly text to a trace line.

![Execution flow](doc/execution-flow.svg)

> Example: `ADD R3, R3, R1` is assembled to `46C8`, read from ROM, executed and retired in one clock edge, and produces one ten-field trace line.

**Figure 5.3 – Actual module hierarchy of the integrated design (from `rtl/`).** *How to read it:* each box is instantiated by the box above it.

```mermaid
flowchart TD
    TOP[dsd8_top<br/>board top: CLK, switches, LEDs, 7-seg]
    TOP --> CPU[dsd8_cpu<br/>fetch, decode, execute, writeback,<br/>retire trace, I/O wait]
    TOP --> IMEM[instr_memory<br/>512 x 16 ROM]
    TOP --> BUS[io_bus<br/>port decode + io_ready]
    TOP --> LT[timer<br/>standard 8-bit, ports 0x30 / 0x31]
    BUS --> T16[timer16<br/>16-bit timer, ports 0x44-0x48]
    BUS --> WD[watchdog_timer<br/>ports 0x50-0x55]
    WD -. reset_req .-> TOP
    WD -. expired .-> LED[LED 7]
```

Standalone, unit-tested modules with the frozen interfaces also exist in `rtl/`: `prog_counter`, `instr_decoder`, `register_file`, `alu`, `flags_reg`, `data_memory`, `control_unit`. **The integrated `dsd8_cpu` implements the same behaviour inside its own clocked block and does not instantiate them** (see decision D2 and Section 16).

### Key design decisions

| # | Decision | Why | Alternative rejected |
|---|---|---|---|
| D1 | **Single-edge core:** fetch, decode, execute and writeback happen on one clock edge, CPI ≈ 1 | simplest in-order retirement and trace alignment; the ROM read is combinational | multi-cycle FSM (3–5 cycles) recommended by the spec, longer programs, more control state |
| D2 | Core written as one block; standalone modules kept as unit-tested components | got the trace matching quickly | instantiating the verified modules (the bug in Section 10 shows the cost of this choice) |
| D3 | Timer and watchdog as **separate** peripherals on the I/O bus | each has its own clear job and register map; no ISA change | one combined "mode" peripheral from our first mind map |
| D4 | Timer on 0x44–0x48, watchdog on 0x50–0x55; reference ports 0x30/0x31 kept | no conflict with the standard port map | reusing 0x30/0x31 |
| D5 | 16-bit count read as two bytes with a **snapshot** (read low first, which saves the high byte) | an 8-bit bus cannot read 16 bits atomically | reading the live high byte (torn value) |
| D6 | Watchdog kick requires the key **0xA5** | runaway code cannot service it by accident | any write kicks |
| D7 | A valid kick wins over a timeout on the same edge | no false alarm | timeout wins |
| D8 | Expired flag is **sticky**; reset request is a one-cycle pulse; the watchdog itself is not reset by it | firmware can read why it rebooted; the watchdog keeps supervising | non-sticky flag |
| D9 | Timer keeps counting while the CPU is halted | a timer is independent of the CPU | stop on halt |
| D10 | LED 7 is `bus_leds[7] \| wd_expired` | the alarm is visible without any software | dedicated pin |

---

## 6. Introduction to our additional part: 16-bit Timer and Watchdog Counter

Both peripherals sit on the **I/O bus**, so software reaches them with the existing `IN` and `OUT` instructions. Together they give the processor two abilities it did not have: *waiting a known time* and *surviving its own bugs*.

### 6.1 The 16-bit programmable timer (up-counter)

**Figure 6.1 – Timer operation: the count rises by one at every enabled tick.** *How to read it:* x axis = ticks, y axis = count; one step per tick.

![Timer up-counter](doc/img/timer-upcounter.png)

> Example: with the timer enabled the count goes 0, 1, 2, 3, 4, 5, one step per tick. With PRESC = 3 a "tick" is four system clocks.

**Figure 6.2 – Timer architecture.** *How to read it:* the I/O bus writes control and prescaler; the phase counter and comparator make a tick; the 16-bit count and the snapshot feed the byte-wide readback.

![Timer architecture](doc/timer-architecture.svg)

> Example: with PRESC = 3 the phase counter counts 0, 1, 2, 3 and the main counter increments when `phase == presc`, which is once every 4 clocks.

| Port | Access | Function |
|---|---|---|
| `0x44` | write / read | bit 0 = enable; bit 1 = clear command (clears count, phase, snapshot, overflow); read returns enable |
| `0x45` | write / read | 8-bit prescaler: one count every PRESC + 1 clocks; a write restarts the phase |
| `0x46` | read | live **low** byte; the same read **saves the high byte** into the snapshot |
| `0x47` | read | the saved **high** byte |
| `0x48` | read / write | bit 0 = sticky overflow (set on 0xFFFF → 0x0000); write 1 to clear |

The standard reference timer on ports `0x30`/`0x31` is kept for compatibility.

**Figure 6.3 – Prescaler, rollover and byte readback.** *How to read it:* the three drawings are conceptual (not simulator captures): the prescaler divides the clock, the counter rolls over, and the snapshot makes the two-byte read coherent.

![Prescaler](doc/prescaler.svg)

![Rollover](doc/rollover.svg)

![Byte readback](doc/byte-readback.svg)

> Example: a snapshot of `0x1234` is 18 × 256 + 52 = 4 660 ticks. At 100 MHz with PRESC = 3 each tick is 40 ns, so this is 186.4 µs counted from zero.

**Timer numbers**

| Quantity | Value |
|---|---|
| Counter width | 16 bits (65 536 ticks) |
| Tick period | (PRESC + 1) clocks |
| Longest interval before overflow | 65 536 × 256 × 10 ns ≈ **167.8 ms** at 100 MHz, PRESC = 255 |
| Finest resolution | 1 clock = 10 ns at 100 MHz, PRESC = 0 |
| Wait states | none (`ready = 1` always) |

**Demo program** (`examples/timer_demo.asm`, assembled listing from `examples/timer_demo.lst`):

| Address | Hex | Instruction | Purpose |
|---|---|---|---|
| 000 | `1000` | `LDI R0, 0` | prescaler value 0 (divide by 1) |
| 001 | `E145` | `OUT 0x45, R0` | write prescaler |
| 002 | `1003` | `LDI R0, 3` | enable + clear |
| 003 | `E144` | `OUT 0x44, R0` | start from zero |
| 004–005 | `0000` | `NOP`, `NOP` | let the count advance |
| 006 | `E246` | `IN R1, 0x46` | low byte (and snapshot the high byte) |
| 007 | `E447` | `IN R2, 0x47` | coherent high byte |
| 008 | `E302` | `OUT 0x02, R1` | show the low byte on the LEDs |
| 009 | `F000` | `HLT` | stop |

### 6.2 The watchdog counter (down-counter)

**Figure 6.4 – Watchdog operation: counts down until it is kicked or expires.** *How to read it:* x axis = clock ticks, y axis = count; the green mark is a kick, the red dot is the timeout.

![Watchdog down-counter](doc/img/watchdog-downcounter.png)

> Example: the count falls from 5; at 3 the program kicks and it jumps back to 5; the program then stops kicking, the count runs 4, 3, 2, 1, 0 and the watchdog times out.

**Figure 6.5 – Watchdog architecture and flow.** *How to read it:* software writes configuration and kicks; the prescaler and down-counter decide expiry; the outputs are the alarm LED and the optional CPU reset.

![Watchdog architecture](doc/watchdog-architecture.svg)

![Watchdog flow](doc/watchdog-flow.svg)

> Example: after `WD_CTRL = 3` (enable + reset on expiry), if no valid kick arrives within the timeout, `expired` latches, LED 7 lights and `reset_req` pulses for one cycle; `dsd8_top` drives `cpu_rst_n = rst_n & ~wd_reset_req`, so the CPU restarts at PC = 0.

| Port | Register | Access | Function |
|---|---|---|---|
| `0x50` | `WD_CTRL` | R/W | bit 0 enable; bit 1 reset the CPU on expiry |
| `0x51` | `WD_RELOAD` | R/W | reload value of the down-counter |
| `0x52` | `WD_PRESC` | R/W | prescaler reload (one count per PRESC + 1 clocks) |
| `0x53` | `WD_KICK` | W | write **0xA5** to reload both counters; any other value is ignored |
| `0x54` | `WD_STATUS` | R/W | bit 0 expired (sticky), bit 1 enabled; any write clears the expired flag |
| `0x55` | `WD_COUNT` | R | live down-count |

**Timeout = (RELOAD + 1) × (PRESC + 1) clock cycles.**

| Setting | RELOAD | PRESC | Timeout |
|---|---|---|---|
| `sample04_watchdog_normal` | 15 | 3 | 16 × 4 = **64 cycles** |
| `sample05_watchdog_hang` | 2 | 1 | 3 × 2 = **6 cycles** |
| Maximum (both 255) | 255 | 255 | 65 536 cycles = **655.36 µs at 100 MHz** |

> The longest possible timeout with 8-bit registers is 655 µs at 100 MHz. A 10 ms timeout is **not** reachable without a slower clock enable or wider registers (see improvements in Section 14).

**Demonstration programs and measured outcomes**

| Program | What it does | Measured result |
|---|---|---|
| `sample04_watchdog_normal.asm` | configures RELOAD 15, PRESC 3, enable; kicks five times in a loop; reads `WD_STATUS` | 28 instructions retired; R7 = `0x02` (enabled, never expired); LED 7 stays off |
| `sample05_watchdog_hang.asm` | configures RELOAD 2, PRESC 1, enable; kicks once; then loops 20 times with **no kick**; reads `WD_STATUS` | 52 instructions retired; R7 = **`0x03`** (enabled and expired); LED 7 lit |

Same hardware, same loop structure; the only difference is whether the software kept proving it was alive.

---

## 7. Process of development

```mermaid
flowchart TD
    A[Specification] --> B[M1: ownership, control table,<br/>repository + CI]
    B --> C[M2-M3: each module<br/>+ its own testbench]
    C --> D[M3: integrate the core,<br/>match the golden trace]
    D --> E[M4-M5: conformance programs<br/>vs golden model]
    E --> F[Extension: timer16, then watchdog,<br/>each with unit + system testbench]
    F --> G[M6: demo, reports, video]
```

We followed the bring-up order recommended by the specification, one new path at a time, so the first failing trace line points at the newest piece of logic:

1. **NOP** (fetch, PC and trace only)
2. **LDI** (register write-back)
3. **JMP** (branch path into the PC)
4. ALU instructions and flags
5. `LD` / `ST`
6. Conditional branches
7. `IN` / `OUT` and the `io_ready` handshake
8. Whole programs (multiply, popcount, Fibonacci)
9. **Then** the timer and the watchdog

**Debugging method.** Every program writes a ten-field retire trace (`seq pc ir rf_we rf_addr rf_data mem_we mem_addr mem_data ZNCV`) which is diffed against `tools/dsd8sim.py`. The runner prints the first differing line; we then open the waveform at that instruction only.

![Development flow](doc/development-flow.svg)

---

## 8. Module-by-module implementation and gradual integration

| File | Owner | Role | Test |
|---|---|---|---|
| `prog_counter.v` | A | 9-bit PC: increment, load, hold, reset | `tb_prog_counter` |
| `instr_memory.v` | A | 512 × 16 ROM, `$readmemh(IMAGE)`, combinational read | used by every program run |
| `instr_decoder.v` | A | pure bit-slicing of the instruction word | `tb_instr_decoder` |
| `register_file.v` | B | 8 × 8, two combinational reads, one write, old value on same-cycle read | `tb_register_file` |
| `alu.v` | B | arithmetic, logic, shifts, flags; one 9-bit adder path | `tb_alu_example` |
| `flags_reg.v` | B | Z N C V register with write enable | `tb_flags_reg` |
| `data_memory.v` | C | 256 × 8, combinational read, clocked write | `tb_data_memory` |
| `control_unit.v` | C | standalone control signals and branch decision | `tb_control_unit` |
| `io_bus.v` | C | port decode, `io_ready` mux, LED / 7-seg registers, routes timer and watchdog | `tb_dsd8_top_watchdog`, `tb_timer16_system` |
| `dsd8_cpu.v` | shared | the integrated core and the retire interface | every conformance program |
| `dsd8_top.v` | shared | board top: CPU, ROM, bus, legacy timer, watchdog reset, LED 7 | `tb_dsd8_top_watchdog` |
| `timer16.v` | extension | 16-bit timer, prescaler, snapshot, overflow | `tb_timer16`, `tb_timer16_system` |
| `watchdog_timer.v` | extension | down-counter, kick key, sticky expiry, reset request | `tb_watchdog_timer`, `tb_dsd8_top_watchdog` |
| `timer.v` | reference | standard 8-bit timer on 0x30/0x31, kept | `tb_timer` |

### Key RTL

**ALU – one 9-bit adder for ADD and SUB** (`rtl/alu.v`). The carry out of `sub9` is "no borrow":

```verilog
assign add9 = {1'b0, a} + {1'b0, b};
assign sub9 = {1'b0, a} + {1'b0, ~b} + 9'h001;   // C = sub9[8] = no borrow
```

**CPU – the ADD carry as fixed** (`rtl/dsd8_cpu.v`, bug #1):

```verilog
// before (always 0: the comparison is evaluated in 8 bits, so a + b cannot exceed 0xFF)
result = a + b; carry = (a + b) > 8'hff;
// after (widen to 9 bits before comparing)
result = a + b; carry = ({1'b0, a} + {1'b0, b}) > 9'h0ff;
```

**Timer – coherent 16-bit read** (`rtl/timer16.v`):

```verilog
if (rd && port == 8'h46) snapshot_hi <= count[15:8];   // reading the low byte saves the high byte
...
8'h46: rdata = count[7:0];
8'h47: rdata = snapshot_hi;
```

**Watchdog – kick key and priority** (`rtl/watchdog_timer.v`):

```verilog
wire valid_kick = (io_wr && (io_port == 8'h53) && (io_wdata == KICK_KEY));  // KICK_KEY = 8'hA5
if (valid_kick) begin                      // a kick wins over a same-cycle timeout
    down_count  <= reload_reg;
    presc_count <= presc_reg;
end else if (ctrl_reg[0]) begin ... end
```

**Top – watchdog reset path and alarm LED** (`rtl/dsd8_top.v`):

```verilog
wire cpu_rst_n = rst_n & (~wd_reset_req);
assign leds = {bus_leds[7] | wd_expired, bus_leds[6:0]};
```

**Gradual integration.** Each stage had to pass before the next began: unit testbenches for the base modules, then the core against the golden trace, then `timer16` (unit bench, then a bench that drives real instructions through the CPU), then the watchdog (unit bench, then the full system with the CPU and bus).

---

## 9. Timing diagrams: how instructions and peripherals execute

In our core an instruction is fetched, executed and committed **on one rising clock edge**. The ROM read is combinational, so the instruction is already on `imem_data` before the edge. At the edge the register, flags, PC and a registered trace record are all updated together; the harness samples the record while `retire` is high.

**Figure 9.1 – `ADD R3, R3, R1` at PC 0x007 (first addition in the multiply program).** *How to read it:* one row per clock edge; the commit happens at the edge that ends the row.

| Cycle | `pc` | `imem_data` | Register read | ALU | At the edge |
|---|---|---|---|---|---|
| n | 007 | `46C8` | R3 = 00, R1 = 0D | 00 + 0D = 0D, flags 0000 | R3 ← 0D, flags ← 0000, PC ← 008, record captured |
| n + 1 | 008 | next instr. | | | `retire` high: trace line `0008 007 46C8 1 3 0D 0 00 00 0000` |

> Example: the trace line is exactly the one in the real multiply trace: sequence 0008, PC 007, IR 46C8, register write R3 = 0D, no memory write, flags 0000.

**Figure 9.2 – CMP then BEQ (multiply loop).** *How to read it:* one row per instruction.

| Instr | PC | Effect | Trace flags |
|---|---|---|---|
| `CMP R2, R5` (`B0A8`) | 005 | R2 − R5 = 7 − 0, no register written | `0010` (Z=0, N=0, **C=1** no borrow, V=0) |
| `BEQ DONE` (`D00A`) | 006 | Z = 0, not taken, PC ← 007 | `0010` (unchanged) |
| `ADD R3, R3, R1` (`46C8`) | 007 | R3 ← 0D | `0000` |

> Example: line 6 of the real trace, `0006 005 b0a8 0 0 00 0 00 00 0010`, is the best single self-check of the design: CMP writes nothing and carry means "no borrow".

**Figure 9.3 – `IN` / `OUT` and the handshake.** *How to read it:* the CPU raises `io_rd` / `io_wr` combinationally from the instruction; it only commits on an edge where `io_ready = 1`.

| `io_ready` | What the CPU does at the edge |
|---|---|
| 1 | commit: for `IN`, R[rd] ← `io_rdata`; PC ← PC + 1; `retire` follows |
| 0 | **stall**: PC, registers, flags unchanged; request and data stay stable; no `retire` |

![I/O timing](doc/io.svg)

> Example: the timer and watchdog always answer `io_ready = 1`, so their `IN` / `OUT` take one clock. A slow device such as SLOW_ECHO (port 0x40) holds the CPU for 0–7 extra cycles.

**Figure 9.4 – `HLT`.** *How to read it:* two rows.

| Cycle | Event |
|---|---|
| n | HLT commits: trace line written, `halt_pending` set |
| n + 1 | `halted` asserts; no further instruction retires |

> Example: this is why every program here takes exactly **one more cycle than instructions retired** (multiply: 51 instructions, 52 cycles).

**Figure 9.5 – Timer: prescaler, rollover and snapshot.** See Figure 6.3. Conceptual drawings, plus the checks in `tb_timer16.v`: with PRESC = 3 the count stays 0 for three cycles and becomes 1 on the fourth; a pause holds the count; the low-byte read at count `0x00FF` returns `FF` and the saved high byte stays `00` even though the live count has already moved to `0x0100`; after 65 279 more cycles the count wraps to 0 and the sticky overflow sets.

**Figure 9.6 – Watchdog timing.** *How to read it:* the count falls once per `PRESC + 1` clocks; a valid kick reloads it; reaching zero latches `expired`.

![Watchdog timing](doc/watchdog.svg)

> Example (measured, `sample05_watchdog_hang`): last trace lines — `0049 00a 5250 1 1 00 ...` the loop counter reaches 0; `0051 00c ee54 1 7 03` the read of `WD_STATUS` returns **0x03**; `0052 00d f000` HLT.

To see real waveforms, run `gtkwave cpu_waveform.vcd cpu_waveform.gtkw` (and `fibonacci_waveform.vcd`), or run `tb_timer16.v` and open `build/timer16.vcd`.

---

## 10. Reported bugs and how they were resolved

Bugs #1–#3 and #7 were found during the final verification run of this repository, by running every command in this README. Bugs #4–#6 were found during development. The Git history was not available when this table was written, so no commit hashes or time costs are recorded; the table lists what each bug was and how it was found.

| # | Where | Symptom | Found by | Fix |
|---|---|---|---|---|
| 1 | `rtl/dsd8_cpu.v` | **ADD never set the carry flag.** `ADD 0xFF + 0x01` left C = 0; `BCS` after an ADD went the wrong way. All five original samples passed because none uses carry after an ADD. | Verilator `-Wall` warning `CMPCONST` ("comparison is constant"), confirmed by a directed program diffed against the golden trace | widen the sum to 9 bits before comparing (Section 8); regression test `sample06_add_carry.asm` |
| 2 | `scripts/run_conformance.py` | 0 of 5 programs compiled: `Unknown module type: timer16` | `make conformance` | add `timer16.v` to `RTL_SOURCES` |
| 3 | `scripts/run_conformance.py` | each run **deleted `program.hex`** from the repository root (the runner copies its test image there and unlinks it) | running the suite, then `ls program.hex` | the runner now saves the contents of `program.hex` and `dut.trace` before the run and writes them back afterwards; checked on a scratch repository (a pre-existing `program.hex` is intact after a run) |
| 4 | `rtl/io_bus.v` | original reference bus decoded the standard timer ports to 0x00 and routed ready/readback wrongly, making the timer unreachable | system-level test: an `IN` from the timer port returned 0x00 through the CPU and bus, which no unit test of the timer alone could show | decode and ready routing corrected in `io_bus` (see `FILE_GUIDE.md`) |
| 5 | design | reading a 16-bit counter through an 8-bit bus could return a torn value | design analysis | snapshot register: the low-byte read saves the high byte (D5) |
| 6 | docs | an earlier watchdog note gave a 10 ms example using PRESC = 9999, impossible with an 8-bit prescaler | review against the RTL | corrected: maximum timeout is 65 536 clocks (Section 6) |
| 7 | `scripts/lint.sh` | `make lint` exits with an error (29 warnings under `-Wall`) | `make lint` | open: see Section 16 |

### Example: bug #1 in detail

**Symptom.** A four-instruction program `LDI R1,0xFF; LDI R2,1; ADD R3,R1,R2; BCS GOT` followed the *not taken* path. Diffing against the golden trace showed the first difference at the ADD line:

```text
gold: 0003 002 4650 1 3 00 0 00 00 1010     (C = 1: carry out of 0xFF + 0x01)
dut : 0003 002 4650 1 3 00 0 00 00 1000     (C = 0)
```

**Root cause.** In Verilog the operands of a comparison are sized to the widest operand. Both `(a + b)` and `8'hff` are 8 bits wide, so the sum was truncated to 8 bits and could never exceed `0xFF`. Verilator reported exactly this as a constant comparison.

**Lesson.** The verified standalone `alu.v` had the correct 9-bit adder, but the core re-implemented the arithmetic instead of instantiating it. Duplicated logic is untested logic.

**Fix and proof.** `sample06_add_carry.asm` (four carry cases) **fails on the old core and passes on the fixed core**; `make test` stays 12 / 12.

---

## 11. Testbench design strategy

Verification is layered; a failure at a higher layer is cheap to debug because the layers below already pass.

| Layer | What | Where | How it checks |
|---|---|---|---|
| 1 Unit | one self-checking testbench per module (ALU, control unit, data memory, flags, decoder, PC, register file, standard timer, watchdog) | `tb/tb_<module>.v` | prints `PASS` / `FAIL` |
| 1 Extension unit | `tb_timer16.v`: prescale, pause, clear, low/high byte rollover, coherent read, full overflow, status clear | `tb/` | direct checks of counter state |
| 2 System | `tb_timer16_system.v`: assembled instructions drive the CPU, I/O bus and timer; checks the LED result. `tb_dsd8_top_watchdog.v`: the watchdog inside the full top | `tb/` | checks LEDs and status |
| 3 Conformance | assemble → golden simulator → RTL (supplied harness `tb_dsd8.v`) → compare the ten-field trace | `tests/conformance/`, `scripts/run_conformance.py` | first differing line |
| 4 Regression | `sample06_add_carry.asm` for the ADD carry bug | `tests/conformance/` | trace diff |
| Static | Verilator `-Wall` | `scripts/lint.sh` | warnings |

**Principles that mattered most**

1. **The golden model is independent.** `dsd8sim.py` states the same semantics in Python, so a shared misreading of the spec is unlikely to pass silently.
2. **Test the corners, not the middle.** The ADD carry bug lived in the one case (carry out) that none of the original programs exercised.
3. **Lint is a test.** Verilator found bug #1 before any waveform did.

The specification also requires a constrained-random ALU test (at least 10 000 operand pairs, all eight operations, corner operands 0x00, 0x01, 0x7F, 0x80, 0xFF as both operands, reported as coverage). **This repository does not yet contain it (`tb_alu_random.v`); see Section 16.**

---

## 12. Performance on our testbenches

| Test set | Result |
|---|---|
| Unit testbenches | **12 / 12 pass**: `tb_alu_example`, `tb_control_unit`, `tb_data_memory`, `tb_dsd8_top_watchdog`, `tb_flags_reg`, `tb_instr_decoder`, `tb_prog_counter`, `tb_register_file`, `tb_timer`, `tb_timer16`, `tb_timer16_system`, `tb_watchdog_timer` |
| Conformance programs | **6 / 6 pass** (5 supplied/our samples + `sample06_add_carry`) |
| Random ALU test | not yet written |

**Measured cycle counts** (cycles = clock edges from reset release to `halted`; retired = trace lines):

| Program | Retired | Cycles | CPI | Purpose |
|---|---|---|---|---|
| `sample01_multiply` | 51 | 52 | 1.020 | 13 × 7 by repeated addition → R3 = 91, LEDs 0x5B |
| `sample02_popcount` | 44 | 45 | 1.023 | bits set in 0xB7 → R2 = 6 |
| `sample03_fibonacci` | 65 | 66 | 1.015 | 8 Fibonacci numbers stored to DMEM, F(8) = 21 on LEDs |
| `sample04_watchdog_normal` | 28 | 29 | 1.036 | watchdog kicked in a loop; status 0x02 |
| `sample05_watchdog_hang` | 52 | 53 | 1.019 | watchdog starved; status 0x03 |
| `sample06_add_carry` | 24 | 25 | 1.042 | ADD carry regression; R7 = 4 |
| **All six** | **264** | **270** | **1.023** | |

**cycles = retired + 1** for every program: one extra cycle for `HLT`. No instruction takes a stray extra cycle, and the timer and watchdog never stall the CPU.

At an assumed 100 MHz clock (10 ns per cycle, **not timing-closed**) the 51-instruction multiply takes 52 cycles = 0.52 µs.

---

## 13. Performance on testbenches written by others

| Check | Author | What it does | Result |
|---|---|---|---|
| `tb/tb_dsd8.v` harness | course staff | instantiates `dsd8_cpu`, `instr_memory`, `io_bus` by the frozen port names; writes the ten-field trace | used **unmodified** for every conformance run |
| `tools/dsd8sim.py` golden simulator | course staff | defines the expected trace | traces identical on all 6 programs |
| Spec Appendix B programs (`sample01`, `sample02`) | course staff | worked examples with documented results | both match: R3 = 91, 51 instructions; R2 = 6, 44 instructions |
| `sim/peripherals.v` | course staff | reference UART, timer, SLOW_ECHO | used by the harness |
| Official instructor T01–T40 suite | course staff | released for grading | **pending**: not in our files, so we make no claim about it |
| Partner-team design review | partner team | checklist review of our design and testbench | **pending**: no review had been held when this README was written, so we record no findings |

---

## 14. CPI, bottlenecks and possible design improvements

**CPI.** Measured CPI is **1.02** (Section 12). The spec's recommended multi-cycle machine would take 3–5 cycles per instruction; ours takes one clock for every instruction except `HLT` (two) and I/O that waits on `io_ready`.

### Bottlenecks

1. **One long combinational path.** The ROM read, register read, ALU, write-back selection and register input are all in the same clock period. This is a structural reading of the RTL, not a measurement; no synthesis timing was run, so **no maximum clock frequency is claimed**.
2. **The ISA costs instructions.** No add-immediate (every loop keeps a constant 1 in a register), no register move (MOV is `OR rd, rs, rs`), no signed branch, no call or stack. The 13 × 7 multiply needs 51 instructions.
3. **Software polling.** Firmware must poll the timer and watchdog; there are no interrupts.
4. **Watchdog range.** 8-bit reload and prescaler limit the longest timeout to 65 536 clocks (655 µs at 100 MHz).
5. **I/O waits** on slow peripherals stall the whole CPU (SLOW_ECHO adds 0–7 cycles per access).

### Improvements we foresee

| Improvement | Benefit | Cost |
|---|---|---|
| Instantiate the verified modules in `dsd8_cpu` | removes duplicated logic (the class of bug #1); matches the specification's ownership | rework and re-verification |
| Constrained-random ALU test plus coverage | meets R24/R25; would have found bug #1 immediately | testbench work |
| Clear data memory on reset | meets R16 / R6 | needs a reset port or a boot-time clear |
| `ADDI` in the free encoding `0001 ddd 1 iiiiiiii` | shortens every loop, frees a constant register | ISA change (needs instructor approval) |
| Interrupts from the timer and watchdog | no polling; watchdog can warn before it resets | new control and vector logic |
| Wider prescaler or a slow clock-enable for the watchdog | millisecond timeouts at 100 MHz | more registers |
| Pipelining fetch and execute | higher throughput | hazards; retirement order must stay exact |
| Timing closure on an FPGA (constraints, clocking) | a real maximum frequency | tool flow |

---

## 15. Key takeaways, development cycle, challenges and lessons learned

### Our understanding of the development cycle

1. Specification.
2. Ownership, control table and repository (M1).
3. Each module with its own testbench (M2–M3).
4. Integration in a fixed bring-up order, matching the golden trace (M3–M5).
5. The extension: timer, then watchdog, each with a unit and a system test.
6. Final verification, lint, documentation and video (M6).

Every stage produced something the next stage could check against. A bug is cheapest at the lowest layer that can see it.

### Challenges and how we overcame them

| Challenge | What happened | How we overcame it |
|---|---|---|
| 16-bit counter on an 8-bit bus | two byte reads could straddle a count change | snapshot register: low-byte read saves the high byte |
| False alarms and runaway kicks | a watchdog that any write can feed is not a safeguard | key value 0xA5; a valid kick wins a same-cycle timeout |
| Timer unreachable through the bus | standard timer ports decoded to 0x00 | fixed decode and ready routing in `io_bus` |
| Trace alignment | trace fields must describe the retiring instruction | registered `retire_*` record captured at the commit edge |
| A bug that passed every sample | ADD carry was never exercised | static lint plus a directed program diffed against the golden model |
| Tooling | the conformance runner did not compile the new peripheral and deleted `program.hex` | found by actually running every command; fixed and documented |

### Lessons learned

1. **Passing the supplied tests is not the same as being correct.** Our five samples all passed with a broken ADD carry flag.
2. **Never duplicate verified logic.** The standalone `alu.v` was right; the copy inside the core was wrong.
3. **Run the static tools.** Verilator pointed at the exact line before any simulation did.
4. **The first differing trace line is the whole debugging method.**
5. **Corner cases find bugs:** carry out, borrow, 0x7F/0x80, a kick on the same edge as a timeout.
6. **Be honest about what is proven.** A matching trace is evidence for the programs run, not a proof for all inputs.
7. **Reading datasheets and standards on your own pays off:** the Verilog expression-sizing rule explained the carry bug.

---

## 16. Known limitations and open items

| Item | Current state |
|---|---|
| ADD carry (bug #1) | fixed in the files under `fixes/` and verified; **apply it to the main repository** |
| Conformance runner (bugs #2, #3) | both fixed in `scripts/run_conformance.py` (file list; `program.hex` and `dut.trace` restored after the run) |
| Random ALU test (R24, R25) | **not present**; required by the specification |
| Official T01–T40 | not in our files; not run |
| Standalone modules | unit-tested but **not instantiated** by `dsd8_cpu`; `control_unit.v` is a clocked standalone version that the core does not use |
| Data memory reset (R6, R16) | cleared by an `initial` block only; a watchdog reset does **not** clear it |
| `HLT` and the PC | the PC moves to the next address when HLT commits; the spec says it should hold its own address. Not visible in the trace; confirm in a waveform |
| Lint | `make lint` reports 29 warnings (13 `PINCONNECTEMPTY`, 12 `TIMESCALEMOD`, 4 `UNUSEDSIGNAL`); no latch or width errors. `make lint` therefore exits non-zero in CI; either fix them or relax the `-Wall` policy deliberately |
| Timing, FPGA, area | not run: no clock frequency or resource figures are claimed |
| UART and SLOW_ECHO | reference simulation models only; not physical board devices |
| Interrupts | none; peripherals are polled |
| Two repository versions | `DSD8_Complete` (timer on 0x44–0x48, plus the standard timer on 0x30/0x31, used by this README) and `dsd8-Bitbuilders-main` (a single 16-bit timer on 0x30–0x32, `tb_io_bus.v`, GitHub workflows). Keep one as final |

---

## 17. References

1. Course staff. *DSD-8 Processor Project Specification*, version 1.0 (frozen architecture, requirements R1–R25, trace format, worked examples).
2. Course staff. *Architecture and Toolchain Guide* (class slides) and *Web-page Report Requirement*.
3. S. Williams et al. *Icarus Verilog documentation.* <https://steveicarus.github.io/iverilog/>
4. W. Snyder et al. *Verilator documentation.* <https://www.verilator.org/>
5. *GTKWave waveform viewer.* <https://gtkwave.sourceforge.net/>
6. Microsoft. *Visual Studio Code.* <https://code.visualstudio.com/>
7. *Git documentation.* <https://git-scm.com/doc>
8. GitHub. *GitHub Actions documentation.* <https://docs.github.com/en/actions>
9. IEEE. *IEEE Std 1364-2005, Standard for Verilog Hardware Description Language* (expression bit-length rules, §5.4).
10. C. E. Cummings. *Nonblocking assignments in Verilog synthesis, coding styles that kill!* SNUG 2000. <http://www.sunburst-design.com/papers/CummingsSNUG2000SJ_NBA.pdf>
11. D. M. Harris, S. L. Harris. *Digital Design and Computer Architecture*, 2nd ed. Morgan Kaufmann, 2012.
12. D. A. Patterson, J. L. Hennessy. *Computer Organization and Design: The Hardware/Software Interface.* Morgan Kaufmann.
13. Digilent. *Basys 3 Reference Manual.* <https://digilent.com/reference/programmable-logic/basys-3/reference-manual>
14. J. Ganssle. *Great Watchdogs.* <https://www.ganssle.com/watchdogs.htm> (watchdog design: kicking policy, why a timer that any write can feed is weak).
15. Verilator. *Warnings reference* (`CMPCONST`, `PINCONNECTEMPTY`, `TIMESCALEMOD`, `UNUSEDSIGNAL`). <https://verilator.org/guide/latest/warnings.html>

---

## 18. How to run everything

Install Python 3, Make, Icarus Verilog 12 and Verilator (Windows: add them to `PATH` or use WSL). From the project root:

| Command | What it does |
|---|---|
| `make lint` | Verilator `-Wall` static check of `rtl/` |
| `make test` | compiles and runs all 12 unit testbenches (`PASS` / `FAIL`) |
| `make conformance` | assembles each program in `tests/conformance/`, runs the golden simulator and the RTL, diffs the traces |
| `python3 scripts/run_conformance.py sample05_watchdog_hang` | one program only |
| `python3 tools/dsd8asm.py examples/timer_demo.asm -o program.hex` | assemble the timer demo into the ROM image used by the board top (`make conformance` leaves an existing `program.hex` untouched) |
| `gtkwave cpu_waveform.vcd cpu_waveform.gtkw` | open the saved CPU waveform |
| `gtkwave build/timer16.vcd` | open the timer waveform written by `tb_timer16` |

**Applying the fixes found in this verification run** (copy over the repository, then re-run `make test` and `make conformance`):

```text
fixes/rtl/dsd8_cpu.v                          -> rtl/dsd8_cpu.v                          (ADD carry, bug #1)
fixes/scripts/run_conformance.py              -> scripts/run_conformance.py              (timer16.v in the file list, bug #2; program.hex restored, bug #3)
fixes/tests/conformance/sample06_add_carry.asm -> tests/conformance/sample06_add_carry.asm (regression test)
```

Expected: `12 / 12 passed` for `make test` and `6 / 6 passed` for `make conformance`.

---

## 19. Video

Video link: **to be added once the video is uploaded.** The 5–10 minute video explains the system design, the timer and watchdog demonstrations and the results above; the narration script follows the order of Sections 1–16.

---

## 20. Repository layout

```text
rtl/            14 Verilog files: dsd8_top, dsd8_cpu, prog_counter, instr_memory, instr_decoder,
                register_file, alu, flags_reg, data_memory, control_unit, io_bus,
                timer (standard 8-bit), timer16 (ours), watchdog_timer (ours)
tb/             unit and system testbenches, supplied harness tb_dsd8.v
tests/          conformance/ : sample01..sample06 assembly programs
examples/       timer_demo.asm, timer_demo.lst
tools/          dsd8asm.py (assembler), dsd8sim.py (golden simulator)   [supplied]
sim/            peripherals.v: UART, timer, SLOW_ECHO models            [supplied]
scripts/        run_unit_tests.py, run_conformance.py, lint.sh, view_waveform.py, install_hooks.sh
doc/            diagrams (SVG), report and bug-log templates, img/ (overview, timer, watchdog figures)
documentation/  watchdog notes and presentation visuals
evidence/       archived traces and the attempted-run log
githooks/       pre-push hook          Makefile, run_tests.py/.bat/.ps1
fixes/          corrected files from the final verification run (see Section 18)
```
