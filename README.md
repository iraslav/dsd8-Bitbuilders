# 8-bit DSD-8 Processor with Integrated Programmable Timer and Watchdog Counter

## 1. Introduction

DSD-8 is an educational 8-bit Harvard-architecture processor designed in Verilog HDL by **Team Bit Builders** for Digital System Design at Sukkur IBA University. It executes arithmetic, logic, memory, branching and I/O instructions using a fixed instruction set. Our extension addresses two practical embedded-system needs: hardware time measurement and recovery from missed software servicing.

The intended design combines a **16-bit programmable timer** with a **watchdog counter**, accessed through existing IN/OUT instructions without changing the ISA. The watchdog is integrated in the supplied RTL; the standalone timer in the supplied ZIP is currently 8-bit. The 16-bit architecture below follows the supplied Timer Mind Map and is not a verified integrated implementation.

| CPU datapath | Instruction word | Timer target | Saved trace matches |
| :---: | :---: | :---: | :---: |
| **8 bits** | **16 bits** | **16 bits** | **240 / 240** |

### what does the system actually do?

A small embedded controller that must calculate a result, wait for a defined interval and recover if its program stops making progress. The CPU performs the calculation. The timer acts like a stopwatch running alongside the CPU. The watchdog acts like a supervisor that expects periodic confirmation that the program is still making progress. These are three distinct jobs, carried out by hardware working together.

**Reading guide:** [Architecture](#2-system-overview) → [Instruction execution](#3-from-assembly-to-hardware-the-execution-story) → [Timer](#4-add-on-a-16-bit-programmable-timer-intended-design) → [Watchdog](#5-add-on-b-watchdog-counter-supplied-rtl) → [Waveforms](#timing-diagrams-and-waveform-analysis) → [Verification](#6-verification-and-measured-instruction-frequency).

A **bit** is a binary digit, a **byte** is eight bits, a **register** stores a value, and a **clock edge** is the instant at which synchronous hardware updates its stored state. Hexadecimal numbers have base 16; `0xFF` means 255, not 99. An instruction is a command encoded as bits; a clock cycle is a unit of hardware time. They are not generally interchangeable.

## 2. System overview

```mermaid
flowchart TD
    PC[9-bit program counter] --> ROM[512 x 16 instruction ROM]
    ROM --> DEC[Instruction decoder]
    DEC --> CU[Control unit]
    DEC --> RF[8 x 8 register file]
    RF --> ALU[8-bit ALU]
    ALU --> FLAGS[ZNVC flags]
    FLAGS --> CU
    RF --> RAM[256 x 8 data RAM]
    RF --> BUS[8-bit I/O bus]
    ALU --> WB[Writeback MUX]
    RAM --> WB
    BUS --> WB
    WB --> RF
    CU -. controls .-> PC
    CU -. controls .-> WB
    CU -. controls .-> BUS
    BUS <-->|Implemented| WD[Watchdog counter]
    BUS <-.->|Intended integration| TM[16-bit timer]
    WD --> LED[LED 7 alarm]
    WD --> RESET[Optional CPU reset]
    classDef core fill:#173b65,color:#fff,stroke:#173b65;
    classDef timer fill:#087f75,color:#fff,stroke:#087f75;
    classDef watchdog fill:#9a580c,color:#fff,stroke:#9a580c;
    class PC,ROM,DEC,CU,RF,ALU,FLAGS,RAM,WB,BUS core;
    class TM timer;
    class WD,LED,RESET watchdog;
```

*Logical architecture; dashed timer connection denotes proposed integration.*

| Specification | Value |
|---|---|
| Architecture | Harvard, separate instruction and data memories |
| Registers | R0–R7, each 8-bit |
| Program counter | 9-bit |
| Instruction memory | 512 words × 16 bits |
| Data memory | 256 bytes |
| Opcode | 4 bits; 16 opcode values |
| Flags | Zero, Negative, Carry, Overflow |
| I/O | 8-bit address and data, ready handshake |

### How to read the architecture diagram

Follow the solid arrows to understand data movement and dashed arrows to understand control or intended connections. The PC sends an address, not an instruction. The ROM returns the instruction at that address. The decoder separates its fields. The control unit tells the datapath which operations to perform. The writeback multiplexer chooses which result is stored in the register file. The I/O bus connects the core to external devices; neither peripheral is part of the ALU.

| Hardware block | Input | What happens inside | Output / next destination |
|---|---|---|---|
| Program counter | Clock, reset, next-address controls | Holds, increments or loads a 9-bit address | ROM address |
| Instruction ROM | PC address | Selects one stored 16-bit word | Instruction decoder |
| Decoder | Instruction word | Extracts fields by bit slicing | Opcode, register indices, immediate, port |
| Control unit | Opcode, flags, ready | Selects operation and enables | PC, register, ALU, memory and bus controls |
| Register file | Register indices, write data | Selects two operands; stores enabled writes | 8-bit operand values |
| ALU | Operands and operation | Computes arithmetic or logic | Result and candidate flags |
| Flags register | Candidate flags, enable | Stores condition flags | Branch decision logic |
| Data RAM | Address, data, write enable | Reads or stores a byte | Writeback data |
| I/O bus | Address, data, read/write strobes | Selects peripheral and handles ready | Peripheral data and completion |

Why Harvard architecture? Instructions and data have separate address spaces and storage, so the 16-bit instruction width does not require a 16-bit CPU datapath. The 9-bit PC addresses 512 instruction words because 2⁹ = 512. The eight general-purpose registers need three selection bits because 2³ = 8.

## 3. From assembly to hardware: the execution story

```mermaid
flowchart LR
    A[VS Code: assembly] --> B[Python two-pass assembler]
    B --> C[HEX image]
    C --> D[Instruction ROM]
    D --> E[Fetch]
    E --> F[Decode]
    F --> G[Execute]
    G --> H[Writeback / retire]
    H --> E
```

1. Write an assembly program in the editor.
2. `tools/dsd8asm.py` resolves labels and encodes machine instructions directly into a HEX image. No separate linker is needed for this toolchain.
3. Load the HEX image into instruction memory. Reset initializes the program counter and architectural registers.
4. The PC selects an instruction; the decoder extracts opcode and operand fields.
5. The control unit selects the relevant operation and enables the required registers, ALU, memory or I/O path.
6. At retirement, architectural side effects are committed and the PC advances or branches. I/O instructions can wait for `io_ready`.

### The story begins before the CPU is switched on

The editor is simply where a person writes human-readable commands. The assembler is a software tool running on the host computer, not inside DSD-8. Its first pass determines label addresses; its second pass encodes instructions and resolves label references. The HEX file is a representation of the machine words. The Verilog ROM loads this image with `$readmemh`. Unlike a conventional object-file toolchain, this assembler does not need a separate linker or object-to-HEX stage.

Once reset is asserted, the PC and architectural registers return to their initial state. When reset is released, the PC selects address zero. The instruction travels through combinational decoding and execution logic. At the active clock edge, enabled registers capture their next values. The next PC selects the following instruction. This repeats until a branch redirects execution, an I/O operation waits, or HLT stops instruction execution. Fetch, decode and execute describe logical stages, not necessarily three separate cycles in this implementation.

### Worked instruction example

```asm
LDI R0, 0x03
LDI R1, 0x05
ADD R2, R0, R1
```

| Instruction | Machine word | Result |
|---|---|---|
| `LDI R0, 0x03` | `1003` | R0 = 3 |
| `LDI R1, 0x05` | `1205` | R1 = 5 |
| `ADD R2, R0, R1` | `4408` | R2 = 8, flags = 0000 |

```
LDI R0, 0x03
  0001     000      0       00000011
  opcode   rd       reserved immediate
  [15:12]  [11:9]   [8]      [7:0]
```

| Format | Instructions | Fields |
|---|---|---|
| R | ADD, SUB, AND, OR, XOR, SHL, SHR, CMP | opcode, rd, rs1, rs2, reserved |
| I | LDI | opcode, rd, reserved, imm8 |
| M | LD, ST | opcode, data register, address register, reserved |
| J | JMP, conditional branches | opcode, condition, addr9 |
| P | IN, OUT | opcode, register, direction, port8 |

### Follow the three instructions through the datapath

| Before the active edge | Control action | State after the edge |
|---|---|---|
| PC=0, ROM=1003 | Select immediate 03, enable R0 write | R0=03, PC=1 |
| PC=1, ROM=1205 | Select immediate 05, enable R1 write | R1=05, PC=2 |
| PC=2, ROM=4408 | Select R0 and R1, ALU adds 3+5, enable R2 and flags | R2=08, PC=3 |

For ADD, the flags are zero because the result is nonzero, positive, does not produce unsigned carry and does not cause signed overflow. For LDI the flags are not updated. For LD, the register operand supplies a RAM address and the returned byte goes to writeback. For ST, the CPU stores a register value into RAM. A conditional branch examines the saved flags to choose the next PC. An OUT writes a register value to a peripheral port; IN reads a byte into a CPU register. A ready handshake determines whether an I/O transaction can complete.

The four flags answer different questions: **Z** asks whether the result is zero; **N** reflects its most significant bit; **C** represents carry (or no borrow for subtraction); **V** indicates signed arithmetic overflow. Retirement means the instruction has completed architecturally, making the trace useful for comparing implementations.

## 4. Add-on A: 16-bit programmable timer (intended design)

The timer is a hardware stopwatch. Once enabled, it counts independently of CPU instruction execution as long as its clock is running. Its 65,536 counting states provide 256 times the capacity of an 8-bit timer.

```mermaid
flowchart TD
    CPU[CPU IN / OUT] <--> DEC[Address decoder and readback MUX]
    DEC --> CTRL[Control register]
    DEC --> P[Prescaler configuration]
    CLK[System clock] --> PH[Prescaler phase counter]
    PH --> CMP{Phase equals PRESC?}
    P --> CMP
    CMP -->|No: increment phase| PH
    CMP -->|Yes: clear phase and tick| EN[Clock enable]
    CTRL --> EN
    EN --> REG[16-bit count register]
    REG --> INC[16-bit incrementer +1]
    INC --> REG
    REG --> OV[Overflow detection]
    REG --> SNAP[Snapshot high byte]
    REG --> LO[Low byte]
    SNAP --> DEC
    LO --> DEC
    classDef t fill:#087f75,color:#fff,stroke:#087f75;
    class REG,INC,EN t;
```

### Internal operation

- **Control register:** enable, clear and mode configuration.
- **Prescaler:** compares an internal phase counter to the programmed value and generates one enable tick every `PRESC + 1` clocks.
- **Counter:** 16 flip-flops store the value; incrementer and selection logic choose hold, clear or increment. All sequential elements can share the system clock.
- **Overflow:** the transition `FFFF → 0000` generates an overflow event; the intended design retains a sticky flag.
- **Readback:** reading the low byte snapshots the high byte to prevent inconsistent two-byte reads while the counter advances.

### Inside the timer: a clock-by-clock story

Initially the timer is disabled and its count is zero. The CPU writes a prescaler configuration and then a run command through OUT. The address decoder recognizes the intended timer port and activates the corresponding register write. The timer does not execute assembly itself: it sees hardware address, data and control signals.

Once enabled, the prescaler phase counter increments on system-clock edges. For PRESC=3, phases 0, 1, 2 and 3 represent four clock intervals. When the old phase reaches 3, the next rising edge clears the phase and increments the main counter. The tick is a clock-enable event, not necessarily a separate clock net. This allows the counter to share the system clock with the CPU.

The 16-bit counter is storage plus next-state logic. A conceptual implementation uses sixteen D flip-flops, an incrementer and a multiplexer. The incrementer calculates the next value continuously; the multiplexer selects zero for clear, the old count for hold, or the incremented value for a valid tick. The register captures that selected value at the rising edge.

```mermaid
flowchart LR
    Q[Current count Q] --> INC[16-bit incrementer Q + 1]
    Q --> MUX[Next-state MUX]
    INC --> MUX
    ZERO[Zero for clear] --> MUX
    CTRL[Enable / tick / clear] -.-> MUX
    MUX --> FF[16 D flip-flops]
    CLK[System clock] --> FF
    FF --> Q
```

When the lower byte is FF, the next increment carries into the upper byte: `00FF → 0100`. When all sixteen bits are one (`FFFF`), the next increment wraps to `0000` and sets overflow. A sticky flag keeps the event visible even if software reads it later. No CPU arithmetic instruction is needed for these increments.

### Proposed timer register map

| Port | Register | Purpose |
|---|---|---|
| `44` | CTRL | Run, clear, watchdog mode, reset enable |
| `45` | PRESC | Clock division configuration |
| `46` | CNT_LO | Read low byte first |
| `47` | CNT_HI | Read frozen high byte |
| `48` / `49` | LIMIT_LO / HI | Limit for the combined-mode proposal |
| `4A` | KICK | Service combined-mode watchdog with A5 |

The last three ports describe the combined-mode option in the mind map, distinct from the actual separate watchdog at ports `50–55`. Port addresses are hexadecimal and require final integration confirmation.

### Example configuration

```asm
LDI R0, 0x03
OUT 0x45, R0
LDI R0, 0x01
OUT 0x44, R0
```

The first LDI places 03 in R0; the first OUT routes it to PRESC. The second LDI replaces R0 with 01; the second OUT sets the run bit. These are proposed port assignments, not a claim that the program works against the supplied ZIP. After configuration, the CPU can perform unrelated calculations while the timer continues counting.

### Conceptual timing diagram — divide by four

```text
Clock edge   0    1    2    3    4    5    6    7    8
Phase        0    1    2    3    0    1    2    3    0
Tick event   .    .    .    .    *    .    .    .    *
Timer        0    0    0    0    1    1    1    1    2
```

### Why two reads?

```mermaid
flowchart TD
    C[Timer value 0x1234] --> H[High byte 0x12 = 18]
    C --> L[Low byte 0x34 = 52]
    L --> R1[IN R1, 0x46]
    H --> R2[IN R2, 0x47]
    R1 --> V[18 x 256 + 52 = 4660 ticks]
    R2 --> V
```

The high byte `0x12` equals 1×16+2 = 18; the low byte `0x34` equals 3×16+4 = 52. The high byte occupies bits 15–8, so its positional weight is 2⁸ = 256. Combining the bytes gives 18×256+52 = **4660**. The CPU can retain this as a pair of registers; the decimal conversion is for interpretation and does not require a native 16-bit arithmetic instruction.

Why snapshot? If the live counter changes from `00FF` to `0100` between reads, reading low first and live high second would falsely return `01FF`. Saving the high byte at the low-byte read gives a coherent sample of `00FF` instead. The timer can continue running throughout the two reads.

At an assumed 100 MHz clock and `PRESC = 3`, each tick is 40 ns; 4660 ticks represent 186.4 µs, assuming no wrap and counting from zero.

| Division | Tick period at 100 MHz | Time to overflow |
|---:|---:|---:|
| 1 | 10 ns | 0.65536 ms |
| 4 | 40 ns | 2.62144 ms |
| 16 | 160 ns | 10.48576 ms |
| 64 | 640 ns | 41.94304 ms |
| 256 | 2.56 µs | 167.77216 ms |

`tick period = (PRESC + 1) / f_clk`  
`overflow interval = 65536 × tick period`

## 5. Add-on B: watchdog counter (supplied RTL)

The watchdog detects missed servicing rather than every possible CPU fault. Firmware periodically writes `0xA5` to reload the watchdog. If servicing stops, the watchdog sets a sticky expired flag and optionally requests a CPU reset.

```mermaid
flowchart TD
    A[Configure reload and prescaler] --> B[Enable watchdog]
    B --> C{Valid kick?}
    C -->|Yes| D[Reload counters]
    D --> C
    C -->|No| E[Advance prescaler / countdown]
    E --> F{Timeout?}
    F -->|No| C
    F -->|Yes| G[Sticky expired flag and LED 7]
    G --> H{Reset enabled?}
    H -->|Yes| I[One-cycle reset request]
    H -->|No| J[Continue monitoring]
    I --> J
    J --> C
```

| Port | Register | Function |
|---|---|---|
| `0x50` | WD_CTRL | Bit 0 enable, bit 1 reset-on-expiry |
| `0x51` | WD_RELOAD | 8-bit reload value |
| `0x52` | WD_PRESC | 8-bit prescaler reload |
| `0x53` | WD_KICK | Write A5 to service |
| `0x54` | WD_STATUS | Expired and enabled flags; write clears expired |
| `0x55` | WD_COUNT | Current 8-bit down-counter |

```text
Normal:    3 → 2 → 1 → KICK → 3 → 2 → KICK → 3 ...
Fault:     3 → 2 → 1 → 0 → EXPIRE / reload
Alarm:     0   0   0   0   1 (sticky)
```

`Timeout cycles = (WD_RELOAD + 1) × (WD_PRESC + 1)`

The top level combines the external reset and watchdog reset request (`cpu_rst_n = rst_n & ~wd_reset_req`). LED 7 combines normal software LED output with the watchdog alarm. A valid kick takes priority over countdown expiration. A watchdog cannot detect a faulty program that keeps servicing it or a stopped shared clock.

### Watchdog: what happens from enable to recovery?

A typical configuration writes reload=3 to port 51, prescaler=0 to port 52, and control=3 to port 50 (enable and reset-on-expiry). On the disabled-to-enabled transition the hardware loads the configured reload and prescaler values. The prescaler counts down and generates a countdown event when its old value is zero. With prescaler=0, each clock is such an event. A valid write of A5 to port 53 reloads both counters before the normal countdown logic can expire them. An incorrect kick value does not service the watchdog.

If no kick arrives, the counter goes 3 → 2 → 1 → 0. On the following tick, the old count is zero: the hardware records expiry, reloads the count, and asserts reset request when enabled. The reset request resets the CPU through the top-level reset wiring, not the watchdog itself. The CPU begins again at the initial address after reset; the sticky expired flag remains until cleared by software or external reset. A reset does not repair a persistent program bug, but it provides a recovery opportunity.

```mermaid
flowchart LR
    BUS[I/O writes] --> KEY[Address and A5 key check]
    BUS --> CFG[Reload / prescaler / control]
    CLK[System clock] --> PRE[Prescaler countdown]
    CFG --> PRE
    PRE --> DOWN[8-bit down-counter]
    CFG --> DOWN
    KEY --> DOWN
    DOWN --> ZERO[Old count equals zero]
    ZERO --> FLAG[Sticky expired flag]
    FLAG --> LED[LED 7]
    ZERO --> REQ[Optional reset request]
    REQ --> CPU[CPU reset]
```

The normal timer and watchdog differ in intent: the timer measures elapsed ticks by counting up; the implemented watchdog counts down to a deadline and reacts to a missing service. A fault-free program must service the watchdog at appropriate progress checkpoints, not simply in every loop regardless of health.

## Timing diagrams and waveform analysis

These diagrams are explanatory, not fresh simulator captures. Edge-event rows identify the edge at which an action occurs; stored state is shown after that edge unless specified otherwise.

### Timing 1 — Instruction execution

![Instruction execution](docs/timing/cpu.svg)

**Read this waveform left to right.** E0 represents reset, so R0, R1 and R2 are zero. At E1, LDI loads 03 into R0. At E2, the second LDI loads 05 into R1 while R0 retains 03. At E3, ADD captures 08 in R2. The PC row shows the post-edge next address, so PC=003 at E3 does not mean ADD was stored at address 003; ADD was fetched at address 002. Each retire event corresponds to one completed instruction. Fetch/decode/execute are logical operations, not separate mandatory clock cycles. The expected result is R2=08.

### Timing 2 — I/O ready handshake

![I/O ready handshake](docs/timing/io.svg)

**Why the flat PC row matters:** the I/O request is pending at address 004. At E0–E2, ready is low, so the CPU must hold PC=004 and must not retire the instruction. At E3, ready is high and the transaction completes: retire is asserted and the next PC becomes 005. E4 shows the next address already available. This prevents the CPU from silently skipping an unfinished peripheral operation. This diagram illustrates the required protocol, not a fresh capture.

### Timing 3 — Prescaler divide-by-four

![Prescaler divide-by-four](docs/timing/prescaler.svg)

Start at E0 with phase=0 and count=0000. E1, E2 and E3 increase only the phase counter. At E4 the old phase is 3, so phase returns to 0 and count becomes 0001. E5–E7 repeat the phase progression; at E8 the count becomes 0002. Notice that clock edges occur more frequently than timer increments. At an assumed 100 MHz clock, four cycles are 40 ns, so two ticks represent 80 ns. This is the intended prescaled timer behavior.

### Timing 4 — Low-byte carry and 16-bit overflow

![Low-byte carry and 16-bit overflow](docs/timing/rollover.svg)

This diagram zooms in near the upper limit. At E0 the count is FFFC; E1, E2 and E3 advance it to FFFD, FFFE and FFFF. At E4, the next tick produces 0000, the overflow event is asserted, and both bytes become zero. At E5 the counter advances to 0001 but the sticky flag remains set. The same binary carry principle causes 00FF to become 0100 at an earlier boundary. The sticky status lets software discover that a wrap occurred, even after the one-cycle event has ended.

### Timing 5 — Coherent two-byte read

![Coherent two-byte read](docs/timing/snapshot.svg)

The counter-before-edge row is deliberately different from the post-edge register rows. At E1 the CPU reads low byte FF from the pre-edge value 00FF, and the timer saves high byte 00. By E2 the live count is 0100, but reading the high-byte port returns saved 00 into R2. R1 remains FF. The coherent result is therefore 00FF (255 ticks), not 01FF (511 ticks). E3 demonstrates that the live counter can continue without modifying the captured CPU register pair.

### Timing 6 — Watchdog kick, timeout and reset

![Watchdog kick, timeout and reset](docs/timing/watchdog.svg)

At E0 the enabled watchdog contains 3. E1 and E2 decrement to 2 and 1. At E3 a valid kick reloads 3, avoiding expiry. E4–E6 decrement to 2, 1 and 0. At E7 the old count is zero, so the timeout occurs: count reloads to 3, expired becomes 1 and reset request becomes 1. The active-low CPU reset signal goes low for that request. At E8 reset request returns to 0 and monitoring continues, with expired still latched. The watchdog itself is not reset by its CPU reset request. This is why reload=3 and prescaler=0 gives four clocks from reload to expiry, not three.

## 6. Verification and measured instruction frequency

```mermaid
flowchart LR
    A[Assembly test] --> B[HEX]
    B --> C[Python golden simulator]
    B --> D[Verilog RTL testbench]
    C --> E[Golden trace]
    D --> F[DUT trace]
    E --> G[Compare retirement records]
    F --> G
    G --> H[Match or first mismatch]
```

Saved trace files in `build/conformance/` were compared directly; all five pairs matched line for line. This is archival evidence, not a fresh simulation run or proof of full peripheral correctness.

| Sample | Retirement records | Saved match |
|---|---:|---|
| Multiply | 51 | Yes |
| Population count | 44 | Yes |
| Fibonacci | 65 | Yes |
| Watchdog normal | 28 | Yes |
| Watchdog hang | 52 | Yes |
| **Total** | **240** | **240/240** |

### How the tests establish correctness

The same program is assembled into one HEX image for both the reference simulator and RTL testbench. The reference simulator models the specified architectural behavior; the DUT (device under test) is the Verilog processor. At each retirement, a trace records the instruction and its architectural effects. Comparing in retirement order rather than wall-clock order allows different legal execution latencies to be compared. A mismatch points to the first divergent instruction, which can then be investigated using the PC, operands, flags and waveform. The five saved matches are useful evidence but do not prove every instruction, external peripheral or fault case has been tested.

### Instruction execution frequency (actual saved traces)

| Instruction | Count | Share | Relative frequency |
|---|---:|---:|---|
| Bcc | 57 | 23.8% | ████████████████████████ |
| SUB | 48 | 20.0% | ████████████████████ |
| LDI | 35 | 14.6% | ███████████████ |
| ADD | 29 | 12.1% | ████████████ |
| OUT | 16 | 6.7% | ███████ |
| OR | 16 | 6.7% | ███████ |
| CMP | 8 | 3.3% | ███ |
| SHR | 8 | 3.3% | ███ |
| ST | 8 | 3.3% | ███ |
| JMP | 7 | 2.9% | ███ |
| HLT | 5 | 2.1% | ██ |
| IN | 2 | 0.8% | █ |
| LD | 1 | 0.4% |  |

Frequency here means number of retired instructions, not electrical clock frequency. Bcc groups conditional branches. The graph is normalized to the most frequent instruction.

### Performance and verification limits

- CPI = elapsed CPU cycles / retired instructions; retirement counts alone do not establish measured CPI.
- Nominal single-cycle execution can stall on I/O readiness. Critical paths may include instruction decode, ALU and writeback.
- No verified FPGA maximum clock frequency or timing-closure report is supplied.
- Unit testbenches exist for the CPU components, timer, watchdog and watchdog top-level integration. The official 40-program suite and other teams' testbench results are not established here.

### Interpreting the frequency chart and CPI

For example, 57 branch retirements out of 240 gives 57/240 × 100 = 23.75%, rounded to 23.8%. This workload includes loops, so repeated branch and subtraction instructions are expected. It does not imply that every future program has this distribution. A frequency chart of instructions is a count of occurrences; the system clock frequency is cycles per second.

CPI example (illustrative): if a program retires 10 instructions in 13 active CPU cycles because three cycles are lost to I/O waits, CPI is 13/10 = 1.3. A 100 MHz clock would make those 13 cycles last 130 ns, but the supplied project has no verified maximum FPGA frequency. A timer using a prescaler may produce fewer ticks than CPU clock cycles. Keep these three measurements separate: CPU cycles, retired instructions and timer ticks.

## 7. Repository structure and running tests

```text
rtl/                 CPU modules and peripheral RTL
  dsd8_cpu.v          integrated CPU datapath
  dsd8_top.v          board-level wrapper and watchdog reset
  timer.v             standalone 8-bit timer in supplied ZIP
  watchdog_timer.v    programmable watchdog
  io_bus.v            port decoding and peripheral routing
tb/                   self-checking testbenches
sim/                  reference peripheral models
tools/                assembler and golden simulator
scripts/              unit-test and conformance runners
tests/conformance/    five sample assembly programs
build/conformance/    saved DUT and golden traces
documentation/        watchdog documentation and diagrams
```

Prerequisites: Python 3, Icarus Verilog, GNU Make and Verilator for linting. Run from the actual repository root (the inner folder containing `Makefile`). The instructor also requires installing the local certification hooks before pushing:

```bash
git clone <your-team-repo-url>
cd <repo>
./scripts/install_hooks.sh
make lint
make test
make conformance
```

Alternatively use `python scripts/run_unit_tests.py` and `python scripts/run_conformance.py`. These are the supplied commands, not newly executed results. Preserve existing build evidence before cleaning or rerunning tests.

### Instructor-provided verification infrastructure (preserved)

The repository originally contained unimplemented RTL skeletons with frozen interfaces from Section 5. Its original two sample tests were expected to fail because the placeholder CPU never asserted `retire`. That was intentional: the starter provided a working certification pipeline before the CPU was implemented. This historical description is not the current team's implementation status.

1. **`tools/dsd8asm.py` and `tools/dsd8sim.py`** implement the full ISA (Sections 2–3), originally verified against the two Appendix B worked examples.
2. **`tb/tb_dsd8.v`** is the supplied conformance harness (Section 8.3), connecting CPU, instruction memory and I/O bus and emitting the ten-field trace format from Section 8.2. **Do not edit this harness.** `tb/tb_alu_example.v` is the supplied self-checking testbench example.
3. **`sim/peripherals.v`** contains the instructor's UART, timer and SLOW_ECHO reference models (Section 7.2), with documented simplifications. These are distinct from the team's hardware timer.
4. **`scripts/run_conformance.py`** compares DUT and golden traces and reports the first differing line (Section 8.1).

Keep the frozen RTL port lists. Add the official T01–T40 programs to `tests/conformance/` when distributed. See the README files under `tb/` and `tests/conformance/` and the instructor's *DSD-8 Processor — GitHub Classroom & CI Certification Plan* for grading and setup. The starter also provides design/verification/bug-log templates in `doc/`, and CI, CODEOWNERS, PR and issue templates in `.github/`; preserve these in the live repository where present.

### Required GitHub workflow and milestone certification

Follow [CONTRIBUTING.md](CONTRIBUTING.md): branch per module or feature, open a PR into `main`, run lint and unit tests, obtain module-owner approval through CODEOWNERS, then merge. The instructor's workflow specifies that CI lints and unit-tests every push, while conformance reports but does not gate ordinary pushes. At each milestone deadline, tag the approved commit; grading reads the tagged commit and conformance becomes authoritative for that ref. Example from the original instructions (use only the assigned milestone tag):

```bash
git tag m3
git push --tags
```

Do not create or move milestone tags simply to upload documentation. The supplied archive does not establish the current live branch protection or CI configuration; follow the instructor's live repository rules.

## 8. Team and development process

**Team Bit Builders — Shiffa Munir (CSE), Aliza Fazal (EE), Noshaba Parveen (CSE).**

Suggested work breakdown based on the course module groups; individual ownership needs team confirmation.

```mermaid
flowchart LR
    A[Requirements and ISA] --> B[PC / fetch / decoder]
    A --> C[Registers / ALU / flags]
    A --> D[Control / RAM / I/O]
    B --> E[CPU integration]
    C --> E
    D --> E
    E --> F[Peripheral integration]
    F --> G[Unit and trace verification]
    G --> H[Documentation and demo]
```

## 9. Current status and next steps

| Feature | Evidence status |
|---|---|
| CPU and five sample trace comparisons | RTL present; saved traces match |
| Separate watchdog and board alarm/reset wiring | RTL present |
| Standalone 8-bit hardware timer | RTL present |
| 16-bit prescaled timer with coherent readback | Intended design in supplied mind map; not found in latest ZIP RTL |
| Timer board integration | Not established in supplied top level |
| Full official suite / external team tests | Not verified |

Complete 16-bit timer integration, verify address decoding, test byte rollover and snapshot coherence, and rerun conformance before making final completion claims. Actual Git bug-fix commits and team task allocation should be added when confirmed.

## 10. Conclusion

The project demonstrates the connection between software instructions and digital hardware. A programmable timer adds independent timing capability, while the watchdog introduces missed-service detection and optional recovery. Together, these extensions aim to make the DSD-8 a more practical embedded processor without changing its instruction set.

## 11. References

- DSD-8 Processor Design and Verification Specification, v1.0 (course handout).
- DSD8 Architecture and Toolchain Guide (course slides).
- DSD-8 Timer Mind Map (supplied design document).
- [Watchdog implementation notes](documentation/README_WATCHDOG.md) and supplied RTL/testbench files.
- [Conformance sample notes](tests/conformance/README.md).

*Mermaid diagrams render on GitHub. Timing examples are explanatory, not captured RTL waveforms. No live repository was modified.*


## Appendix — Original instructor README (historical)

<details>
<summary>Expand the original starter instructions, preserved verbatim</summary>

The text below describes the starter repository at assignment release, not the present implementation.

# DSD-8 Processor -- starter repository

Base code for the DSD-8 Processor project (Digital System Design). This
repository is the CI/certification and verification infrastructure the
project needs -- it is **not** a working processor. Every module under
`rtl/` is an unimplemented placeholder with the frozen port list from
Section 5 and a `TODO`; writing the actual RTL is the assignment.

## What's here

```
rtl/        module skeletons -- frozen ports, no behaviour yet (yours to write)
tb/         tb_dsd8.v (the supplied conformance harness, do not edit)
            + tb_alu_example.v (a worked example of a self-checking testbench)
sim/        instructor-supplied reference peripheral models (UART, timer, SLOW_ECHO)
tools/      dsd8asm.py (assembler) and dsd8sim.py (golden reference simulator)
tests/conformance/   two verified sample programs (see its README) --
            drop the real T01-T40 suite in here when it's distributed
scripts/    run_conformance.py, run_unit_tests.py, lint.sh, install_hooks.sh
doc/        design report / verification report / bug log templates
.github/    CI workflows, CODEOWNERS, PR and issue templates
```

## Quick start

```
git clone <your-team's-repo-url>
cd <repo>
./scripts/install_hooks.sh      # certify locally before every push
make lint                       # verilator --lint-only (needs verilator)
make test                       # every tb/tb_*.v unit testbench (needs iverilog)
make conformance                # tests/conformance/*.asm end to end
```

`make conformance` should work out of the box against the placeholder
RTL -- it will report both sample programs as **FAIL**, because
`dsd8_cpu`'s `retire` output is tied low in the placeholder (nothing is
emitted). That failure, cleanly reported with a diff, is the point:
the certification pipeline is what you are handed on day one, not
something you build at the end.

## The four things this template gives you that the spec describes but
## does not hand you the source of

1. **`tools/dsd8asm.py` / `tools/dsd8sim.py`** -- a real assembler and
   golden reference simulator implementing the full ISA (Sections 2-3),
   verified against the two fully-specified worked examples in
   Appendix B. This is what `dsd8sim.py` means everywhere the spec
   refers to "the reference simulator."
2. **`tb/tb_dsd8.v`** -- the harness described in Section 8.3, wired to
   `dsd8_cpu` + `instr_memory` + `io_bus` and emitting the exact
   ten-field trace format from Section 8.2.
3. **`sim/peripherals.v`** -- the reference UART/timer/SLOW_ECHO models
   Section 7.2 says are supplied, so a peripheral bug is never mistaken
   for a CPU bug (with two documented simplifications -- see the file).
4. **`scripts/run_conformance.py`** -- diffs your trace against the
   golden one and reports the first differing line, which is the whole
   verification methodology in Section 8.1 as one command.

See `README` files in `tb/` and `tests/conformance/` for more detail,
and the project doc "DSD-8 Processor -- GitHub Classroom & CI
Certification Plan" for the instructor-facing setup (GitHub Classroom,
branch protection, milestone tags, mark allocation).

## Workflow, in one paragraph

Branch per module or feature, PR into `main`, CI lints and unit-tests
on every push (conformance reports but doesn't gate), your module's
owner approves via CODEOWNERS, merge. At each milestone deadline, tag
the commit (`git tag m3 && git push --tags`) -- grading always reads
the tagged commit, and pushing a milestone tag makes conformance
authoritative for that ref. Full detail in `CONTRIBUTING.md`.


</details>
