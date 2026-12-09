# DSD-8 Processor -- Bitbuilders

A complete, tested 8-bit DSD-8 processor project: CPU, I/O bus, watchdog timer,
**16-bit timer**, golden reference simulator, assembler, unit testbenches,
conformance suite, CI configuration and documentation.

Status: `make all` -- lint clean, 11/11 unit testbenches, 8/8 conformance programs.

## What's here

```
rtl/        CPU, memories, ALU, I/O bus, watchdog timer, 16-bit timer
tb/         tb_dsd8.v (the supplied conformance harness, do not edit)
            + tb_alu_example.v (a worked example of a self-checking testbench)
sim/        instructor-supplied reference peripheral models (UART, SLOW_ECHO); the timer lives in rtl/timer.v
tools/      dsd8asm.py (assembler) and dsd8sim.py (golden reference simulator)
tests/conformance/   eight verified programs (multiply, popcount, fibonacci,
            watchdog x2, 16-bit timer x2, flags/carry regression)
scripts/    run_conformance.py, run_unit_tests.py, lint.sh, install_hooks.sh
doc/        design report / verification report / bug log templates
documentation/  watchdog + 16-bit timer write-ups
index.html  interactive demo page (cycle stepper, watchdog and timer simulators)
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

`make all` runs lint, every unit testbench and the whole conformance suite.
Requires `iverilog` and `verilator` (`apt-get install iverilog verilator`).

I/O port map: `0x00` switches, `0x01` buttons, `0x02` LEDs, `0x10/0x11` seven-segment,
`0x20-0x2F, 0x33-0x40` reference UART / SLOW_ECHO, `0x30-0x32` 16-bit timer
(see `documentation/README_TIMER.md`), `0x50-0x55` watchdog timer.

## The four supplied pieces the spec describes but does not hand you the source of

1. **`tools/dsd8asm.py` / `tools/dsd8sim.py`** -- a real assembler and
   golden reference simulator implementing the full ISA (Sections 2-3),
   verified against the two fully-specified worked examples in
   Appendix B. This is what `dsd8sim.py` means everywhere the spec
   refers to "the reference simulator."
2. **`tb/tb_dsd8.v`** -- the harness described in Section 8.3, wired to
   `dsd8_cpu` + `instr_memory` + `io_bus` and emitting the exact
   ten-field trace format from Section 8.2.
3. **`sim/peripherals.v`** -- the reference UART/SLOW_ECHO models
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
