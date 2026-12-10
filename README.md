# DSD-8 Processor — Team Bit Builders

**An 8-bit Harvard microprocessor in Verilog, extended with a 16-bit programmable timer and a watchdog counter on the I/O bus**

Digital System Design · End-of-semester project · Sukkur IBA University
<img width="1672" height="941" alt="Team Bit Builders_ DSD-8 Delegation" src="https://github.com/user-attachments/assets/e0dce5d9-e6ac-46b1-a26f-12ac38931e93" />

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
| Conformance (8 sample programs vs golden simulator) | `make conformance` | 4 / 8 pass; the 4 failures are peripheral reads the supplied golden model does not know (Section 14) | Reported; cause confirmed by Reviewed |
| Measured CPI over the 8 programs | cycle count from reset release to `halted` | 1.0001 (cycles = retired + 1 on every program) | Reported; consistent with RTL (Section 15) |
| Constrained-random ALU test (10 000 pairs) | part of `tb_alu_example.v` | present in the file; per-corner coverage counts are **not printed** yet | Reviewed |
| Lint | `make lint` | not recorded | Pending |
| Official T01–T40 conformance suite | — | not in our files | Pending |
| Partner-team design review | — | not held when this was written | Pending |
| FPGA timing, area | — | not run; no clock-frequency claim is made | Pending |
| Yosys RTL synthesis (whole design, timer, each module) | `make synth` | scripts and procedure in Section 9; **counts not yet recorded** | Pending |
| Port-list audit of Section 6.1 against the RTL | `python3 scripts/list_ports.py` | tables written from the signal names used in this report | Pending |

> **Source of truth.** Where an older note disagrees with the RTL in `rtl/`, the RTL wins. Older drafts of this project described the timer at ports `0x44–0x48` with a prescaler, or as an 8-bit timer. The RTL in this repository has a **16-bit timer at ports `0x30–0x32`** (no prescaler). This README follows the RTL.

---

## Contents

1. [Team and delegation of tasks](#1-team-and-delegation-of-tasks) — introduction, delegation, hand-offs
2. [Project implementation Gantt chart](#2-project-implementation-gantt-chart)
3. [Tools and platforms used](#3-tools-and-platforms-used) — flow, alternatives, why we chose ours
4. [Introduction and the DSD-8 instruction set](#4-introduction-and-the-dsd-8-instruction-set)
5. [System design requirements (R1–R25)](#5-system-design-requirements-r1r25)
6. [System architecture](#6-system-architecture) — 6.1 sub-modules and the scope of their I/O ports
7. [Instruction execution, timing and the retirement trace](#7-instruction-execution-timing-and-the-retirement-trace) — 7.1 clock-level operation, 7.2 timing diagrams
8. [Our additional part: 16-bit timer and watchdog counter](#8-our-additional-part-16-bit-timer-and-watchdog-counter) — 8.3 timing diagrams of the timer and watchdog
9. [RTL synthesis with Yosys](#9-rtl-synthesis-with-yosys) — steps, whole design, the timer in detail
10. [Process of development](#10-process-of-development)
11. [Module-by-module implementation and integration](#11-module-by-module-implementation-and-integration)
12. [Reported bugs and how they were resolved](#12-reported-bugs-and-how-they-were-resolved)
13. [Testbench design strategy](#13-testbench-design-strategy)
14. [Performance on our testbenches and on others'](#14-performance-on-our-testbenches-and-on-others)
15. [CPI, bottlenecks and possible design improvements](#15-cpi-bottlenecks-and-possible-design-improvements)
16. [Key takeaways, challenges and lessons learned](#16-key-takeaways-challenges-and-lessons-learned)
17. [Known limitations and open items](#17-known-limitations-and-open-items)
18. [References](#18-references)
19. [How to run everything](#19-how-to-run-everything)
20. [Video](#20-video)
21. [Repository layout](#21-repository-layout)

---

## 1. Team and delegation of tasks

### 1.1 Who we are

**Team Bit Builders** is a team of three students of the Digital System Design course at Sukkur IBA University: **Shiffa Munir**, **Aliza Fazal** and **Noshaba Parveen**. Our project is the **DSD-8**, an 8-bit Harvard microprocessor written in Verilog to a course specification that fixes the instruction set, the module names and ports, and the trace format. We implemented that specification, proved it against a golden reference simulator, and then added two peripherals of our own, a **16-bit timer** and a **watchdog counter**, without changing the instruction set.

**Why we split the work the way we did.** An instruction passes through three stages: it is *found* (fetch), it is *computed* (datapath), and it is *steered and connected to the outside world* (control and I/O). Each member took one stage:

| Member | Stage she owns | One-sentence summary |
|---|---|---|
| **A · Shiffa Munir** | Fetch path | decides *which* instruction runs next and splits it into fields |
| **B · Aliza Fazal** | Datapath | holds the data and does the arithmetic and logic, and remembers the flags |
| **C · Noshaba Parveen** | Control and I/O | decides what every other block does, stores data, and talks to the peripherals |

The specification already divides the base processor into these three groups of modules, so each member could write and test her modules in parallel against the frozen port lists. The additional part follows the same lines (Table 1.1): the timer is a counter that reads like part of the fetch-side counters, so A built it; the watchdog is a counter with a protected register, so B built it; and because C owns the `io_bus` and the top level, C owns the decoding of the new ports and the watchdog-reset wiring.

### 1.2 Delegation of responsibilities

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


**Figure 1.2 — Team delegation infographic.** *How to read it:* the three columns are the three members, left to right: A (blue), B (green), C (purple). In each column, **Core Modules** are the specification modules the member owns, **Additional Work** is her share of the timer and watchdog, and **Verification / Docs** lists her testbenches, sample programs and documents. The bottom strip shows the system overview (CPU → I/O bus → timer at `0x30–0x32` and watchdog at `0x50–0x55`) and the headline results.

![Team delegation: A fetch path, B datapath, C control and I/O](doc/img/team-delegation.png)

> Example: follow column B. Aliza writes `register_file`, `alu` and `flags_reg`, then the watchdog (`watchdog_timer.v`), and verifies them with `tb_register_file`, `tb_alu_example`, `tb_flags_reg` and the samples `sample04`, `sample05` and `sample08`.

> **Reading note on the "8 Programs Conformance" tile.** It means that eight conformance programs were run. It does **not** mean that all eight match the golden model: four match, and four differ only at peripheral reads that the supplied golden simulator does not model (Section 14). The headline numbers in the strip (11/11 unit tests, CPI 1.0001) are the same as in the status table at the top of this report.

### 1.3 How the three parts connect (hand-offs between members)

The three members' modules meet at a small number of signals. Agreeing these early (milestone M1) is what let the work run in parallel.

| From → to | What crosses the boundary | Why it matters |
|---|---|---|
| A → B | register numbers `rs1`, `rs2`, `rd`, the 8-bit immediate, the opcode | B's register file is addressed with A's decoded fields; B's ALU is told what to do by the opcode |
| A → C | opcode, branch condition, 9-bit branch target, port number | C's control unit and `io_bus` act on the decoded fields |
| B → C | flags Z, N, C, V; register read data (address for `LD`/`ST`, data for `ST`/`OUT`) | the branch decision needs B's flags; memory and ports need B's register values |
| B → C | ALU result and next flags | written back to the register file and flags register |
| C → A | "load the program counter with this target" | a taken branch or jump changes where A's fetch path goes next |
| C → B | data read from data memory (`LD`) or from a port (`IN`) | becomes the value B writes into a register |
| C ↔ timer, watchdog | `io_rd`, `io_wr`, port, write data, read data, `io_ready` | the only path to our additional peripherals (Section 6.1) |

> These are the interfaces at the level of the specification's module list. In the integrated core `dsd8_cpu` they are internal wires of one clocked block, because the seven standalone modules are not instantiated there (limitation L1).

### 1.4 Working agreement

Rules from `CONTRIBUTING.md`:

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
| M4 | instruction groups passing, bug log populated | [Section 12](#12-reported-bugs-and-how-they-were-resolved) |
| M5 | conformance passing, verification report, partner review | [Section 14](#14-performance-on-our-testbenches-and-on-others) — official suite and partner review **pending** |
| M6 | repository, report, demonstration, oral defence | this README, the video, `index.html` |

---

## 3. Tools and platforms used

### 3.1 The tool flow

**Figure 3.1 — The tool flow.** *How to read it:* left to right; each box names a tool and what it produces. The bottom row is the synthesis branch added in Section 9.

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
    A --> M[Yosys<br/>RTL synthesis]
    M --> N[netlist .v, stat tables,<br/>schematic .svg]
    N --> O[Icarus<br/>post-synthesis simulation]
```

### 3.2 What we used

| Tool | Used for | Why |
|---|---|---|
| **Visual Studio Code** | editing Verilog, assembly, Python, Markdown; Git | one editor for every file type |
| **Icarus Verilog 12** (`iverilog`, `vvp`) | compiling and simulating every testbench and the conformance harness | free, scriptable from Python, identical locally and in CI |
| **GTKWave** | viewing VCD waveforms; layouts `cpu_waveform.gtkw`, `fibonacci_waveform.gtkw` | opens Icarus dumps directly |
| **Verilator** (`--lint-only -Wall`) | static checks via `scripts/lint.sh` | finds width, unused-signal and latch problems simulation misses |
| **Yosys** (+ Graphviz) | RTL synthesis, cell statistics, schematics of the design and of the timer (Section 9) | free, open source, driven by the same kind of command-line script as every other tool; needs no licence and no multi-gigabyte installation |
| **Python 3** | `tools/dsd8asm.py`, `tools/dsd8sim.py`, `scripts/run_unit_tests.py`, `scripts/run_conformance.py`, `scripts/yosys_summary.py`, `scripts/list_ports.py` | the supplied tools are Python; our own scripts follow suit |
| **Make** | `make lint`, `make test`, `make conformance`, `make synth`, `make all` | one command per check |
| **Git + GitHub** | version control, pull requests, CODEOWNERS, pre-push hook, CI | course workflow |
| **ModelSim, Vivado, EDA Playground** | **not used** | Icarus runs offline, is scriptable and runs unchanged in CI; this mattered more to us than a graphical or browser tool (Section 3.4) |

### 3.3 The platform

All tools are command-line programs, so the same commands run on a Windows laptop (tools on `PATH`, or inside WSL; `view_waveform.bat` is provided for Windows), on Linux, and on the CI runner. **Nothing in the flow depends on a licence server, a vendor installer or an internet connection once the tools are installed.** The only graphical program is GTKWave, and it is used only to look at results, never to produce them.

### 3.4 Other options available, and why we preferred ours

There is a mature alternative for almost every step. We chose against three criteria: **(1) cost and licence** (every member must be able to install it on her own machine), **(2) scriptability** (the same command must run locally and in CI, so a result never depends on who clicked what), and **(3) fit with the course flow** (the supplied harness, assembler and golden model are Verilog and Python).

| Step | Options available | What we chose | Why, and what we gave up |
|---|---|---|---|
| **Hardware description language** | Verilog; SystemVerilog; VHDL; generators such as Chisel, Amaranth or SpinalHDL | **Verilog** | the specification, the frozen module names and the supplied harness `tb_dsd8.v` are Verilog. SystemVerilog would add interfaces and assertions but Icarus supports only part of it |
| **Simulator** | Icarus Verilog; Verilator; ModelSim / Questa; Vivado xsim; Synopsys VCS and Cadence Xcelium; browser-based EDA Playground | **Icarus Verilog** | free, small, runs the supplied testbenches unmodified, scriptable. Gave up: no code or functional coverage, limited SystemVerilog, slower than Verilator on large runs. ModelSim's free editions and Vivado xsim need large vendor installations; VCS and Xcelium are commercial; EDA Playground needs a browser and cannot be driven by `make` |
| **Waveform viewer** | GTKWave; Surfer; the viewer inside ModelSim or Vivado | **GTKWave** | opens Icarus `.vcd` files directly and keeps a saved layout (`.gtkw`) in the repository |
| **Lint / static check** | Verilator `--lint-only`; Verible; commercial linters | **Verilator** | strict width, unused-signal and latch warnings, one command, runs in CI |
| **Synthesis** | Yosys; Vivado (Xilinx); Quartus Prime (Intel); Synopsys Design Compiler or Cadence Genus | **Yosys** | open source and scriptable, shows the word-level structure (adders, multiplexers, registers) and a readable gate netlist. Gave up: Yosys alone gives **no vendor-accurate timing and no place-and-route**. A vendor tool is the right next step for a clock-frequency figure on a real board (Basys 3 uses an Artix-7); we make **no frequency claim** (Section 17, L15). The commercial tools are not available to students |
| **Test automation** | Python + Make; Tcl scripts; cocotb; VUnit; FuseSoC | **Python + Make** | the supplied tools are Python, `make` is on every platform, and a Python runner can diff traces. cocotb or VUnit would give richer test structure at the cost of a new framework to learn |
| **Editor** | VS Code; vendor IDEs (Vivado, Quartus); Vim or Emacs | **VS Code** | one editor for Verilog, Python, assembly and Markdown, with Git built in |
| **Version control and CI** | Git with GitHub; GitLab; shared folders and zip files | **Git + GitHub + Actions** | pull requests with CODEOWNERS approval enforced the ownership split of Section 1; the pre-push hook and CI run `make lint && make test` |
| **Target hardware** | simulation only; FPGA board such as the Basys 3; ASIC flow | **simulation only** | the specification asks for simulation. FPGA timing, area and board bring-up were **not run** (Section 17, L15) |

**What we would change with more time.** Add Verilator as a second simulator (speed, and a way to catch Icarus-specific behaviour), add coverage collection to close requirement R25, and run the Vivado flow for a real clock-frequency and resource figure.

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
| R20–R21 | Unmapped ports read 0x00, writes discarded, no port stalls forever | `io_bus` default for ports below 0x40 | **Partial** — see Section 17 item L6 |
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


### 6.1 Sub-modules and the scope of their I/O ports

This section explains, for every module, **what goes in, what comes out, and how far each signal reaches**. "Scope" means the part of the design in which a signal exists and may be used.

> **Verification note.** Signal names below are the ones used elsewhere in this report and in the timing figures (`imem_addr`, `imem_data`, `io_rd`, `io_wr`, `io_ready`, `retire`, `halted` and so on). Where the exact frozen identifier is not quoted anywhere in the report, the port is described by its **function**. Run `python3 scripts/list_ports.py` to print every module's exact port list, direction and width from the RTL, and correct any difference before submission.

**Table 6.1 — The six scopes in which a signal can live.**

| Scope | Signals | Reaches | Rule |
|---|---|---|---|
| **Global** | `clk`, `rst_n` | every clocked module | one clock; every state change is on its rising edge; reset is **synchronous and active low** (R7) |
| **CPU-only reset** | `cpu_rst_n = rst_n & ~wd_reset_req` | `dsd8_cpu` only | the watchdog can restart the CPU but never the bus or the peripherals |
| **Instruction side** | `imem_addr[8:0]`, `imem_data[15:0]` | `dsd8_cpu` ↔ `instr_memory` | read-only, combinational read; the instruction path never touches data memory (Harvard) |
| **Inside the core** | decoded fields, operands `a` and `b`, ALU result, flags, data-memory address and data | `dsd8_cpu` (and the standalone modules in unit tests) | never leaves the CPU |
| **I/O request bus** | `io_rd`, `io_wr`, `io_port[7:0]`, `io_wdata[7:0]` → `io_rdata[7:0]`, `io_ready` | `dsd8_cpu` → `io_bus` → peripherals | the **only** path to anything outside the CPU; 8-bit port address, 8-bit data |
| **Observation** | `retire`, retired `pc`, `ir`, register-write and memory-write fields, flags; `halted` | `dsd8_cpu` → testbench harness (and `halted` to the board) | observation only; has no effect on execution |
| **Board pins** | switches, buttons, LEDs, seven-segment value and enables | `dsd8_top` ↔ board, through `io_bus` ports `0x00–0x11` | only the top level touches the pins |

**Table 6.2 — Sub-modules and their ports.** *How to read it:* one row per module. "Combinational" means the outputs follow the inputs within the same clock period; "clocked" means the module changes state on the rising edge.

| Module | Inputs | Outputs | Timing | Scope notes |
|---|---|---|---|---|
| `dsd8_top` | `clk`, `rst_n`, switches, buttons | LEDs, seven-segment value and enables, `halted` | wiring only | board boundary. Builds `cpu_rst_n` from `rst_n` and the watchdog request; ORs the watchdog alarm into LED 7 |
| `dsd8_cpu` | `clk`, `rst_n` (the CPU-only reset), `imem_data`, `io_rdata`, `io_ready` | `imem_addr`, `io_rd`, `io_wr`, `io_port`, `io_wdata`, the `retire_*` record, `halted` | clocked; one instruction per edge | the integrated core (L1). `io_rd`/`io_wr` are raised combinationally from the instruction; the core commits only when `io_ready` is high |
| `instr_memory` | instruction address `[8:0]` | instruction word `[15:0]` | combinational read | 512 × 16 ROM loaded with `$readmemh`; no write port |
| `prog_counter` | `clk`, `rst_n`, increment / hold, load enable, load address `[8:0]` | `pc[8:0]` | clocked | reset to 0; default PC + 1; branch load overrides |
| `instr_decoder` | instruction word `[15:0]` | opcode, `rd`/cond, `rs1`, `rs2`, `imm8`, `addr9`, port, direction bit | combinational | pure bit-slicing; no state |
| `register_file` | `clk`, `rst_n`, two read addresses, write address, write data, write enable | two read data values `[7:0]` | reads combinational, write clocked | 8 × 8; a same-cycle read returns the **old** value (R14) |
| `alu` | operands `a`, `b` `[7:0]`, operation select | result `[7:0]`, flags Z N C V | combinational | one 9-bit adder shared by ADD and SUB; C = no borrow after SUB/CMP |
| `flags_reg` | `clk`, `rst_n`, new flags, write enable | stored flags Z N C V | clocked | only the eight flag-writing instructions enable it |
| `data_memory` | `clk`, address `[7:0]`, write data `[7:0]`, write enable | read data `[7:0]` | combinational read, clocked write | 256 × 8; separate from the I/O space; cleared by an `initial` block (L3) |
| `control_unit` | opcode, condition, flags | control signals and branch decision | **standalone only** | not part of the executed datapath (L1, L8) |
| `io_bus` | CPU request (`io_rd`, `io_wr`, `io_port`, `io_wdata`); switches, buttons; read data and ready from timer, watchdog and the reference peripherals | `io_rdata`, `io_ready`; LED and seven-segment registers; requests forwarded to each peripheral; `periph_*` for the reference models | port decode combinational, LED/7-seg registers clocked | the single point where port numbers are decoded; sees `rst_n`, not `cpu_rst_n` |
| `timer` | `clk`, `rst_n`, bus request fields | `rdata`, `ready` (always 1), `overflow` pulse | counter clocked; read data combinational | answers only ports `0x30–0x32`; the **read of `0x30` has a side effect** (it saves the high byte) |
| `watchdog_timer` | `clk`, `rst_n`, bus request fields | `rdata`, `ready`, `expired`, `reset_req` | clocked | answers only `0x50–0x55`; `expired` and `reset_req` leave through `dsd8_top`, never through the bus |

**Table 6.3 — Scope of the I/O port address space.** *How to read it:* the CPU has a **separate 256-port space**, reached only with `IN` and `OUT`. It is not part of data memory. Each row is one port or range.

| Port(s) | Direction | Owner | Side effect of an access | Notes |
|---|---|---|---|---|
| `0x00` | read | `io_bus` | none | switches |
| `0x01` | read | `io_bus` | none | buttons in bits 4:0 |
| `0x02` | write | `io_bus` | LED register updated | LED 7 is also driven by the watchdog alarm |
| `0x10`, `0x11` | write | `io_bus` | seven-segment value / digit-enable registers updated | |
| `0x20–0x22`, `0x40` | read/write | reference peripherals | UART and SLOW_ECHO behaviour; `0x40` may hold `io_ready` low for 0–7 cycles | simulation models only; the board top ties them off |
| `0x30` | read | `timer` | **saves the high byte** into the snapshot register | returns the low byte of the count |
| `0x31` | write / read | `timer` | write: enable, clear, clear-overflow; read: status | read is an extension of the standard map |
| `0x32` | read | `timer` | none | returns the saved high byte (extension) |
| `0x50` | read/write | `watchdog_timer` | write changes enable and reset-on-expiry bits | |
| `0x51`, `0x52` | read/write | `watchdog_timer` | write sets reload / prescaler (and preloads the counters while the watchdog is disabled) | |
| `0x53` | write | `watchdog_timer` | **only `0xA5` reloads the counters**; any other value is ignored | the key protects against stray writes |
| `0x54` | read / write | `watchdog_timer` | read: status; **any write clears the sticky expired flag** | |
| `0x55` | read | `watchdog_timer` | none | live down-counter value |
| other ports below `0x40` | read / write | `io_bus` | none | read as `0x00`, writes discarded (R20–R21) |
| `0x41–0x4F`, `0x56–0xFF` | read / write | routed to the reference model | see limitation L6 | with the supplied harness an access may never complete; confirm with a test |

**Rules that apply to every port.** (1) Every access is 8 bits wide. (2) Software can only reach a peripheral register through `IN` or `OUT`; nothing else in the CPU addresses the port space. (3) An access completes only on an edge where `io_ready = 1`; the timer and watchdog are always ready, so their accesses take exactly one clock (Figure 7.10 shows what a slower peripheral does). (4) Peripheral outputs that are not data (`expired`, `reset_req`, the timer `overflow` pulse) are **not** on the bus; they go to the top level or stay inside the peripheral. (5) The watchdog can reset the CPU only: `io_bus` and the peripherals use the plain `rst_n`.

---

## 7. Instruction execution, timing and the retirement trace

In our core an instruction is fetched, executed and committed on **one rising clock edge**. The ROM read is combinational, so the instruction is on `imem_data` before the edge.

### 7.1 How the baseline processor executes instructions, clock by clock

This section explains the **baseline** DSD-8 (the processor without our timer and watchdog) at the level of a single clock period. Everything here is read from the RTL behaviour described in this report and agrees with the timing diagrams in Section 7.2.

**The central idea: one instruction per clock edge.** DSD-8 is a *single-cycle* machine. Instruction memory has no clock: it is a combinational ROM that always shows the word addressed by the program counter. So in one clock period the processor can fetch, decode, read registers, compute, and prepare every result, and then **write all results at the same rising edge**.

#### 7.1.1 What is remembered and what is just wires

| State element (remembers across clocks) | Width | Changed by | Reset value |
|---|---|---|---|
| program counter `pc` | 9 | every committed instruction (PC + 1, or a branch target) | 0 |
| registers `R0–R7` | 8 × 8 | `LDI`, ALU instructions, `LD`, `IN` | 0 |
| flags `Z N C V` | 4 | ADD, SUB, AND, OR, XOR, SHL, SHR, CMP only | 0 |
| data memory | 256 × 8 | `ST` | cleared at start-up only (L3) |
| retire record (`retire_pc`, `ir`, write fields, flags) | ~ 60 bits | captured at every commit edge | 0 |
| `retire_r`, `halt_pending`, `halted_r` | 1 each | see 7.1.4 | 0 |

Everything else is **combinational** (it has no memory and simply follows its inputs): the ROM read, the instruction decode, the two register-file reads, the ALU, the branch decision, the data-memory read and the `io_rd`/`io_wr` request.

#### 7.1.2 One clock period in three moments

**Figure 7.0 — Inside one clock period.** *How to read it:* time runs left to right between two rising edges. Nothing that is remembered changes in the middle of the period; only the combinational logic settles.

```text
        edge n                                              edge n+1
          |                                                    |
          v                                                    v
  clk  ___/‾‾‾‾‾‾‾‾‾‾‾‾‾\______________________________________/‾‾‾‾
          |<- 1. new state appears ->|<-- 2. logic settles -->|3. all state
          |   pc, regs, flags have   | pc -> ROM -> decode -> | is written
          |   their new values       | regs -> ALU -> next    | at the same
          |                          | values, branch, I/O    | instant
```

1. **Just after the edge: the new state appears.** `pc`, the registers, the flags and data memory hold the values written by the previous instruction.
2. **During the period: the logic settles.** `pc` drives `imem_addr`; the ROM answers with `imem_data`; the instruction is split into fields; the registers named by `rs1` and `rs2` are read; the ALU computes the result and the flags; the branch condition is tested against the *current* flags; the next PC is chosen. The period must be long enough for this whole chain to settle: that chain is the design's long combinational path (Section 15, bottleneck 1).
3. **At the next rising edge: everything is written together.** The register, flags, data memory, PC, and the retire record all take their new values on the **same** edge. Because all writes are non-blocking, every one of them used the values from step 2, never a half-updated state.

#### 7.1.3 What each instruction does in its one cycle

**Table 7.1 — Behaviour of every instruction class in its clock period.** *How to read it:* the middle column is what the logic computes during the period; the right-hand columns say what is written at the ending edge. "PC + 1" is the default next PC.

| Instruction | During the period (combinational) | Written at the ending edge | Flags | Next PC |
|---|---|---|---|---|
| `NOP` | nothing is selected | nothing | unchanged | PC + 1 |
| `LDI rd, imm8` | immediate taken from instruction bits 7:0 | `R[rd] ← imm8` | unchanged | PC + 1 |
| `ADD`, `SUB`, `AND`, `OR`, `XOR` | `a = R[rs1]`, `b = R[rs2]`; ALU computes result and flags | `R[rd] ← result` | **written** | PC + 1 |
| `SHL`, `SHR` | `a = R[rs1]` shifted one place; carry gets the bit shifted out | `R[rd] ← result` | **written** | PC + 1 |
| `CMP rs1, rs2` | ALU computes `rs1 − rs2` | **no register written** | **written** | PC + 1 |
| `LD rd, [rs1]` | `R[rs1]` is the address; data memory read is combinational | `R[rd] ← DMEM[address]` | unchanged | PC + 1 |
| `ST [rs1], rd` | address from `R[rs1]`, **data from `R[rd]`** | `DMEM[address] ← R[rd]` | unchanged | PC + 1 |
| `JMP addr9` | target taken from bits 8:0 | nothing else | unchanged | **addr9** |
| `Bcc addr9`, condition true | condition tested against the current flags | nothing else | unchanged | **addr9** |
| `Bcc addr9`, condition false | same test, result false | nothing else | unchanged | PC + 1 |
| `IN rd, port` | `io_rd` raised, port driven | if `io_ready = 1`: `R[rd] ← io_rdata`; otherwise nothing | unchanged | PC + 1 if ready, else **hold** |
| `OUT port, rs` | `io_wr` raised, port and data (`R[rd]` field) driven | if `io_ready = 1`: the peripheral takes the write | unchanged | PC + 1 if ready, else **hold** |
| `HLT` | decoded as halt | `halt_pending` set; retire record captured | unchanged | see 7.1.4 |

**A worked clock-level example: `ADD R3, R1, R2` with R1 = 0x7F, R2 = 0x01** (hex `4650`, third instruction of Figure 7.6).

| Moment | What happens |
|---|---|
| Just after the edge | `pc = 002`; the ROM already shows `4650`; `R1 = 7F`, `R2 = 01`, flags `0000` |
| During the period | decode: opcode 4 (ADD), `rd = 3`, `rs1 = 1`, `rs2 = 2`. Register file reads `a = 7F`, `b = 01`. ALU: `7F + 01 = 80`; Z = 0, N = 1 (bit 7 set), C = 0 (no carry out), V = 1 (two positives gave a negative). Next PC = 003 |
| At the ending edge | `R3 ← 80`, flags `← 0101`, `pc ← 003`, retire record captured |
| Next period | `pc = 003`; the retire line for the ADD is visible (`retire = 1`) while the next instruction (`HLT`) executes |

#### 7.1.4 Reset, stalls, retirement and halt

- **Reset.** While `rst_n` is low, every rising edge forces `pc`, the registers and the flags to 0. The ROM still shows word 0 on `imem_data`, but nothing is committed and nothing retires. The **first edge with `rst_n` high** commits the instruction at address 0, so that cycle is "cycle 1" in all the figures. (Data memory is not cleared by reset; limitation L3.)
- **Stall on `IN` / `OUT`.** If `io_ready = 0` at the edge, the processor does **nothing at all**: `pc`, registers and flags keep their values, the request stays raised, and no retire line is produced. The next period repeats the same instruction. The instruction commits at the first edge where `io_ready = 1`. Each stall costs exactly one extra clock (Figure 7.10).
- **Retirement.** The record of an instruction (its PC, its word, what it wrote, and the flags afterwards) is captured at its commit edge and shown with `retire = 1` during the **following** period. This is why the retire row in the figures is always one column to the right of the commit.
- **Halt.** `HLT` commits like any instruction and also sets `halt_pending`. In the next period `halt_pending` is high and nothing more retires; at the edge after that, `halted` rises and stays high. `HLT` therefore costs one extra period, which is why **cycles = retired instructions + 1** for every program (Section 15). The PC steps one address past the `HLT` (limitation L4).

#### 7.1.5 Counting cycles: a complete example

For the four-instruction program of Figure 7.6 (`LDI`, `LDI`, `ADD`, `HLT`): cycles 1, 2, 3 and 4 commit one instruction each; cycle 5 is the `halt_pending` period; `halted` is high from cycle 6. Four instructions retire in **five** active cycles, a CPI of 1.25 for this tiny program. For long programs the single extra cycle disappears into the total (CPI 1.0001 over our eight programs).

**Figure 7.1 — The life of an instruction (summary).**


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

The timer and watchdog always answer `io_ready = 1`, so their `IN` / `OUT` take one clock. SLOW_ECHO (port `0x40`) holds the CPU for 0–7 extra cycles. Timing drawings are in `docs/timing/` (`cpu.svg`, `io.svg`, `snapshot.svg`, `rollover.svg`, `prescaler.svg`, `watchdog.svg`); they are conceptual drawings, not simulator captures. The clock-level diagrams of Sections 7.2 and 8.3 (`docs/timing/fig7_*.svg`, `fig8_*.svg`) are likewise model-derived.

**Figure 7.5 — `HLT`.** Cycle n: HLT commits, the trace line is written, `halt_pending` is set. Cycle n+1: `halted` asserts and no further instruction retires. **This is why every program takes `retired + 1` cycles.**

### 7.2 Timing diagrams of the base instruction set

Five clock-level diagrams follow. Between them they cover every kind of behaviour the base processor has: straight-line execution with a flag-setting ALU instruction (Figure 7.6), a taken branch (7.7), a branch that falls through (7.8), a memory write followed by a read (7.9), and a stall on the I/O handshake (7.10).

**How to read every diagram in this section.**

- Each **column is one clock period**. The label at the top (`cycle 1`, `cycle 2`, …) names the period.
- **Every change of state happens on the rising edge that ends a column.** What you see inside a column is what the logic sees during that period.
- The row `commits at end of cycle` says what is written at that column's ending edge.
- The `retire` row and the `retire_pc / write` row are **one column later** than the commit, because the retire record is registered (Section 7.1.4).
- `imem_data (ir)` is the instruction word the ROM is showing for the current `pc`.
- **These are model-derived diagrams** (golden-simulator results plus the RTL timing rules), **not GTKWave captures.** Replacing them with captures from `cpu_waveform.vcd` is listed as an improvement.

#### Figure 7.6 — Reset, `LDI`, `LDI`, `ADD`, `HLT`

![Clock-level view of reset, LDI, LDI, ADD, HLT](docs/timing/fig7_6_ldi_add_hlt.svg)

| Cycle | `pc` | Instruction (`ir`) | What the logic does | Written at the ending edge |
|---|---|---|---|---|
| reset | 000 | — (`127F` on the ROM) | `rst_n` low | `pc`, registers, flags held at 0; nothing retires |
| 1 | 000 | `LDI R1,0x7F` (`127F`) | result = immediate `7F` | `R1 ← 7F` |
| 2 | 001 | `LDI R2,0x01` (`1401`) | result = `01` | `R2 ← 01`; retire shows `000 R1=7F` |
| 3 | 002 | `ADD R3,R1,R2` (`4650`) | `a = 7F`, `b = 01`, sum `80` | `R3 ← 80`, flags `← 0101`; retire shows `001 R2=01` |
| 4 | 003 | `HLT` (`F000`) | decoded as halt | `halt_pending` set; retire shows `002 R3=80` |
| 5 | 004 | — | `halt_pending` high | `halted` will rise; retire shows `003 no write` |
| 6 | 004 | — | `halted` high | nothing further retires |

*What to notice.* (1) `LDI` does not use the ALU inputs, so rows `a` and `b` stay empty in cycles 1 and 2. (2) Flags stay `0000` through the two `LDI`s and change only at the end of cycle 3: **`LDI` and `HLT` never touch the flags.** (3) `0101` is Z = 0, N = 1, C = 0, V = 1: `7F + 01 = 80` is a **signed overflow** (two positive numbers gave a negative one) but there is no carry out of bit 7. (4) Four instructions occupy five active cycles; `retire` is high in cycles 2 to 5.

#### Figure 7.7 — `CMP` then `BEQ`, taken

![CMP then BEQ taken](docs/timing/fig7_7_cmp_beq_taken.svg)

Program: `LDI R1,5` (`1205`); `LDI R2,5` (`1405`); `CMP R1,R2` (`B050`); `BEQ 0x005` (`D005`); at address 004 `LDI R3,0xEE` (never executed); at 005 `HLT`.

| Cycle | `pc` | Instruction | What the logic does | Written at the ending edge |
|---|---|---|---|---|
| 1 | 000 | `LDI R1,0x05` | | `R1 ← 05` |
| 2 | 001 | `LDI R2,0x05` | | `R2 ← 05` |
| 3 | 002 | `CMP R1,R2` | `a = 05`, `b = 05`; ALU computes `05 − 05 = 00` | **no register**; flags `← 1010` (Z = 1, N = 0, C = 1, V = 0) |
| 4 | 003 | `BEQ 0x005` | Z = 1, so the condition is true | `pc ← 005` (the target); flags unchanged |
| 5 | **005** | `HLT` | | `halt_pending` set |
| 6, 7 | 006 | — | | `halted` rises in cycle 7 |

*What to notice.* The `pc` row jumps from `003` to `005`: the instruction at address 004 is never fetched into execution, because the branch decision made in cycle 4 chose the target as the next PC. `CMP` wrote no register (its `retire` entry says `no write`) but did write the flags; `BEQ` read the flags and left them alone. Five instructions retire in six active cycles.

#### Figure 7.8 — `CMP` then `BEQ`, not taken

![CMP then BEQ not taken](docs/timing/fig7_8_cmp_beq_not_taken.svg)

Same program shape with `R2 = 6`: `LDI R1,5`; `LDI R2,6` (`1406`); `CMP R1,R2`; `BEQ 0x005`; `LDI R3,0xEE` (`16EE`) at 004; `HLT` at 005.

| Cycle | `pc` | Instruction | What the logic does | Written at the ending edge |
|---|---|---|---|---|
| 1–2 | 000, 001 | `LDI R1,5`; `LDI R2,6` | | `R1 ← 05`; `R2 ← 06` |
| 3 | 002 | `CMP R1,R2` | `05 − 06 = FF` with a borrow | flags `← 0100` (Z = 0, N = 1, C = 0, V = 0) |
| 4 | 003 | `BEQ 0x005` | Z = 0, condition **false** | `pc ← 004` (PC + 1) |
| 5 | 004 | `LDI R3,0xEE` | the instruction after the branch **does** run | `R3 ← EE` |
| 6 | 005 | `HLT` | | `halt_pending` set |
| 7, 8 | 006 | — | | `halted` rises in cycle 8 |

*What to notice.* **C = 0 after `CMP`** means a borrow occurred, i.e. 5 < 6 as unsigned numbers (Section 4: after SUB or CMP, C = 1 means *no* borrow). Compare with Figure 7.7: the only difference between the two programs is one immediate value, and the `pc` row shows the whole consequence, a skip in 7.7 and a fall-through here. Six instructions retire in seven active cycles.

#### Figure 7.9 — `ST` then `LD` of the same address

![ST then LD of the same address](docs/timing/fig7_9_store_then_load.svg)

Program: `LDI R1,0x20` (`1220`); `LDI R2,0xA5` (`14A5`); `ST [R1],R2` (`3440`); `LD R3,[R1]` (`2640`); `HLT`.

| Cycle | `pc` | Instruction | What the logic does | Written at the ending edge |
|---|---|---|---|---|
| 1 | 000 | `LDI R1,0x20` | | `R1 ← 20` |
| 2 | 001 | `LDI R2,0xA5` | | `R2 ← A5` |
| 3 | 002 | `ST [R1],R2` | **address** `20` from `R1` (field `rs1`); **data** `A5` from `R2` (field `rd`) | `DMEM[20] ← A5`; no register; flags unchanged |
| 4 | 003 | `LD R3,[R1]` | address `20`; data memory shows `A5` **already, during this period** | `R3 ← A5` |
| 5 | 004 | `HLT` | | `halt_pending` set |

*What to notice.* (1) `ST` is the one instruction whose data comes from the `rd` field instead of a destination: this is the most common decoding mistake in a DSD-8. (2) The row `DMEM[20]` shows `00` until the end of cycle 3 and `A5` from cycle 4. The store was written at the edge ending cycle 3, and the very next instruction reads it back combinationally, so **a load immediately after a store sees the new value** with no wait. (3) The flags row never changes: neither `ST` nor `LD` writes flags.

#### Figure 7.10 — `OUT` and `IN` with `io_ready` low (the processor waits)

![OUT and IN to SLOW_ECHO with io_ready low](docs/timing/fig7_10_io_stall.svg)

Program: `LDI R1,0x5A` (`125A`); `OUT 0x40,R1` (`E340`); `IN R2,0x40` (`E440`); `HLT`. Port `0x40` is the SLOW_ECHO model, which holds `io_ready` low for a few cycles. The stall lengths drawn (two cycles, then one) are **illustrative**; the real model uses 0 to 7.

| Cycle | `pc` | Instruction | `io_ready` | What the processor does |
|---|---|---|---|---|
| 1 | 000 | `LDI R1,0x5A` | high | commits normally: `R1 ← 5A` |
| 2 | 001 | `OUT 0x40,R1` | **low** | `io_wr` raised with data `5A`; **stall**: nothing changes, nothing retires |
| 3 | 001 | `OUT 0x40,R1` | **low** | second stall cycle, same request held |
| 4 | 001 | `OUT 0x40,R1` | high | the write is accepted; `pc ← 002` |
| 5 | 002 | `IN R2,0x40` | **low** | `io_rd` raised; **stall** (one cycle) |
| 6 | 002 | `IN R2,0x40` | high | the port data `5A` is accepted: `R2 ← 5A`; `pc ← 003` |
| 7 | 003 | `HLT` | high | commits; `halt_pending` set |
| 8 | 004 | — | | `halt_pending` high |
| 9 | 004 | — | | `halted` high |

*What to notice.* While `io_ready` is low the `pc` row does not move, the request signals stay raised, and the flags row is flat: **the processor freezes completely until the peripheral answers.** Retirement shows it too: there is no `retire` pulse during the stall periods; the `OUT` retires in cycle 5 and the `IN` in cycle 7, one period after each finally committed. Four instructions with three stall cycles take eight active cycles: 4 + 3 stalls + 1 for `HLT`. The timer and the watchdog never stall, since they always answer ready.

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

> A 10 ms timeout is **not reachable** with 8-bit registers at 100 MHz. See improvements in Section 15.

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

### 8.3 Timing diagrams: operation of the timer and the watchdog

The base-instruction diagrams of Section 7.2 showed *the processor*. The five diagrams below show *our peripherals* in the same style: one column per clock period (`t0`, `t1`, …), state changes on the rising edge that ends a column. The row `CPU bus request` shows which `IN` or `OUT` reaches the peripheral in that period. Like the earlier ones, these are **model-derived diagrams, not simulator captures**; the values are chosen to make each behaviour visible (for example a count that starts at `FFFD` instead of waiting 65 533 clocks).

#### Figure 8.2 — Timer: clear and enable, count, coherent two-byte read

![Timer start, count and read](docs/timing/fig8_2_timer_start_count_read.svg)

| Period | Bus request | `timer_count` | What happens |
|---|---|---|---|
| t0 | — | `1234` | an arbitrary earlier value; the timer is disabled, so it is not counting |
| t1 | `OUT 0x31 = 03` | `1234` | control write: bit 0 (enable) and bit 1 (clear). **The write wins over counting** |
| t2 | — | `0000` | the count was cleared and `timer_enable` went high at the end of t1 |
| t3, t4 | — | `0001`, `0002` | one increment per clock |
| t5 | `IN 0x30` | `0003` | returns the low byte `03` **and, on the same edge, saves the high byte `00`** into `hi_shadow` |
| t6 | `IN 0x32` | `0004` | returns the saved `00`: the pair (`00`, `03`) = `0003` is a value the counter really held |
| t7 | — | `0005` | still counting |

*What to notice.* The `overflow pulse` and `ovf_sticky` rows stay low (the count is nowhere near `FFFF`). `io_rdata returned` shows the value the CPU receives: `03` then `00`. After the control write the timer counts without any further software action.

#### Figure 8.3 — Why the snapshot matters

![Timer snapshot: low byte at 00FF, high byte one clock later](docs/timing/fig8_3_timer_snapshot.svg)

| Period | Bus request | `timer_count` | What happens |
|---|---|---|---|
| t0 | `IN 0x30` | `00FF` | returns `FF`; high byte `00` is saved in `hi_shadow` at this edge |
| t1 | `IN 0x32` | `0100` | the live count has already moved on, but the read returns the **saved** `00` |
| t2–t4 | — | `0101`–`0103` | counting continues |

*What to notice.* The software assembles `00:FF` = `00FF`, a value the counter really held. **Without the snapshot**, the second read would return the live high byte `01` and the program would assemble `01FF`, a value the counter *never* held and that is 256 counts wrong. This is the situation the snapshot register (design decision D5, bug #5) exists to prevent: an 8-bit bus cannot read 16 bits at once, and the counter will not wait between two `IN` instructions.

#### Figure 8.4 — Overflow, sticky flag, status read and clear

![Timer overflow, sticky flag and clear](docs/timing/fig8_4_timer_overflow_clear.svg)

| Period | Bus request | `timer_count` | What happens |
|---|---|---|---|
| t0–t2 | — | `FFFD`, `FFFE`, `FFFF` | the count approaches the top |
| t3 | `IN 0x31` | `0000` | the count wrapped at the edge ending t2. The one-clock `overflow pulse` and the sticky flag are visible in t3. The status read returns `03` = {overflow flag, enabled} |
| t4 | — | `0001` | the pulse is gone; the **sticky flag stays set** |
| t5 | `OUT 0x31 = 05` | `0002` | enable (bit 0) plus clear-overflow (bit 2). The write wins over counting, so the count **holds** for this clock and the sticky flag clears at the edge |
| t6, t7 | — | `0002`, `0003` | the count resumes; the flag is low again |

*What to notice.* The flag is *sticky*: software can read it at any time after the wrap and still learn that a wrap happened, which is the point, because polling cannot guarantee catching the one-clock pulse. A full wrap from zero takes 65 536 enabled clocks, 655.36 µs at an assumed 100 MHz. (`sample07_timer_overflow` does exactly this and retires 72 113 instructions.)

#### Figure 8.5 — Watchdog healthy: a valid kick reloads both counters

![Watchdog kicked in time](docs/timing/fig8_5_watchdog_kicked.svg)

Settings: `RELOAD = 3`, `PRESC = 1`, so the timeout is (3 + 1) × (1 + 1) = **8 clocks**.

| Period | Event | `prescaler` | `down_count` |
|---|---|---|---|
| t0–t4 | counters were loaded when the watchdog was enabled; the prescaler runs 1, 0, 1, 0 … and each wrap lowers the count | 1/0 alternating | `03`, `03`, `02`, `02`, `01` |
| t5 | **`OUT 0x53 = A5`** (valid kick) | `00` | `01` |
| t6 | both counters reloaded by the kick | `01` | `03` |
| t7–t12 | counting down again | alternating | `03` → `02` → `01` → `00` |
| t13 | **kick in the very last period** (`down_count = 00`, prescaler `00`) | `00` | `00` |
| t14 | reloaded; the valid kick **won** over the same-clock timeout | `01` | `03` |

*What to notice.* `expired`, `LED 7`, `reset_req` stay low and `cpu_rst_n` stays high for the whole figure. The kick at t13 is the worst case, one clock from failure, and it still saves the program: a valid kick has priority over a timeout in the same clock. A write of any value other than `A5` would have been ignored and the count would have continued to zero.

#### Figure 8.6 — Watchdog starved: expiry, LED 7, one-cycle reset, restart

![Watchdog starved, expiry and CPU reset](docs/timing/fig8_6_watchdog_starved_reset.svg)

Same settings, `WD_CTRL = 3` (enable and reset-on-expiry), and no kick ever arrives.

| Period | `down_count` | `expired` | `reset_req` | `cpu_rst_n` | CPU `pc` |
|---|---|---|---|---|---|
| t0–t7 | `03`, `02`, `01`, `00` (two clocks each) | low | low | high | `000` → `007`, one per clock |
| t8 | reloaded to `03` | **high (sticky)** | **high for exactly one period** | **low** | `008` |
| t9 | `03` | high | low | high | **`000`**: the CPU has restarted |
| t10–t13 | `02`, `02`, `01`, `01` (counting again) | high | low | high | `001` → `004` |

*What to notice.* (1) Expiry is detected at the edge ending t7, eight clocks after the load, and `LED 7` lights with `expired`. (2) `dsd8_top` ANDs the one-cycle `reset_req` into `cpu_rst_n`; because the CPU's reset is synchronous, the program counter returns to `000` at the next edge. (3) **The watchdog is not reset by its own pulse**: it reloads and keeps counting, and `expired` stays set until software writes port `0x54`. If the restarted program also forgets to kick, the sequence repeats after another full timeout. Compare Figures 8.5 and 8.6: the hardware is identical, only the software behaviour differs.

---

## 9. RTL synthesis with Yosys

### 9.1 What synthesis adds, and what this section contains

Simulation shows that the design *behaves* correctly. **Synthesis** shows that the Verilog can actually be turned into hardware, and shows *what* hardware: how many registers, adders, multiplexers and memory bits it needs. We used **Yosys**, an open-source synthesis tool, on two targets: the **whole design** (`dsd8_top`) and the **timer** on its own, plus each standalone module separately.

> **Status of the results.** Section 9.2 gives the steps and Section 9.3 the scripts; they use only standard Yosys commands. The **tables of counts in Section 9.6 are filled in from `make synth`**, which also writes `build/synth/summary.md` in the right format. Until those tables are filled in, no cell count, gate count or area figure is claimed in this report, and **no clock-frequency figure is claimed at all**, because Yosys alone does not do timing (Section 3.4).

### 9.2 Steps we perform to obtain the RTL design

**Figure 9.1 — The synthesis flow.** *How to read it:* each box is one Yosys command (or group of commands); the right-hand text says what it produces.

```mermaid
flowchart TD
    A[1 read_verilog<br/>Verilog source] --> B[2 hierarchy -check -top<br/>elaborate, pick the top]
    B --> C[3 proc<br/>always blocks to muxes and flip-flops]
    C --> D[4 opt<br/>clean up constants and dead logic]
    D --> E[5 stat, show<br/>RTL view: word-level cells and schematic]
    E --> F[6 synth<br/>memories, adders, muxes mapped to simple gates]
    F --> G[7 abc<br/>logic optimised into a small gate library]
    G --> H[8 stat, check<br/>gate counts, structural checks]
    H --> I[9 write_verilog<br/>gate-level netlist]
    I --> J[10 iverilog on the netlist<br/>post-synthesis simulation]
```

**Step 0 — Install and record the version.** `sudo apt install yosys graphviz` (Linux or WSL; on Windows use the OSS CAD Suite). Run `yosys -V` and write the version next to the results; counts differ between versions.

**Step 1 — Choose what to synthesize.** Only the files in `rtl/`. `tb/` and `sim/peripherals.v` (UART and SLOW_ECHO models) are simulation-only and are **not** read. *Note:* the seven standalone modules are not instantiated by `dsd8_cpu` (L1), so `hierarchy -top dsd8_top` will drop them; they are synthesized separately (Step 9) so that none goes unmeasured.

**Step 2 — Read the source.** `read_verilog -sv rtl/<file>.v`. Yosys parses the Verilog and reports syntax errors and unsupported constructs. A construct meant only for simulation (for example `$display` or delays in `rtl/`) would show up here as a warning.

**Step 3 — Elaborate: `hierarchy -check -top dsd8_top`.** This resolves every instance, applies parameters, discards modules that are not used and stops with an error if an instance names a missing module or port. *ROM image:* `instr_memory` loads its contents with `$readmemh(IMAGE)`. Yosys reads that file **while it processes the Verilog**, so the path must resolve from the directory in which you run Yosys, or the ROM is synthesized without contents. Pass a real hex file (for example the output of `dsd8asm.py`) through the module's parameter, or run from the directory that contains the default file.

**Step 4 — `proc`.** Turns every `always` block into plain hardware: `if`/`case` become multiplexers, and clocked blocks become flip-flops with their reset and enable. **Read the log at this step.** A line `Latch inferred for signal …` means a combinational block does not assign its output on every path; that is a real design bug, not a tool quirk. Verilator's lint (`make lint`) warns about the same thing from another direction.

**Step 5 — `opt`, then `stat` and `show`.** `opt` folds constants and removes logic that drives nothing. `stat` now lists the **word-level cells** (`$add`, `$mux`, `$eq`, `$dff` and so on): this is the "RTL" view of the design, where a 16-bit adder is still one cell. `show -format svg` draws it as a schematic (needs Graphviz). This is the view used to *understand* the design.

**Step 6 — `synth -top dsd8_top`.** Runs Yosys's generic flow: infers memories, turns `$add`/`$eq`/`$mux` into simple gates (`techmap`), and optimises. The hierarchy is kept, so the statistics list each module separately.

**Step 7 — `abc -g AND,NAND,OR,NOR,XOR,XNOR,MUX`.** Hands the combinational logic to the ABC optimiser and restricts it to a small gate library so the counts are easy to compare. (For an FPGA target use `synth_xilinx -family xc7` instead, which counts LUTs, flip-flops and carry chains; see `synth/synth_top_xc7.ys`.)

**Step 8 — `stat` and `check -assert`.** `stat` gives the gate-level counts. `check -assert` fails on combinational loops, wires with two drivers and undriven wires: a structural sanity check that simulation cannot give.

**Step 9 — Write the results.** `write_verilog -noattr` writes the gate-level netlist; `tee -o … stat -json` writes machine-readable statistics; `scripts/yosys_summary.py` turns them into the tables of Section 9.6. `scripts/synth_modules.sh` repeats steps 3 to 8 with each module as its own top.

**Step 10 — Post-synthesis simulation (the equivalence check we can afford).** Compile the **gate netlist** with the same unit testbench and Yosys's own cell models:

```bash
iverilog -o post.vvp tb/tb_timer.v build/synth/timer_gates.v /usr/share/yosys/simcells.v
vvp post.vvp          # must print the same PASS as the RTL run
```

(`/usr/share/yosys/` is Yosys's data directory, printed by `yosys-config --datdir`.) If the netlist passes the testbench that the RTL passed, synthesis did not change the behaviour for the cases tested. This is evidence, not a formal proof.

### 9.3 The scripts

These files are in `synth/` and `scripts/`, and `make synth` runs them (the target is in `Makefile.synth.snippet`). Run everything from the project root.

| File | What it does |
|---|---|
| `synth/synth_top.ys` | steps 1–9 for `dsd8_top`, hierarchy kept; also draws the instance tree |
| `synth/synth_timer.ys` | steps 1–9 for `timer` alone; draws the RTL-level and gate-level schematics |
| `synth/synth_top_xc7.ys` | optional: the same design mapped to Xilinx 7-series cells |
| `scripts/synth_modules.sh` | steps 3–8 for each standalone module as its own top |
| `scripts/yosys_summary.py` | turns the `*.json` statistics into Markdown tables |
| `scripts/list_ports.py` | prints each module's ports (checks Section 6.1) |

The core of `synth/synth_timer.ys`:

```text
read_verilog -sv rtl/timer.v
hierarchy -check -top timer              # step 3
proc                                     # step 4
opt                                      # step 5
tee -q -o build/synth/timer_rtl.json stat -json
show -format svg -prefix build/synth/timer_rtl -colors 1 -stretch timer
synth -top timer -flatten                # step 6
abc -g AND,NAND,OR,NOR,XOR,XNOR,MUX      # step 7
opt_clean -purge
tee -o build/synth/timer_gates.txt stat  # step 8
check -assert
write_verilog -noattr build/synth/timer_gates.v      # step 9
```

### 9.4 What the whole-design synthesis should show, and how to read it

The following is a reading guide derived from the structure of the design described in Sections 6 and 7; check each point against your own `stat` output.

| Part of the design | What Yosys should make of it | What to look for |
|---|---|---|
| `instr_memory` (512 × 16, **combinational** read) | a read-only memory, which becomes a multiplexer tree of constants in the generic flow (logic, not storage cells) | on an FPGA an *asynchronous* read cannot use a block RAM, so it maps to look-up tables |
| `data_memory` (256 × 8, combinational read, clocked write) | a memory of 2 048 bits. In the generic flow expect it to be expanded to **2 048 flip-flops plus a read multiplexer**, making it the largest single item in the gate count | mapped onto a target with RAM primitives it becomes distributed RAM instead |
| `register_file` logic inside `dsd8_cpu` | 8 × 8 = 64 flip-flops, two 8-to-1 read multiplexers of 8 bits, write-enable decoding | 64 flip-flops with enable |
| ALU logic | one 9-bit adder shared by ADD and SUB, AND/OR/XOR, two shifts, the flag logic, and a result multiplexer | a single adder cell, not two |
| `pc` | 9 flip-flops, an incrementer, a 2-way multiplexer for the branch target | |
| retire record | tens of flip-flops that exist only for the testbench; if the top level leaves them unconnected, Yosys removes them | a lower flip-flop count than the sum of the RTL declarations is normal and good |
| `io_bus` | an 8-bit port comparator per peripheral, a read multiplexer, the LED and seven-segment registers | |
| `timer`, `watchdog_timer` | see Section 9.5 for the timer; the watchdog adds a down-counter, a prescaler, an 8-bit comparator against the key `A5`, and the sticky flag | |
| the seven standalone modules | **absent from `dsd8_top`'s numbers** (L1); present only in the per-module table | state this in the report: their cost is *not* part of the board design |

### 9.5 RTL synthesis of the timer in detail

The timer is small enough to follow from the Verilog line to the individual hardware element. This subsection does that.

**Figure 9.2 — The timer as the synthesis flow sees it.** *How to read it:* boxes are the hardware elements `proc` and `synth` create from the source; arrows show data flow. The count register and the incrementer form a loop: the register's output goes through the adder and back to its input.

```mermaid
flowchart LR
    BUS[bus request<br/>rd, wr, port, wdata] --> DEC[port decode<br/>8-bit equality compares<br/>0x30, 0x31]
    DEC --> CTRL[control write<br/>enable, clear, clear-ovf]
    CTRL --> EN[enable flip-flop]
    CTRL --> CNT
    EN --> CNT[16-bit count register<br/>sync reset, enable]
    CNT --> INC[16-bit incrementer<br/>count + 1]
    INC --> CNT
    CNT --> FULL[16-input AND<br/>count == FFFF]
    FULL --> OVF[sticky overflow flip-flop<br/>and one-clock pulse]
    DEC --> SNAP[8-bit snapshot register<br/>loads count 15:8 on read of 0x30]
    CNT --> SNAP
    CNT --> MUX[read multiplexer<br/>0x30 low byte, 0x31 status, 0x32 snapshot, else 0]
    EN --> MUX
    OVF --> MUX
    SNAP --> MUX
    MUX --> OUT[rdata]
```

**Table 9.1 — From a line of the timer RTL to a hardware element.** *How to read it:* left column is the behaviour described in Section 8.1 (and implemented in `rtl/timer.v`); right column is what synthesis builds from it.

| Behaviour in the RTL | Hardware element after `proc` / `synth` |
|---|---|
| `timer_count <= timer_count + 1` while enabled | a **16-bit adder** (`$add`) with constant 1 → after `techmap` a chain of half-adders: XOR gates for the sum and AND gates for the carry (on Xilinx 7-series, the dedicated carry chain) |
| the 16-bit count register | **16 flip-flops**, clocked, with synchronous reset and an enable (`$sdffe`) |
| control write wins over counting; bit 1 clears the count | a multiplexer in front of the count register: clear → `0000`, control write → hold, otherwise the incremented value |
| `rd && port == 8'h30`, `wr && port == 8'h31` | two **8-bit equality comparators** against constants (a few AND/NOT gates each) combined with `rd` / `wr` |
| enable (bit 0) and sticky overflow (bit 1) | **two flip-flops** with write-enable from the control decode |
| count passes `FFFF → 0000` | a **16-input AND** (`$reduce_and`) of the count bits, setting the sticky flop and the pulse flop |
| `hi_shadow <= timer_count[15:8]` on a read of `0x30` | **8 flip-flops** with enable; no logic on their data inputs, only the enable decode |
| `case (port)` for `rdata` | an **8-bit multiplexer** with three inputs and a constant-zero default (`$pmux`) |
| `ready = 1` | **no cell at all**: a constant 1 on the output port |
| reset: count 0, disabled, flag clear | the synchronous-reset input of each flip-flop |

**Expected sequential size.** State bits = 16 (count) + 1 (enable) + 1 (sticky flag) + 8 (snapshot) = **26**, plus **1** if the one-clock overflow pulse is its own register: expect **26 or 27 flip-flops** in the gate-level count, and **no latches**. The one adder should appear **once**, 16 bits wide.

**Expected combinational size.** The incrementer dominates: roughly one XOR and one AND per bit of the count. The two port comparators, the 16-input AND and the 8-bit read multiplexer together are smaller than the incrementer. This is a **structural expectation**, not a measured count; record the real numbers in Table 9.3.

**Critical path (reading, not measurement).** The longest path is the carry through the incrementer from the count register, through the clear/hold multiplexer, back to the count register's input. The overflow compare runs in parallel with it. This path is much shorter than the CPU's ROM-to-registers path (Section 15, bottleneck 1), so **the timer is not what limits the clock**. No delay in nanoseconds is claimed.

**How the timer differs from the watchdog in hardware.** The timer counts *up* and compares against `FFFF`; the watchdog counts *down* through a prescaler and compares against `0`, and has an 8-bit comparator that checks the key `A5` before it reloads. The timer has the snapshot register; the watchdog has none. The timer never drives the CPU reset; the watchdog's `reset_req` does.

**Checks performed on the timer netlist.**

| Check | How | Pass condition |
|---|---|---|
| no inferred latches | read the `proc` log; `$dlatch` count in `stat` | none |
| one 16-bit adder | `stat` at the RTL stage | `$add` count 1 |
| flip-flop count | `stat` at the gate stage | 26 or 27 |
| structural sanity | `check -assert` | no error |
| same behaviour as RTL | Step 10 with `tb/tb_timer.v` | same PASS |

### 9.6 Results to record

Run `make synth`; it writes `build/synth/summary.md`. Paste its tables here, and put the Yosys version in the caption.

**Table 9.2 — Whole design (`dsd8_top`, Yosys ⟨version⟩).**

| Stage | Cells | Flip-flop cells | Latch cells |
|---|---:|---:|---:|
| RTL (after `proc`, `opt`) | ⟨from run⟩ | ⟨from run⟩ | ⟨from run⟩ |
| generic (after `synth`) | ⟨from run⟩ | ⟨from run⟩ | ⟨from run⟩ |
| gates (after `abc`) | ⟨from run⟩ | ⟨from run⟩ | ⟨from run⟩ |

**Table 9.3 — Timer alone (Yosys ⟨version⟩).**

| Stage | Cells | Flip-flop cells | Latch cells | Expected |
|---|---:|---:|---:|---|
| RTL | ⟨from run⟩ | ⟨from run⟩ | ⟨from run⟩ | one 16-bit `$add` |
| generic | ⟨from run⟩ | ⟨from run⟩ | ⟨from run⟩ | 26 or 27 flip-flops, 0 latches |
| gates | ⟨from run⟩ | ⟨from run⟩ | ⟨from run⟩ | same |

**Table 9.4 — Each module as its own top.** One row per module from `scripts/synth_modules.sh`: gate cells, flip-flop cells, latch cells. ⟨from run⟩

**Figures to include.** `build/synth/top_hierarchy.svg` (instance tree), `build/synth/timer_rtl.svg` (word-level timer schematic: compare it with Figure 9.2), `build/synth/timer_gates.svg` (gate-level timer). Copy them to `doc/img/` and link them here.

**Limits of this synthesis.** The counts are for a *generic gate library*, not for any real chip. Yosys gives no timing and no routing. The FPGA mapping (`synth_top_xc7.ys`) gives look-up-table and flip-flop counts but is still not place-and-route. Post-synthesis simulation on the timer is evidence of equivalence for the tested cases only. See Section 17, L15 and L19.

---

## 10. Process of development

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

## 11. Module-by-module implementation and integration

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

## 12. Reported bugs and how they were resolved

The Git history was not available when this table was written, so **no commit hashes or time costs are recorded**. Fill in the commit IDs from `git log` before submission. *Found by* values: unit test, conformance diff, build, review, inspection.

| # | Where | Symptom | Found by | Fix / status |
|---|---|---|---|---|
| 1 | `rtl/dsd8_cpu.v` | **ADD never set the carry flag.** `0xFF + 0x01` left C = 0, so `BCS` after an ADD went the wrong way; the first samples passed because none used carry after an ADD | directed flags program diffed against the golden trace (`sample08_flags_carry`) | sum widened to 9 bits before taking the carry; regression `sample08_flags_carry.asm` — **fixed** |
| 2 | `rtl/prog_counter.v` | **Nothing compiled** (0/11 unit tests, 0/8 programs): `'prog_counter' has already been declared`. A merge kept two copies of the module | `make test` on a fresh copy | placeholder copy deleted; afterwards 11/11 unit tests — **fixed** |
| 3 | `tools/dsd8sim.py` vs our peripherals | `sample04`–`07` differ at the first peripheral read (golden model answers 0x00 for the watchdog, returns 0 for timer status/high byte, and never advances the timer count) | `make conformance`, first differing line; confirmed by reading the golden model | **open** — needs a watchdog and 16-bit-timer model in a *copy* of the golden simulator (Section 17) |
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

## 13. Testbench design strategy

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

**What the ALU random test does and does not show.** It checks `alu.v` — the standalone module — against a reference. Because the integrated core does not instantiate `alu.v`, this does **not** by itself verify the arithmetic inside `dsd8_cpu`; that is checked only through the conformance programs. Corner operands are driven against a constant `0x01` for ADD and SUB only, and no coverage counters are printed, so R25 is only partly evidenced (Section 17, L5).

---

## 14. Performance on our testbenches and on others'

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

**Why the four differ (confirmed by reading `tools/dsd8sim.py`).** The supplied golden model implements only the standard reference timer: it never increments `timer_count`, returns 0 for `0x31` and `0x32`, and has no watchdog ports at all. In the golden trace of `sample05`, the line `IN R7, 0x54` (`ee54`) therefore shows `rf_data = 00`, whereas the program's own comment expects `0x03`. The comments in `sample06` and `sample07` say the golden simulator counts one timer tick per instruction; **the supplied `dsd8sim.py` does not do this**. Closing the gap needs a model of our peripherals in a copy of the simulator (Section 17, L2).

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

## 15. CPI, bottlenecks and possible design improvements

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
| Replace the model-derived diagrams of Sections 7.2 and 8.3 with GTKWave captures | evidence from the RTL itself rather than from the model | run each sample with `$dumpvars`, export screenshots |

---

## 16. Key takeaways, challenges and lessons learned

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

## 17. Known limitations and open items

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
| L19 | **Yosys results not recorded** | scripts and procedure are in Section 9; run `make synth`, then fill Tables 9.2 to 9.4. Until then no synthesis figure is claimed |
| L20 | **Timing diagrams are model-derived** | Figures 7.6–7.10 and 8.2–8.6 come from the golden-simulator results and the RTL timing rules, not from a waveform dump |

---

## 18. References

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
15. C. Wolf et al. *Yosys Open SYnthesis Suite: manual and command reference.* <https://yosyshq.net/yosys/documentation.html>
16. Graphviz. *Graphviz documentation* (used by Yosys `show`). <https://graphviz.org/documentation/>

> Keep this list to sources you actually used. Remove any entry the team did not consult.

---

## 19. How to run everything

Install Python 3, Make, Icarus Verilog 12 and Verilator (Windows: add them to `PATH`, or use WSL). From the project root:

| Command | What it does |
|---|---|
| `make lint` | Verilator `-Wall` static check of `rtl/` |
| `make test` | compiles and runs all 11 unit testbenches (`PASS` / `FAIL`) |
| `make conformance` | assembles each program in `tests/conformance/`, runs the golden simulator and the RTL, diffs the traces |
| `make synth` | Yosys synthesis of the timer, the whole design and each module; writes `build/synth/summary.md` (add the target from `Makefile.synth.snippet`) |
| `python3 scripts/list_ports.py` | print every module's ports, directions and widths |
| `make all` | lint, then unit tests, then conformance |
| `python3 scripts/run_conformance.py sample05_watchdog_hang` | one program only |
| `python3 tools/dsd8asm.py tests/conformance/sample01_multiply.asm -o program.hex --listing sample01.lst` | assemble one program |
| `python3 tools/dsd8sim.py program.hex --trace gold.trace --state-out state.json` | golden trace and final state |
| `gtkwave cpu_waveform.vcd cpu_waveform.gtkw` | open the CPU waveform once a VCD exists (`view_waveform.bat` on Windows) |
| open `index.html` | interactive demo page (cycle stepper, watchdog and timer models) |

**Expected today:** `make test` prints `11 / 11 passed`; `make conformance` prints `4 / 8 passed`, with the four peripheral programs listed as differing at a peripheral read.

---

## 20. Video

Video link: **to be added once the video is uploaded.**

The required 5–10 minute video follows the order of this README: project goal and team (§1, §4) → base CPU and instruction execution (§6, §7) → assembler and trace comparison (§3, §13) → timer (§8.1) → watchdog, healthy and missed-kick demonstrations (§8.2) → results, CPI and limitations (§14, §15, §17) → lessons learned (§16). Every member speaks about the modules they own (§1).

---

## 21. Repository layout

```text
rtl/            13 Verilog files: dsd8_top, dsd8_cpu, prog_counter, instr_memory, instr_decoder,
                register_file, alu, flags_reg, data_memory, control_unit, io_bus,
                timer (16-bit), watchdog_timer
tb/             11 unit/system testbenches + the supplied harness tb_dsd8.v
tests/          conformance/ : sample01 .. sample08 assembly programs
tools/          dsd8asm.py (assembler), dsd8sim.py (golden simulator)        [supplied]
sim/            peripherals.v: UART and SLOW_ECHO models                     [supplied]
scripts/        run_unit_tests.py, run_conformance.py, lint.sh, view_waveform.py, install_hooks.sh,
                synth_modules.sh, yosys_summary.py, list_ports.py
synth/          synth_top.ys, synth_timer.ys, synth_top_xc7.ys   (Yosys scripts, Section 9)
doc/            report and bug-log templates, img/ (overview, delegation, timer, watchdog figures)
docs/timing/    conceptual timing drawings (SVG); fig7_6 .. fig7_10 (base CPU) and fig8_2 .. fig8_6 (timer, watchdog)
documentation/  README_TIMER.md, README_WATCHDOG.md, PRESENTATION_VISUALS.md, diagrams/
githooks/       pre-push hook          Makefile, run_tests.py/.bat/.ps1, view_waveform.bat
index.html      interactive demo page
.github/        CI workflows, CODEOWNERS, issue and PR templates (confirm committed)
```
