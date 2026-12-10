# DSD-8 Processor — Team Bit Builders

**An 8-bit Harvard microprocessor in Verilog, extended with a 16-bit programmable timer and a watchdog counter on the I/O bus**

Digital System Design · End-of-semester project · Sukkur IBA University

| Member | Role | Owns (frozen spec modules) |
|---|---|---|
| **Shiffa Munir** (A) | fetch path | `prog_counter`, `instr_memory`, `instr_decoder` |
| **Aliza Fazal** (B) | datapath | `register_file`, `alu`, `flags_reg` |
| **Noshaba Parveen** (C) | control and I/O | `data_memory`, `control_unit`, `io_bus` |

![DSD-8 system overview](doc/img/system-overview.png)

*How to read it:* the CPU is at the top. The I/O bus is the only path to the two peripherals we added. The left branch is the **timer** (counts up, measures time). The right branch is the **watchdog** (counts down, detects a hung program, lights LED 7 and can reset the CPU). The instruction set was not changed: both peripherals are reached with ordinary `IN` / `OUT`.

---

## Project status at a glance

Every row says where the evidence comes from. **Reported** = a result recorded by the team from running the repository's scripts (re-run it with the command shown). **Reviewed** = established by reading the RTL, not by running it. **Pending** = not yet done; no claim is made.

| Item | Command | Result | Evidence |
|---|---|---|---|
| Unit testbenches | `make test` | 11 / 11 pass | Reported |
| Conformance (8 sample programs vs golden simulator) | `make conformance` | 4 / 8 pass; the 4 failures are peripheral reads the supplied golden model does not know (Section 13) | Reported; cause confirmed by Reviewed |
| Measured CPI over the 8 programs | cycle count from reset release to `halted` | 1.0001 (cycles = retired + 1 on every program) | Reported; consistent with RTL (Section 14) |
| Constrained-random ALU test (10 000 pairs) | part of `tb_alu_example.v` | present in the file; per-corner coverage counts are **not printed** yet | Reviewed |
| Lint | `make lint` | not recorded | Pending |
| Official T01–T40 conformance suite | — | not in our files | Pending |
| Partner-team design review | — | not held when this was written | Pending |
| FPGA timing, area | — | not run; no clock-frequency claim is made | Pending |

> **Source of truth.** Where an older note disagrees with the RTL in `rtl/`, the RTL wins. Older drafts of this project described the timer at ports `0x44–0x48` with a prescaler, or as an 8-bit timer. The RTL in this repository has a **16-bit timer at ports `0x30–0x32`** (no prescaler). This README follows the RTL.

---

## Contents

1. [Team and delegation of tasks](#1-team-and-delegation-of-tasks)
2. [Project implementation Gantt chart](#2-project-implementation-gantt-chart)
3. [Tools used](#3-tools-used)
4. [Introduction and the DSD-8 instruction set](#4-introduction-and-the-dsd-8-instruction-set)
5. [System design requirements (R1–R25)](#5-system-design-requirements-r1r25)
6. [System architecture](#6-system-architecture)
7. [Instruction execution, timing and the retirement trace](#7-instruction-execution-timing-and-the-retirement-trace)
8. [Our additional part: 16-bit timer and watchdog counter](#8-our-additional-part-16-bit-timer-and-watchdog-counter)
9. [Process of development](#9-process-of-development)
10. [Module-by-module implementation and integration](#10-module-by-module-implementation-and-integration)
11. [Reported bugs and how they were resolved](#11-reported-bugs-and-how-they-were-resolved)
12. [Testbench design strategy](#12-testbench-design-strategy)
13. [Performance on our testbenches and on others'](#13-performance-on-our-testbenches-and-on-others)
14. [CPI, bottlenecks and possible design improvements](#14-cpi-bottlenecks-and-possible-design-improvements)
15. [Key takeaways, challenges and lessons learned](#15-key-takeaways-challenges-and-lessons-learned)
16. [Known limitations and open items](#16-known-limitations-and-open-items)
17. [References](#17-references)
18. [How to run everything](#18-how-to-run-everything)
19. [Video](#19-video)
20. [Repository layout](#20-repository-layout)

---

## 1. Team and delegation of tasks

**Table 1.1 — Who owns what.** *How to read it:* one row per member. Column 2 is the set of frozen specification modules the member owns and is examined on (spec §4.2). Column 3 is the member's part of the additional work. Column 4 is verification and documents.

| Member | Spec modules (RTL + unit testbench) | Additional part | Verification and documents |
|---|---|---|---|
| **A · Shiffa Munir** | `prog_counter`, `instr_memory`, `instr_decoder` | 16-bit `timer.v`, `tb_timer.v` | `tb_prog_counter`, `tb_instr_decoder`; `sample06_timer16`, `sample07_timer_overflow`; `documentation/README_TIMER.md` |
| **B · Aliza Fazal** | `register_file`, `alu`, `flags_reg` | `watchdog_timer.v`, `tb_watchdog_timer.v` | `tb_register_file`, `tb_alu_example`, `tb_flags_reg`; `sample04_watchdog_normal`, `sample05_watchdog_hang`, `sample08_flags_carry`; `documentation/README_WATCHDOG.md` |
| **C · Noshaba Parveen** | `data_memory`, `control_unit`, `io_bus` | `io_bus` decode for `0x30–0x32` and `0x50–0x55`; `dsd8_top` watchdog-reset path and LED 7 | `tb_data_memory`, `tb_control_unit`, `tb_io_bus`, `tb_dsd8_top_watchdog`; `Makefile`, `scripts/lint.sh`, CI, pre-push hook; `index.html` |
| **All** | `dsd8_cpu`, `dsd8_top` integration | — | conformance runs, bug log, report, video |

**Figure 1.1 — Team Bit Builders and the three parts of the project.** *How to read it:* the project title branches into the base processor, which is the frozen DSD-8 specification, and our two additional features, the timer and the watchdog.

![Team Bit Builders: base CPU, timer and watchdog](doc/img/team-overview.png)

> Example: the base CPU is what every team builds; the timer and the watchdog are what makes our design different.

> The A/B/C module split follows the course specification. The split of the additional part follows the same lines (C owns `io_bus`, so C owns the port decode and the top-level wiring). **Confirm each row against `git log --author` before submission**; the repository archive we hold contains no Git history, so authorship is stated from the ownership agreement, not from commits.

**Working agreement** (`CONTRIBUTING.md`):

- One branch per module or feature, then a pull request into `main`.
- A pull request touching a member's module needs that member's approval (CODEOWNERS).
- `./scripts/install_hooks.sh` installs a pre-push hook that runs `make lint && make test`.
- Lint and unit tests gate a merge in CI; conformance reports without gating an ordinary pull request.
- Every bug is logged with an honest *found by* field (`doc/bug_log_template.md`).

---

## 2. Project implementation Gantt chart

**Figure 2.1 — Implementation schedule by course week, aligned to the specification milestones (M1 end of W11 … M6 in W16).** *How to read it:* one row per task, read left to right; sections show the owner. Bars show course weeks, **not calendar dates**. This is a reconstructed plan, not a timesheet.

```mermaid
gantt
title DSD-8 implementation by course week
dateFormat X
axisFormat ""
section A - Shiffa
prog_counter, instr_memory, instr_decoder + unit TBs :a1, 0, 2w
Core fetching, trace format (M3)                     :a2, 1209600, 1w
16-bit timer RTL + tb_timer + timer samples          :a3, 1814400, 2w
section B - Aliza
register_file, alu, flags_reg + unit TBs             :b1, 0, 2w
Watchdog RTL + testbench + watchdog samples          :b2, 1814400, 2w
section C - Noshaba
data_memory, control_unit, io_bus + unit TBs         :c1, 0, 3w
I/O decode, top wiring, system TB, CI and hooks      :c2, 1814400, 2w
section Whole team
M1 ownership, control table, repo + CI               :m1, 0, 1w
M2 ALU, regfile, decoder with TBs                    :m2, 604800, 1w
M3 core integrated, bring-up                         :m3, 1209600, 1w
M4 programs passing, bug log                         :m4, 1814400, 1w
M5 conformance + verification report                 :m5, 2419200, 1w
M6 demo, report, oral defence                        :m6, 3024000, 1w
```

> Example: the timer bar starts after core integration (M3) because a timer is only useful once the base CPU matches the golden trace.

| Milestone | Required by the specification | Our evidence |
|---|---|---|
| M1 | team, ownership, control-signal table, repository with CI | `CONTRIBUTING.md`, templates in `doc/` |
| M2 | `alu`, `register_file`, `instr_decoder` with self-checking testbenches | `tb_alu_example.v`, `tb_register_file.v`, `tb_instr_decoder.v` |
| M3 | core integrated, trace in the correct format | `dsd8_cpu.v`, harness `tb_dsd8.v` |
| M4 | instruction groups passing, bug log populated | [Section 11](#11-reported-bugs-and-how-they-were-resolved) |
| M5 | conformance passing, verification report, partner review | [Section 13](#13-performance-on-our-testbenches-and-on-others) — official suite and partner review **pending** |
| M6 | repository, report, demonstration, oral defence | this README, the video, `index.html` |

---

## 3. Tools used

**Figure 3.1 — The tool flow.** *How to read it:* left to right; each box names a tool and what it produces.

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

| Tool | Used for | Why |
|---|---|---|
| **Visual Studio Code** | editing Verilog, assembly, Python, Markdown; Git | one editor for every file type |
| **Icarus Verilog 12** (`iverilog`, `vvp`) | compiling and simulating every testbench and the conformance harness | free, scriptable from Python, identical locally and in CI |
| **GTKWave** | viewing VCD waveforms; layouts `cpu_waveform.gtkw`, `fibonacci_waveform.gtkw` | opens Icarus dumps directly |
| **Verilator** (`--lint-only -Wall`) | static checks via `scripts/lint.sh` | finds width, unused-signal and latch problems simulation misses |
| **Python 3** | `tools/dsd8asm.py`, `tools/dsd8sim.py`, `scripts/run_unit_tests.py`, `scripts/run_conformance.py` | the supplied tools are Python |
| **Make** | `make lint`, `make test`, `make conformance`, `make all` | one command per check |
| **Git + GitHub** | version control, pull requests, CODEOWNERS, pre-push hook, CI | course workflow |
| **ModelSim, EDA Playground** | **not used** | Icarus runs offline, is scriptable and runs unchanged in CI; this mattered more to us than a graphical or browser tool |

---

## 4. Introduction and the DSD-8 instruction set

DSD-8 is an educational 8-bit Harvard processor defined by the course specification. The architecture is frozen: the instruction set, encodings, register model, memory sizes, module names and ports, the I/O protocol and the trace format are identical for every team. Our job was to implement it, prove it matches a golden reference instruction for instruction, and then add something useful.

**Our additional part** answers a practical embedded-systems question: how does a controller *measure time*, and how does it *recover when its own software hangs*? The answer is two peripherals on the I/O bus with no change to the ISA:

- a **16-bit programmable timer** (up-counter with enable, clear, sticky overflow and a coherent two-byte read);
- a **watchdog counter** (down-counter with prescaler, key-protected kick, sticky expiry, LED alarm and optional CPU reset).

| Property | Value |
|---|---|
| Data width / instruction width | 8 bits / 16 bits, every instruction one word |
| Registers | R0–R7, 8 bits each; none is special (R0 is not zero) |
| Program counter | 9 bits, 512 instruction words |
| Instruction memory | 512 × 16, read-only, loaded with `$readmemh` |
| Data memory | 256 × 8 |
| I/O | 256 ports, separate address space, reached only by `IN` / `OUT` |
| Flags | Z, N, C, V |
| Stack / calls | none |

**Why Harvard, and why separate I/O?** Separate instruction and data memories mean a fetch never competes with a load or store. A separate I/O space means adding a peripheral never disturbs the data memory map. This is exactly why the timer and watchdog could be added without touching the ISA.

**Figure 4.1 — 8-bit processing and the Harvard architecture.** *How to read it:* the CPU core talks to the instruction memory along one path and to the data memory along a separate path. The row of eight boxes shows that every data value is 8 bits wide.

![Conceptual Harvard architecture](doc/img/harvard-architecture.png)

> Example: while `LD R5, [R3]` reads data memory, the next instruction can already be read from instruction memory, because the two never share a path. This is a conceptual diagram, not a signal-level drawing.

### Instruction formats

| Format | 15–12 | 11–9 | 8–0 | Used by |
|---|---|---|---|---|
| R | opcode | rd | rs1 (8:6), rs2 (5:3), reserved 000 | ADD SUB AND OR XOR SHL SHR CMP |
| I | opcode | rd | 0, imm8 (7:0) | LDI |
| M | opcode | rd (data for ST) | rs1 (8:6) = address, reserved | LD, ST |
| J | opcode | cond | addr9 (8:0) | JMP, Bcc |
| P | opcode | rd / rs | dir (8), port (7:0) | IN (dir 0), OUT (dir 1) |

| Op | Mnemonic | Operation | Op | Mnemonic | Operation |
|---|---|---|---|---|---|
| 0 | NOP | nothing | 8 | XOR | rd ← rs1 ^ rs2 |
| 1 | LDI | rd ← imm8 | 9 | SHL | rd ← rs1 << 1, C = old bit 7 |
| 2 | LD | rd ← DMEM[R[rs1]] | A | SHR | rd ← rs1 >> 1 (logical), C = old bit 0 |
| 3 | ST | DMEM[R[rs1]] ← R[rd] | B | CMP | flags of rs1 − rs2, no write |
| 4 | ADD | rd ← rs1 + rs2 | C | JMP | PC ← addr9 |
| 5 | SUB | rd ← rs1 − rs2 | D | Bcc | if cond then PC ← addr9 |
| 6 | AND | rd ← rs1 & rs2 | E | IN / OUT | port ↔ register, waits for `io_ready` |
| 7 | OR | rd ← rs1 \| rs2 | F | HLT | stop, assert `halted` |

Branch conditions (`Bcc`): `000 BEQ Z=1`, `001 BNE Z=0`, `010 BCS C=1`, `011 BCC C=0`, `100 BMI N=1`, `101 BPL N=0`, `110 BVS V=1`, `111 BVC V=0`.

**Flags.** Only ADD, SUB, AND, OR, XOR, SHL, SHR and CMP change them. **After SUB or CMP, C = 1 means no borrow** (so `BCS` means unsigned ≥). `LDI`, `LD`, `ST`, `IN`, `OUT`, jumps, branches, `NOP` and `HLT` leave all four flags unchanged.

### Encoding examples (re-checked with `tools/dsd8asm.py`)

| Assembly | Hex | Fields | What the hardware does |
|---|---|---|---|
| `LDI R2, 13` | `140D` | `0001 010 0 00001101` | R2 ← 0x0D |
| `ADD R3, R3, R1` | `46C8` | `0100 011 011 001 000` | R3 ← R3 + R1, all flags written |
| `LD R5, [R3]` | `2AC0` | `0010 101 011 000000` | R5 ← DMEM[R3] |
| `ST [R3], R0` | `30C0` | `0011 000 011 000000` | DMEM[R3] ← R0 |
| `CMP R2, R5` | `B0A8` | `1011 000 010 101 000` | flags ← R2 − R5, no register write |
| `JMP 0x004` | `C004` | `1100 000 000000100` | PC ← 4 |
| `BCC 0x011` | `D611` | `1101 011 000010001` | branch if C = 0 |
| `IN R1, 0x22` | `E222` | `1110 001 0 00100010` | R1 ← port 0x22 |
| `OUT 0x02, R3` | `E702` | `1110 011 1 00000010` | port 0x02 ← R3 |
| `HLT` | `F000` | `1111 000 0 00000000` | stop |
| `OUT 0x31, R1` | `E331` | `1110 001 1 00110001` | timer control ← R1 |
| `IN R4, 0x30` | `E830` | `1110 100 0 00110000` | R4 ← timer low byte (snapshots high byte) |
| `OUT 0x53, R3` | `E753` | `1110 011 1 01010011` | watchdog kick ← R3 |
| `IN R7, 0x54` | `EE54` | `1110 111 0 01010100` | R7 ← watchdog status |

---

## 5. System design requirements (R1–R25)

The specification's numbered requirements, with our honest status. *Met* means the behaviour is present in the RTL and exercised by at least one test we ran. *Reviewed* means found by reading code only.

| Req | Requirement in brief | Where / how | Status |
|---|---|---|---|
| R1–R2 | Eight general registers; R0 not special | `regs[]` in `dsd8_cpu`; `register_file` | Met |
| R3 | Exactly eight instructions change flags | flag writes only in ALU and CMP cases of `dsd8_cpu` | Met (`sample08_flags_carry`) |
| R4–R5 | IMEM 512×16 read-only; DMEM 256×8 | `instr_memory` (`$readmemh`); `dmem[]` | Met |
| R6, R16 | Reset clears registers, flags, PC, **and all data memory** | registers/flags/PC cleared on `rst_n`; data memory cleared by an `initial` block only | **Partial** — a later reset (including a watchdog reset) does not clear data memory |
| R7 | Synchronous active-low reset | `if (!rst_n)` in clocked blocks | Met |
| R8–R9 | HLT stops execution; nothing changes afterwards | `halt_pending`, `halted_r` | **Partial** — PC steps one past HLT (Reviewed; not visible in the trace) |
| R10 | Reserved bits assembled as zero | `tools/dsd8asm.py` | Met (supplied tool) |
| R11, R19 | IN/OUT honour `io_ready`; hold request, change no state while waiting | execute block runs IN/OUT only when `io_ready` is high | Met in the harness; stall exercised through SLOW_ECHO |
| R12 | Required module and port names | all eleven spec modules exist with frozen ports | Met by name; **not all are instantiated** (see §6) |
| R13, R22 | In-order retirement, one trace line per instruction, HLT included | registered `retire_*` record | Met (trace diffs) |
| R14 | Register reads combinational; same-cycle read returns old value | `register_file` | Met (`tb_register_file`) |
| R15 | One 9-bit adder for ADD/SUB; C = no borrow | `alu.v` (`sub9`), core uses 9-bit sum | Met |
| R17–R18 | Branch from cond and flags; ST data from `rd` | `case (cond)`, `regs[rd]` for ST | Met |
| R20–R21 | Unmapped ports read 0x00, writes discarded, no port stalls forever | `io_bus` default for ports below 0x40 | **Partial** — see Section 16 item L6 |
| R23 | Unused trace fields forced to zero | trace registers cleared each instruction | Met |
| R24 | Unit test per module; random ALU test ≥ 10 000 pairs, all 8 ops | 11 unit testbenches; random loop in `tb_alu_example.v` | Met for the random loop; per-module test for `control_unit` does not cover the integrated core |
| R25 | Corner operands 0x00, 0x01, 0x7F, 0x80, 0xFF as both operands, **reported as coverage** | corners are driven (against constant 0x01, ADD and SUB only); **no coverage counters are printed** | **Partial** |

---

## 6. System architecture

**Figure 6.1 — Module hierarchy as actually instantiated in `rtl/`.** *How to read it:* each box is instantiated by the box above it. Dashed arrows are signals, not instances.

```mermaid
flowchart TD
    TOP[dsd8_top<br/>board top: clk, switches, buttons, LEDs, 7-seg, halted]
    TOP --> CPU[dsd8_cpu<br/>fetch, decode, execute, write-back,<br/>retire trace, IN/OUT wait]
    TOP --> IMEM[instr_memory<br/>512 x 16 ROM, combinational read]
    TOP --> BUS[io_bus<br/>port decode + io_ready]
    BUS --> TMR[timer<br/>16-bit, ports 0x30-0x32]
    BUS --> WD[watchdog_timer<br/>ports 0x50-0x55]
    WD -. reset_req .-> TOP
    WD -. expired .-> LED[LED 7]
    BUS -. periph_* forwarded .-> PER[UART, SLOW_ECHO<br/>sim/peripherals.v, harness only]
```

**Standalone modules.** `prog_counter`, `instr_decoder`, `register_file`, `alu`, `flags_reg`, `data_memory` and `control_unit` exist in `rtl/` with the frozen port lists and each has a passing unit testbench. **The integrated `dsd8_cpu` implements the same behaviour inside one clocked block and does not instantiate them** (design decision D2, limitation L1).

**Figure 6.2 — Functional blocks inside the base processor.** *How to read it:* the program counter and decoder feed the control unit, which steers the register file, ALU, flags and data memory. This is the specification's block view of the CPU.

![Functional blocks of the DSD-8 CPU core](doc/img/cpu-core-blocks.png)

> Example: for `ADD R3, R3, R1`, the decoder splits the word, the register file supplies R3 and R1, the ALU adds them, and the result and flags are written back.

> **Reading note.** This is a simplified functional view, not the RTL hierarchy. In our implementation these blocks are performed **inside the single clocked block of `dsd8_cpu`** (Figure 6.1 and limitation L1), not by separate instances. Also, the I/O interface is reached through the `io_bus`, a separate address space, not through data memory; the figure draws them side by side only for layout.

**Datapath summary (single-edge core).**

1. `pc` drives `imem_addr`; `instr_memory` returns `imem_data` combinationally.
2. On the rising clock edge the core decodes the word, reads `regs[rs1]` and `regs[rs2]`, computes the ALU result, flags and next PC, and writes the register, data memory and PC together.
3. A registered **retire record** (pc, ir, write data, flags) is captured at the same edge and `retire_r` goes high for one cycle.
4. For `IN` / `OUT`, `io_rd` / `io_wr` are raised combinationally from the instruction. The core commits only on an edge where `io_ready = 1`; otherwise it stalls with PC, registers and flags unchanged.

**Peripheral glue in `dsd8_top`.**

```verilog
wire cpu_rst_n = rst_n & (~wd_reset_req);                    // watchdog can reset the CPU only
assign leds    = {bus_leds[7] | wd_expired, bus_leds[6:0]};  // LED 7 = software bit OR alarm
```

`io_bus` and the peripherals use the plain `rst_n`, so a watchdog reset restarts the CPU while the watchdog keeps supervising.

**Port map as implemented.**

| Port | Name | Access | Function |
|---|---|---|---|
| `0x00` | SWITCHES | R | eight slide switches |
| `0x01` | BUTTONS | R | `{000, btnU, btnD, btnL, btnR, btnC}` |
| `0x02` | LEDS | W | eight LEDs (bit 7 is also driven by the watchdog alarm) |
| `0x10` / `0x11` | SEG_VALUE / SEG_ENABLE | W | seven-segment value and digit enables |
| `0x20–0x22`, `0x40` | UART, SLOW_ECHO | R/W | reference models in `sim/peripherals.v` (harness only; the board top ties these off) |
| `0x30` | TIMER_COUNT | R | timer low byte (snapshots the high byte) |
| `0x31` | TIMER_CTRL / STATUS | W / R | control write; status read (**extension of the standard map**) |
| `0x32` | TIMER_HIGH | R | snapshot high byte (**extension**) |
| `0x50–0x55` | WD_CTRL … WD_COUNT | R/W | watchdog registers (Section 8) |

---

## 7. Instruction execution, timing and the retirement trace

In our core an instruction is fetched, executed and committed on **one rising clock edge**. The ROM read is combinational, so the instruction is on `imem_data` before the edge.

**Figure 7.1 — The life of an instruction.**

| Stage | What happens | Where |
|---|---|---|
| Fetch | `imem_addr = pc`; `imem_data` appears combinationally | `instr_memory` |
| Decode | opcode `[15:12]`, `rd`/`cond` `[11:9]`, `rs1` `[8:6]`, `rs2` `[5:3]`, `imm8`/`port` `[7:0]`, `addr9` `[8:0]` | `dsd8_cpu` |
| Operand select | `a = regs[rs1]`, `b = regs[rs2]` (ST data and OUT data come from `rd`) | `dsd8_cpu` |
| Execute | ALU result, flags, branch decision | `dsd8_cpu` |
| Memory / I/O | `dmem` write, or `IN`/`OUT` through `io_bus` | `dsd8_cpu`, `io_bus` |
| Write-back | register, flags, PC updated at the edge | `dsd8_cpu` |
| Retire | trace record valid next cycle with `retire = 1` | `dsd8_cpu` |

### Worked example — the start of the multiply program

These are the first lines of the golden trace for `sample01_multiply` (produced by `tools/dsd8sim.py` in this repository; the RTL trace on this program matches it per the team's conformance run).

```text
0001 000 120d 1 1 0d 0 00 00 0000    LDI R1, 13
0002 001 1407 1 2 07 0 00 00 0000    LDI R2, 7
0003 002 1600 1 3 00 0 00 00 0000    LDI R3, 0
0004 003 1801 1 4 01 0 00 00 0000    LDI R4, 1
0005 004 1a00 1 5 00 0 00 00 0000    LDI R5, 0
0006 005 b0a8 0 0 00 0 00 00 0010    CMP R2, R5
0007 006 d00a 0 0 00 0 00 00 0010    BEQ DONE   (not taken)
0008 007 46c8 1 3 0d 0 00 00 0000    ADD R3, R3, R1
```

**Reading line 6 (the best single self-check).** `CMP R2, R5` compares 7 with 0. It writes no register and no memory, so fields 4–9 are zero. Flags `0010` mean Z=0, N=0, **C=1** (7 ≥ 0, no borrow), V=0. A CPU that writes a register here, or reports C=0, has a classic DSD-8 bug.

**Figure 7.2 — `ADD R3, R3, R1` at PC 0x007.**

| Cycle | `pc` | `imem_data` | Register read | ALU | At the end of the cycle |
|---|---|---|---|---|---|
| n | 007 | `46C8` | R3 = 00, R1 = 0D | 00 + 0D = 0D, flags 0000 | R3 ← 0D, flags ← 0000, PC ← 008, retire record captured |
| n+1 | 008 | next | — | — | `retire` high → line `0008 007 46c8 1 3 0d 0 00 00 0000` |

**Figure 7.3 — `CMP` then branch.**

| Instruction | PC | Effect | Flags afterwards |
|---|---|---|---|
| `CMP R2, R5` (`B0A8`) | 005 | 7 − 0, no register written | `0010` |
| `BEQ DONE` (`D00A`) | 006 | Z = 0, not taken, PC ← 007 | `0010` (unchanged) |
| `ADD R3, R3, R1` (`46C8`) | 007 | R3 ← 0D | `0000` |

**Figure 7.4 — `IN` / `OUT` and the `io_ready` handshake.**

| `io_ready` at the edge | What the CPU does |
|---|---|
| 1 | commit: for `IN`, `R[rd] ← io_rdata`; PC ← PC + 1; `retire` follows |
| 0 | **stall**: PC, registers, flags unchanged; request and data held; no `retire` |

The timer and watchdog always answer `io_ready = 1`, so their `IN` / `OUT` take one clock. SLOW_ECHO (port `0x40`) holds the CPU for 0–7 extra cycles. Timing drawings are in `docs/timing/` (`cpu.svg`, `io.svg`, `snapshot.svg`, `rollover.svg`, `prescaler.svg`, `watchdog.svg`); they are conceptual drawings, not simulator captures.

**Figure 7.5 — `HLT`.** Cycle n: HLT commits, the trace line is written, `halt_pending` is set. Cycle n+1: `halted` asserts and no further instruction retires. **This is why every program takes `retired + 1` cycles.**

### Retirement trace format

Ten space-separated fields per retired instruction: `seq` (`%04d`), `pc` (`%03x`), `ir` (`%04x`), `rf_we`, `rf_addr`, `rf_data` (`%02x`), `mem_we`, `mem_addr`, `mem_data`, and flags `ZNCV`. Fields of a disabled write are zero. A line with a memory write (from `sample03_fibonacci` style stores) looks like `NNNN PPP 30c0 0 0 00 1 AA DD ZNCV`. The supplied harness and golden model both print hex in **lower case** (the specification text shows upper case; the comparison is textual, so both sides must agree, and they do).

---

## 8. Our additional part: 16-bit timer and watchdog counter

Both peripherals sit on the **I/O bus**; software reaches them with `IN` and `OUT`. Together they give the processor two abilities it did not have: *waiting a known time* and *surviving its own bugs*.

### 8.1 The 16-bit programmable timer (up-counter)

![Timer up-counter](doc/img/timer-upcounter.png)

*How to read it:* x axis = clock cycles, y axis = count; one step per enabled clock.

**Figure 8.1 — The 16-bit timer and its three ports.** *How to read it:* the CPU reaches the up-counter (0x0000 to 0xFFFF) through the I/O bus. Port `0x30` returns the low byte, port `0x31` is control and status, and port `0x32` returns the saved high byte.

![16-bit timer: count, control and read](doc/img/timer-registers.png)

> Example: reading `0x30` returns the low byte and, in the same instant, saves the high byte; reading `0x32` next returns that saved byte, so the 16-bit value is consistent. This matches `rtl/timer.v`.

| Port | Access | Function |
|---|---|---|
| `0x30` | read | **low** byte of the count. The same read **saves the high byte** into a snapshot register |
| `0x31` | write | control: bit 0 enable (0 = pause), bit 1 clear the count to 0x0000, bit 2 clear the sticky overflow flag |
| `0x31` | read | status: bit 0 enabled, bit 1 sticky overflow flag |
| `0x32` | read | the **high** byte saved by the last read of `0x30` |

**Behaviour (from `rtl/timer.v`).**

- Width 16 bits; the count rises by 1 on every clock while enabled. **There is no prescaler.**
- A control write has priority over counting in the cycle of the write (the count neither increments nor wraps that cycle).
- Overflow: when the count passes `0xFFFF → 0x0000` the sticky flag (status bit 1) is set. An internal one-clock `overflow` pulse also fires the cycle after the wrap.
- `ready` is always 1: the timer never stalls the CPU.
- Reset: count 0, disabled, flag clear.

**Coherent two-byte read.** An 8-bit bus cannot read 16 bits at once, and the counter keeps running between two `IN` instructions. Reading the low byte therefore snapshots the high byte:

```asm
IN  R4, 0x30     ; low byte now, high byte saved at this instant
IN  R5, 0x32     ; the saved high byte -> (R5:R4) is a consistent value
```

| Quantity | Value |
|---|---|
| Counter range | 65 536 counts |
| Time to overflow | 65 536 clocks = 655.36 µs at an assumed 100 MHz (not timing-closed) |
| Resolution | 1 clock |

**Timer demo** (`tests/conformance/sample06_timer16.asm`): clear and start with `OUT 0x31` (value 3), spin 256 loop iterations so the high byte passes 0x01, read `0x30` then `0x32`, pause, read status.

### 8.2 The watchdog counter (down-counter)

![Watchdog down-counter](doc/img/watchdog-downcounter.png)

*How to read it:* the count falls each tick; a green mark is a kick that reloads it; the red dot is the timeout.

| Port | Register | Access | Function |
|---|---|---|---|
| `0x50` | `WD_CTRL` | R/W | bit 0 enable; bit 1 reset the CPU on expiry |
| `0x51` | `WD_RELOAD` | R/W | down-counter reload value |
| `0x52` | `WD_PRESC` | R/W | prescaler reload (one count per `PRESC + 1` clocks) |
| `0x53` | `WD_KICK` | W | write **`0xA5`** to reload both counters; **any other value is ignored** |
| `0x54` | `WD_STATUS` | R/W | read: bit 0 expired (sticky), bit 1 enabled. Any write clears the expired flag |
| `0x55` | `WD_COUNT` | R | live down-counter value |

**Timeout = (RELOAD + 1) × (PRESC + 1) clock cycles** (plus one cycle of register delay).

| Setting | RELOAD | PRESC | Timeout |
|---|---|---|---|
| `sample04_watchdog_normal` | 15 | 3 | 16 × 4 = **64 cycles** |
| `sample05_watchdog_hang` | 2 | 1 | 3 × 2 = **6 cycles** |
| Maximum | 255 | 255 | 65 536 cycles = **655.36 µs at 100 MHz** |

> A 10 ms timeout is **not reachable** with 8-bit registers at 100 MHz. See improvements in Section 14.

**Normal operation, step by step.**

1. Firmware writes `RELOAD` (`OUT 0x51`) and `PRESC` (`OUT 0x52`). While the watchdog is disabled these also preload the counters.
2. `OUT 0x50` with bit 0 set enables it; the counters load on the disabled→enabled transition.
3. Each prescaler underflow decrements the down-counter.
4. Before the count reaches 0, firmware writes `0xA5` to `0x53`. Both counters reload; the count restarts.
5. A valid kick **wins** over a timeout in the same clock (no false alarm).

**Missed-service scenario.**

1. Firmware stops kicking (it is hung, or the kick value is wrong — a write of anything but `0xA5` is ignored).
2. The counter runs to 0, then the next tick finds it at 0: `expired` latches (**sticky**) and **LED 7 lights**.
3. If `WD_CTRL` bit 1 is set, `reset_req` pulses high for **one cycle**. `dsd8_top` drives `cpu_rst_n = rst_n & ~wd_reset_req`, so the CPU restarts at PC 0 with registers and flags cleared.
4. The watchdog is **not** reset by its own pulse: it reloads and keeps supervising, and `expired` stays set until firmware writes to `0x54`. If the restarted program does not kick again, it will reset the CPU again after another full timeout.

**Demonstration programs** (`tests/conformance/`): `sample04_watchdog_normal` configures RELOAD 15, PRESC 3, enables, kicks in a loop and reads status; the reported result is R7 = `0x02` (enabled, never expired), LED 7 off. `sample05_watchdog_hang` configures RELOAD 2, PRESC 1, kicks once, then loops 20 times without kicking; R7 = `0x03` (enabled and expired), LED 7 lit. Same hardware, same loop; the only difference is whether software kept proving it was alive.

**Demo page.** Open `index.html` for an interactive cycle stepper and watchdog/timer simulators. These are educational behavioural models, **not** HDL simulation results.

---

## 9. Process of development

```mermaid
flowchart TD
    A[Specification] --> B[M1: ownership, control table,<br/>repository + CI]
    B --> C[M2-M3: each module<br/>+ its own testbench]
    C --> D[M3: integrate the core,<br/>match the golden trace]
    D --> E[M4-M5: conformance programs<br/>vs golden model]
    E --> F[Extension: timer, then watchdog,<br/>each with unit + system testbench]
    F --> G[M6: demo, reports, video]
```

We followed the bring-up order the specification recommends, one new path at a time, so the first failing trace line points at the newest logic:

1. **NOP** — fetch, PC and trace only
2. **LDI** — register write-back
3. **JMP** — branch path into the PC
4. ALU instructions and flags
5. `LD` / `ST`
6. Conditional branches
7. `IN` / `OUT` and the `io_ready` handshake
8. Whole programs (multiply, popcount, Fibonacci)
9. **Then** the timer and the watchdog

**Debugging method.** Every program writes a ten-field retire trace that is diffed against `tools/dsd8sim.py`. The runner prints the first differing line; only then do we open a waveform, and only at that instruction.

---

## 10. Module-by-module implementation and integration

| File | Owner | Role | Test |
|---|---|---|---|
| `prog_counter.v` | A | 9-bit PC: increment, load, hold, reset | `tb_prog_counter` |
| `instr_memory.v` | A | 512×16 ROM, `$readmemh(IMAGE)`, combinational read | every program run |
| `instr_decoder.v` | A | pure bit-slicing of the instruction word | `tb_instr_decoder` |
| `register_file.v` | B | 8×8, two combinational reads, one write | `tb_register_file` |
| `alu.v` | B | arithmetic, logic, shifts, flags; one 9-bit adder | `tb_alu_example` |
| `flags_reg.v` | B | Z N C V register with write enable | `tb_flags_reg` |
| `data_memory.v` | C | 256×8, combinational read, clocked write | `tb_data_memory` |
| `control_unit.v` | C | standalone control signals and branch decision | `tb_control_unit` |
| `io_bus.v` | C | port decode, `io_ready` mux, LED / 7-seg registers, routes timer and watchdog | `tb_io_bus`, `tb_dsd8_top_watchdog` |
| `dsd8_cpu.v` | shared | integrated core and the `retire_*` interface | every conformance program |
| `dsd8_top.v` | shared | board top: CPU, ROM, bus, watchdog reset path, LED 7 | `tb_dsd8_top_watchdog` |
| `timer.v` | A | 16-bit timer, snapshot, sticky overflow | `tb_timer` |
| `watchdog_timer.v` | B | down-counter, key, sticky expiry, reset request | `tb_watchdog_timer`, `tb_dsd8_top_watchdog` |

**Key RTL.**

*ALU — one 9-bit adder for ADD and SUB* (`rtl/alu.v`); the carry out of `sub9` means "no borrow":

```verilog
assign add9 = {1'b0, a} + {1'b0, b};
assign sub9 = {1'b0, a} + {1'b0, ~b} + 9'h001;   // C = sub9[8] = no borrow
```

*Timer — coherent 16-bit read* (`rtl/timer.v`):

```verilog
if (rd && port == 8'h30) hi_shadow <= timer_count[15:8];   // low-byte read saves the high byte
...
8'h30: rdata = timer_count[7:0];
8'h32: rdata = hi_shadow;
```

*Watchdog — key and priority* (`rtl/watchdog_timer.v`):

```verilog
wire valid_kick = (io_wr && (io_port == 8'h53) && (io_wdata == KICK_KEY));  // KICK_KEY = 8'hA5
if (valid_kick) begin down_count <= reload_reg; presc_count <= presc_reg; end   // kick wins
else if (ctrl_reg[0]) begin ... end
```

**Gradual integration.** Unit testbenches for the base modules → the core against the golden trace → timer unit bench → watchdog unit bench → the full top with CPU, ROM and bus (`tb_dsd8_top_watchdog`).

---

## 11. Reported bugs and how they were resolved

The Git history was not available when this table was written, so **no commit hashes or time costs are recorded**. Fill in the commit IDs from `git log` before submission. *Found by* values: unit test, conformance diff, build, review, inspection.

| # | Where | Symptom | Found by | Fix / status |
|---|---|---|---|---|
| 1 | `rtl/dsd8_cpu.v` | **ADD never set the carry flag.** `0xFF + 0x01` left C = 0, so `BCS` after an ADD went the wrong way; the first samples passed because none used carry after an ADD | directed flags program diffed against the golden trace (`sample08_flags_carry`) | sum widened to 9 bits before taking the carry; regression `sample08_flags_carry.asm` — **fixed** |
| 2 | `rtl/prog_counter.v` | **Nothing compiled** (0/11 unit tests, 0/8 programs): `'prog_counter' has already been declared`. A merge kept two copies of the module | `make test` on a fresh copy | placeholder copy deleted; afterwards 11/11 unit tests — **fixed** |
| 3 | `tools/dsd8sim.py` vs our peripherals | `sample04`–`07` differ at the first peripheral read (golden model answers 0x00 for the watchdog, returns 0 for timer status/high byte, and never advances the timer count) | `make conformance`, first differing line; confirmed by reading the golden model | **open** — needs a watchdog and 16-bit-timer model in a *copy* of the golden simulator (Section 16) |
| 4 | repository | build outputs `tb/a.out`, `rtl/watchdog_timer.v.out` committed | review | delete; add `*.out` to `.gitignore` |
| 5 | design | reading a 16-bit counter over an 8-bit bus can return a torn value | design analysis | snapshot register (D5) — **fixed by design** |
| 6 | docs | an earlier watchdog note gave a 10 ms example with PRESC = 9999, impossible with an 8-bit prescaler | review against RTL | corrected (max timeout 65 536 clocks) |
| 7 | docs | older README described `timer16.v` on ports `0x44–0x48` and said the random ALU test was missing; the RTL has `timer.v` on `0x30–0x32` and the random loop exists in `tb_alu_example.v` | review against RTL | this README corrects both |

### Example — bug #2 in detail

**Symptom.** Every testbench and conformance program failed to compile:

```text
rtl/prog_counter.v:58: error: 'prog_counter' has already been declared in this scope.
```

**Root cause.** A merge kept both versions: lines 1–40 the finished program counter, lines 41–76 the original placeholder (`pc <= pc; // TODO`). Every simulation compiles this file, so one bad file stopped the whole repository.

**Lesson.** A pre-push hook running `make test` would have caught it before it reached `main` — which is why `scripts/install_hooks.sh` exists.

### Example — bug #1 in detail

**Symptom.** `LDI R1,0xFF; LDI R2,1; ADD R3,R1,R2; BCS GOT` took the *not-taken* path. The first trace difference was at the ADD line (`C = 1` expected, `C = 0` observed).

**Root cause.** In Verilog the operands of a comparison are sized to the widest operand. `(a + b)` and `8'hff` are both 8 bits, so the sum was truncated and could never exceed `0xFF`.

**Lesson.** The standalone `alu.v` had the right 9-bit adder; the core re-implemented the arithmetic. **Duplicated logic is untested logic.**

---

## 12. Testbench design strategy

Verification is layered; a failure at a higher layer is cheap to debug because the layers below already pass.

| Layer | What | Where | How it checks |
|---|---|---|---|
| 1 Unit | one self-checking testbench per module | `tb/tb_<module>.v` | prints `TESTBENCH: PASS` / `FAIL` |
| 2 System | watchdog inside the full top (CPU, ROM, bus) | `tb/tb_dsd8_top_watchdog.v` | checks LED 7 and status |
| 3 Conformance | assemble → golden simulator → RTL via the supplied harness → compare traces | `tests/conformance/`, `scripts/run_conformance.py` | first differing line |
| 4 Regression | directed flag program | `sample08_flags_carry.asm` | trace diff |
| Static | Verilator `-Wall` | `scripts/lint.sh` | warnings |

| Unit bench | What it checks |
|---|---|
| `tb_alu_example.v` | directed results for all eight ALU operations, corner operands for ADD/SUB, then **10 000 constrained-random operand pairs** across opcodes 0x4–0xB against a behavioural reference |
| `tb_control_unit.v` | control signals and branch decisions of the **standalone** control unit |
| `tb_data_memory.v` | reset-to-zero, write then read |
| `tb_flags_reg.v` | reset, enabled update, hold |
| `tb_instr_decoder.v` | field extraction on test vectors |
| `tb_prog_counter.v` | reset, increment, branch load, hold |
| `tb_register_file.v` | reset, two reads, write, same-cycle read returns old value |
| `tb_io_bus.v` | port decode, read data, request routing, ready |
| `tb_timer.v` | count, enable/pause, clear, overflow and sticky flag, snapshot read |
| `tb_watchdog_timer.v` | register map, prescaler, kick key, expiry, sticky flag, reset pulse |
| `tb_dsd8_top_watchdog.v` | end to end: healthy loop keeps LED 7 off; hang turns it on; reset-on-expiry restarts the CPU |
| `tb_dsd8.v` | **supplied harness** (not a unit test; not modified) |

**Principles that mattered most.**

1. **The golden model is independent.** `dsd8sim.py` states the same semantics in Python, so a shared misreading of the spec is unlikely to pass silently.
2. **Test the corners, not the middle.** The carry bug lived in the one case the first programs never exercised.
3. **A clean build is a test.** A directed corner program found the carry bug; one failed compile found the duplicated module.

**What the ALU random test does and does not show.** It checks `alu.v` — the standalone module — against a reference. Because the integrated core does not instantiate `alu.v`, this does **not** by itself verify the arithmetic inside `dsd8_cpu`; that is checked only through the conformance programs. Corner operands are driven against a constant `0x01` for ADD and SUB only, and no coverage counters are printed, so R25 is only partly evidenced (Section 16, L5).

---

## 13. Performance on our testbenches and on others'

### Unit testbenches (team run: `make test`)

| Unit testbench | Result | | Unit testbench | Result |
|---|---|---|---|---|
| `tb_alu_example.v` | PASS | | `tb_io_bus.v` | PASS |
| `tb_control_unit.v` | PASS | | `tb_prog_counter.v` | PASS |
| `tb_data_memory.v` | PASS | | `tb_register_file.v` | PASS |
| `tb_dsd8_top_watchdog.v` | PASS | | `tb_timer.v` | PASS |
| `tb_flags_reg.v` | PASS | | `tb_watchdog_timer.v` | PASS |
| `tb_instr_decoder.v` | PASS | | **Total** | **11 / 11** |

### Conformance programs (team run: `make conformance`)

| Program | Result | Note |
|---|---|---|
| `sample01_multiply` | PASS | 13 × 7 → R3 = 91, LEDs `0x5B`; **51** retired (matches spec Appendix B) |
| `sample02_popcount` | PASS | R2 = 6; **44** retired (matches spec Appendix B) |
| `sample03_fibonacci` | PASS | Fibonacci stored to data memory |
| `sample04_watchdog_normal` | differs at status read | RTL returns `0x02`; golden model returns `0x00` |
| `sample05_watchdog_hang` | differs at status read | RTL returns `0x03`; golden model returns `0x00` |
| `sample06_timer16` | differs at timer read | RTL returns the real count; golden model returns `0x00` |
| `sample07_timer_overflow` | differs at timer status read | RTL returns `0x03`; golden model returns `0x00` |
| `sample08_flags_carry` | PASS | carry, overflow and SHL carry decisions |
| **Total** | **4 / 8** | the four differences are at peripheral reads, not in instruction flow |

**Why the four differ (confirmed by reading `tools/dsd8sim.py`).** The supplied golden model implements only the standard reference timer: it never increments `timer_count`, returns 0 for `0x31` and `0x32`, and has no watchdog ports at all. In the golden trace of `sample05`, the line `IN R7, 0x54` (`ee54`) therefore shows `rf_data = 00`, whereas the program's own comment expects `0x03`. The comments in `sample06` and `sample07` say the golden simulator counts one timer tick per instruction; **the supplied `dsd8sim.py` does not do this**. Closing the gap needs a model of our peripherals in a copy of the simulator (Section 16, L2).

> Earlier drafts quoted "240 / 240 saved trace records match". 240 is the retired-instruction total of `sample01`–`05` (51 + 44 + 65 + 28 + 52). We could not reproduce a match for `sample04` and `sample05` against the supplied golden model, so **we do not quote 240 / 240**.

### Tests written by others

| Check | Author | What it does | Result |
|---|---|---|---|
| `tb/tb_dsd8.v` harness | course staff | instantiates `dsd8_cpu`, `instr_memory`, `io_bus` by frozen names; writes the ten-field trace | used **unmodified** for every conformance run |
| `tools/dsd8sim.py` | course staff | defines the expected trace | identical on `sample01`–`03`, `sample08`; differs on peripheral reads |
| Spec Appendix B (`sample01`, `sample02`) | course staff | worked examples with documented results | both match (R3 = 91, 51 instr; R2 = 6, 44 instr) |
| `sim/peripherals.v` | course staff | reference UART and SLOW_ECHO | used by the harness |
| Official T01–T40 suite | course staff | released for grading | **pending** — no claim made |
| Partner-team design review | partner team | checklist review of design and testbench | **pending** — no findings recorded |

---

## 14. CPI, bottlenecks and possible design improvements

**Definition.** CPI = active clock cycles from reset release to `halted`, divided by retired instructions (trace lines). Cycles are counted at the clock edge, so retire sequence numbers are not wall-clock time.

**Why it is almost exactly 1.** The core commits one instruction per clock edge. `HLT` costs one extra cycle (the `halt_pending` cycle). `IN` / `OUT` cost one cycle when the peripheral is ready and one extra cycle per stall otherwise. The timer and watchdog always answer ready, so they add **no** cycles.

| Program | Retired | Cycles | CPI | Purpose |
|---|---:|---:|---:|---|
| `sample01_multiply` | 51 | 52 | 1.020 | 13 × 7 |
| `sample02_popcount` | 44 | 45 | 1.023 | bits set in `0xB7` |
| `sample03_fibonacci` | 65 | 66 | 1.015 | Fibonacci to data memory |
| `sample04_watchdog_normal` | 28 | 29 | 1.036 | watchdog kicked in a loop |
| `sample05_watchdog_hang` | 52 | 53 | 1.019 | watchdog starved, alarm raised |
| `sample06_timer16` | 523 | 524 | 1.002 | timer high byte passes `0x01` |
| `sample07_timer_overflow` | 72 113 | 72 114 | 1.000 | one full 16-bit wrap |
| `sample08_flags_carry` | 41 | 42 | 1.024 | flag regression |
| **All eight** | **72 917** | **72 925** | **1.0001** | |

Retired counts were reproduced independently with the golden simulator for all eight programs; cycle counts are the team's measurement and agree with the rule *cycles = retired + 1*. Without the 72 113-instruction overflow program, the other seven give 804 retired and 811 cycles (**CPI 1.009**).

At an assumed 100 MHz clock (**not timing-closed**), the 51-instruction multiply takes 52 cycles = 0.52 µs. The specification's recommended multi-cycle machine would take 3–5 cycles per instruction; ours takes 1, at the cost of a long combinational path.

### Bottlenecks

1. **One long combinational path.** ROM read, register read, ALU, write-back selection and register input share one clock period. This is a structural reading of the RTL; no synthesis timing was run, so **no maximum clock frequency is claimed**.
2. **The ISA costs instructions.** No add-immediate (every loop keeps a constant 1 in a register), no register move (`MOV` is `OR rd, rs, rs`), no signed branch, no call or stack.
3. **Software polling.** Firmware must poll the timer and watchdog; there are no interrupts.
4. **Watchdog range.** 8-bit reload and prescaler limit the longest timeout to 65 536 clocks.
5. **I/O waits.** A slow peripheral stalls the whole CPU (SLOW_ECHO adds up to 7 cycles per access).

### Improvements we foresee

| Improvement | Benefit | Cost |
|---|---|---|
| Instantiate the verified modules in `dsd8_cpu` | removes duplicated logic (the class of bug #1); matches the specified hierarchy | rework and full re-verification |
| Copy of the golden simulator with watchdog and 16-bit timer models | `sample04`–`07` comparable like any other program (8 / 8) | Python model; timer count must be tied to clocks, not only retired instructions |
| Coverage counters in the random ALU test, corner × corner pairs on all eight ops | completes R25 evidence | testbench work |
| Clear data memory on reset | meets R6 / R16 | needs a reset path or boot-time clear |
| `ADDI` in the free encoding `0001 ddd 1 iiiiiiii` | shortens every loop, frees a register | ISA change (needs instructor approval) |
| Interrupts from timer and watchdog | no polling; watchdog could warn before resetting | control and vector logic |
| Wider prescaler or slow clock-enable for the watchdog | millisecond timeouts at 100 MHz | more registers |
| Pipelining fetch and execute | higher throughput | hazards; retirement order must stay exact |
| FPGA timing closure | a real maximum frequency | tool flow |

---

## 15. Key takeaways, challenges and lessons learned

### Our understanding of the development cycle

1. Specification → 2. ownership, control table and repository (M1) → 3. each module with its own testbench (M2–M3) → 4. integration in a fixed bring-up order, matching the golden trace (M3–M5) → 5. the extension, timer then watchdog, each with a unit and a system test → 6. final verification, lint, documentation and video (M6).

Every stage produced something the next stage could check against. A bug is cheapest at the lowest layer that can see it.

### Challenges and how we overcame them

| Challenge | What happened | How we overcame it |
|---|---|---|
| 16-bit counter on an 8-bit bus | two byte reads could straddle a count change | snapshot register: the low-byte read saves the high byte |
| False alarms and runaway kicks | a watchdog any write can feed is no safeguard | key value `0xA5`; a valid kick wins a same-cycle timeout |
| Trace alignment | trace fields must describe the retiring instruction | registered `retire_*` record captured at the commit edge |
| A bug that passed the first samples | ADD carry was never exercised | directed flags program (`sample08`) diffed against the golden model |
| A merge that kept both sides | `prog_counter.v` held two modules; nothing compiled | found by running `make test` from a clean copy |
| Golden model without our peripherals | four programs differ only at peripheral reads | documented; register maps in Section 8 specify the extension |
| Documents drifting from code | older notes described ports and files that no longer exist | audited every claim against the RTL; this README follows the RTL |

### Lessons learned

1. **Passing the first tests is not the same as being correct.** The first samples all passed with a broken ADD carry flag.
2. **Never duplicate verified logic.** The standalone `alu.v` was right; the copy in the core was wrong. The same risk still applies to the six other standalone modules.
3. **Run the whole flow from a clean copy before every push.** One duplicated module made every test fail.
4. **Run the static tools too.** Lint checks widths, unused signals and latches, which simulation cannot see.
5. **The first differing trace line is the whole debugging method.** It told us at once that four programs differ only at one peripheral read.
6. **Corner cases find bugs:** carry out, borrow, `0x7F`/`0x80`, a kick on the same edge as a timeout.
7. **A passing unit test proves its module, not the system.** Module tests of code the CPU does not instantiate say nothing about the CPU.
8. **Documentation is part of the design.** A README that disagrees with the RTL is a bug in the project.
9. **Be honest about what is proven.** A matching trace is evidence for the programs run, not a proof for all inputs.

---

## 16. Known limitations and open items

Items found by reading the RTL and tools are marked **(R)**; none of them has been exercised in simulation by us yet.

| ID | Item | Current state and suggested next step |
|---|---|---|
| L1 | **Standalone modules not instantiated** | `dsd8_cpu` does not instantiate `prog_counter`, `instr_decoder`, `register_file`, `alu`, `flags_reg`, `data_memory`, `control_unit`. They are unit-tested but not part of the executed datapath, which departs from the module hierarchy in spec §4.2. Either integrate them or document the departure in the design-decision record |
| L2 | **Conformance 4 / 8** | `sample04`–`07` differ only at peripheral reads. Extend a *copy* of `tools/dsd8sim.py` with a watchdog (`0x50–0x55`) and a 16-bit timer (`0x30–0x32`), counting clocks. Do not change the supplied tools in place |
| L3 | **Data memory reset (R6, R16)** | cleared by an `initial` block only; a watchdog reset does not clear it. The spec's own `data_memory` port list has no reset input, so a boot-time clear or an added reset path needs instructor confirmation |
| L4 | **`HLT` and the PC (R8)** (R) | the PC advances one past the `HLT` when it commits; the spec says it should hold its own address. Not visible in the trace; confirm in a waveform |
| L5 | **Random ALU coverage (R24, R25)** (R) | the 10 000-pair random loop exists in `tb_alu_example.v` and covers opcodes `0x4–0xB`. Corner operands are driven only against `0x01` for ADD/SUB, and **no coverage counters are printed**. Add per-corner, per-operand counters and report them |
| L6 | **Unmapped ports above `0x40`** (R) | in `io_bus`, ports `0x41–0x4F` and `0x56–0xFF` are routed to the reference-peripheral model, which only raises `periph_ready` when a request is forwarded, and requests are forwarded only up to `0x40`. With the supplied harness an `IN` / `OUT` to such a port would likely **never complete** (violates R21). `dsd8_top` is unaffected because it ties `periph_ready` high. Confirm with a one-line test (`IN R1, 0x60`) and fix by returning `1'b1` ready for unmapped ports |
| L7 | **Port map extension** | the timer uses `0x31` for status read and `0x32` for the high byte; the standard map lists `0x31` as write-only and `0x32` as unmapped (spec R21 reserves `0x00–0x3F`). Document this as a deliberate, backwards-compatible extension; `0x30` still returns the low byte |
| L8 | **Standalone `control_unit` vs spec table** (R) | its outputs are registered, so they lag the opcode by a cycle; it sets `rf_we` for `OUT`; it never drives `io_rd` / `io_wr`; and `HLT` does not pulse `retire`. It is not used by the core, so conformance is unaffected, but it would not match spec §6.2 if examined at the design review |
| L9 | **Watchdog reset width** | `reset_req` lasts one cycle; the spec asks for reset asserted at least two cycles at power-up (R7). One cycle suffices for this core's synchronous reset, but state the reasoning |
| L10 | **Official T01–T40** | not in our files; not run |
| L11 | **Partner review, bug-log hashes** | pending; fill in from Git |
| L12 | **Lint** | not recorded; run `make lint` and record the warning count |
| L13 | **Source comments** | some files still contain "placeholder" or "TODO" comments although tests pass; update before the oral defence |
| L14 | **Build files** | `tb/a.out` and `rtl/watchdog_timer.v.out` should be deleted and ignored; `.github/` (CI, CODEOWNERS) was not in the archive we reviewed — confirm it is committed |
| L15 | **Timing, FPGA, area** | not run; no frequency or resource figures are claimed |
| L16 | **UART and SLOW_ECHO** | reference simulation models only; the board top ties these ports off |
| L17 | **Interrupts** | none; peripherals are polled |
| L18 | **Spec wording** | the specification's §8.2 example trace (`140D …`) and Appendix B hex image (`120D …`) differ in register numbering for the first `LDI`; the supplied tools produce `120D` for `LDI R1, 13`, which is what we follow |

---

## 17. References

1. Course staff. *DSD-8 Processor — Design and Verification Specification*, version 1.0 (frozen architecture, requirements R1–R25, trace format, worked examples).
2. Course staff. *Architecture and Toolchain Guide* (class slides) and *Web-page Report Requirement*.
3. S. Williams et al. *Icarus Verilog documentation.* <https://steveicarus.github.io/iverilog/>
4. W. Snyder et al. *Verilator documentation.* <https://www.verilator.org/>
5. *GTKWave waveform viewer.* <https://gtkwave.sourceforge.net/>
6. Microsoft. *Visual Studio Code.* <https://code.visualstudio.com/>
7. *Git documentation.* <https://git-scm.com/doc>
8. GitHub. *GitHub Actions documentation.* <https://docs.github.com/en/actions>
9. IEEE. *IEEE Std 1364-2005, Standard for Verilog Hardware Description Language* (expression bit-length rules).
10. C. E. Cummings. *Nonblocking Assignments in Verilog Synthesis, Coding Styles That Kill!* SNUG 2000. <http://www.sunburst-design.com/papers/CummingsSNUG2000SJ_NBA.pdf>
11. D. M. Harris, S. L. Harris. *Digital Design and Computer Architecture*, 2nd ed. Morgan Kaufmann, 2012.
12. D. A. Patterson, J. L. Hennessy. *Computer Organization and Design: The Hardware/Software Interface.* Morgan Kaufmann.
13. Digilent. *Basys 3 Reference Manual.* <https://digilent.com/reference/programmable-logic/basys-3/reference-manual>
14. J. Ganssle. *Great Watchdogs.* <https://www.ganssle.com/watchdogs.htm>

> Keep this list to sources you actually used. Remove any entry the team did not consult.

---

## 18. How to run everything

Install Python 3, Make, Icarus Verilog 12 and Verilator (Windows: add them to `PATH`, or use WSL). From the project root:

| Command | What it does |
|---|---|
| `make lint` | Verilator `-Wall` static check of `rtl/` |
| `make test` | compiles and runs all 11 unit testbenches (`PASS` / `FAIL`) |
| `make conformance` | assembles each program in `tests/conformance/`, runs the golden simulator and the RTL, diffs the traces |
| `make all` | lint, then unit tests, then conformance |
| `python3 scripts/run_conformance.py sample05_watchdog_hang` | one program only |
| `python3 tools/dsd8asm.py tests/conformance/sample01_multiply.asm -o program.hex --listing sample01.lst` | assemble one program |
| `python3 tools/dsd8sim.py program.hex --trace gold.trace --state-out state.json` | golden trace and final state |
| `gtkwave cpu_waveform.vcd cpu_waveform.gtkw` | open the CPU waveform once a VCD exists (`view_waveform.bat` on Windows) |
| open `index.html` | interactive demo page (cycle stepper, watchdog and timer models) |

**Expected today:** `make test` prints `11 / 11 passed`; `make conformance` prints `4 / 8 passed`, with the four peripheral programs listed as differing at a peripheral read.

---

## 19. Video

Video link: **to be added once the video is uploaded.**

The required 5–10 minute video follows the order of this README: project goal and team (§1, §4) → base CPU and instruction execution (§6, §7) → assembler and trace comparison (§3, §12) → timer (§8.1) → watchdog, healthy and missed-kick demonstrations (§8.2) → results, CPI and limitations (§13, §14, §16) → lessons learned (§15). Every member speaks about the modules they own (§1).

---

## 20. Repository layout

```text
rtl/            13 Verilog files: dsd8_top, dsd8_cpu, prog_counter, instr_memory, instr_decoder,
                register_file, alu, flags_reg, data_memory, control_unit, io_bus,
                timer (16-bit), watchdog_timer
tb/             11 unit/system testbenches + the supplied harness tb_dsd8.v
tests/          conformance/ : sample01 .. sample08 assembly programs
tools/          dsd8asm.py (assembler), dsd8sim.py (golden simulator)        [supplied]
sim/            peripherals.v: UART and SLOW_ECHO models                     [supplied]
scripts/        run_unit_tests.py, run_conformance.py, lint.sh, view_waveform.py, install_hooks.sh
doc/            report and bug-log templates, img/ (overview, timer, watchdog figures)
docs/timing/    conceptual timing drawings (SVG)
documentation/  README_TIMER.md, README_WATCHDOG.md, PRESENTATION_VISUALS.md, diagrams/
githooks/       pre-push hook          Makefile, run_tests.py/.bat/.ps1, view_waveform.bat
index.html      interactive demo page
.github/        CI workflows, CODEOWNERS, issue and PR templates (confirm committed)
```
