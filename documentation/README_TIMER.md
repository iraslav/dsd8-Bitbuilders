# 16-bit Timer for the DSD-8 Microprocessor

`rtl/timer.v` is a free-running 16-bit up-counter wired into `rtl/io_bus.v`.
The data bus is 8 bits wide, so firmware reads the count as two bytes.

## Port map

| Port | Read | Write |
|------|------|-------|
| `0x30` | Count **low** byte. Also snapshots the high byte. | ignored |
| `0x31` | Status: bit0 = enabled, bit1 = sticky overflow flag | Control: bit0 enable, bit1 clear count, bit2 clear overflow flag |
| `0x32` | High byte **snapshot** from the last read of `0x30` | ignored |

Read the pair in this order for a coherent value:

```
IN  R4, 0x30     ; low byte  (latches the high byte)
IN  R5, 0x32     ; high byte from the same instant
```

## Behaviour

- Counts +1 every clock while enabled; wraps `0xFFFF -> 0x0000`.
- `overflow` output: one-clock pulse after the wrap. `ovf_flag` / status bit1 is the sticky version for polling; clear it with control bit2.
- A control write takes priority over counting on that clock (no tick, no wrap in the write cycle).
- Port `0x30` stays compatible with the earlier 8-bit timer (low byte of the count).
- Always `ready` in one cycle; never stalls the CPU.

## Verification

| What | Where |
|------|-------|
| Unit test: reset, pause, clear, snapshot coherence, 65,600-clock run vs an independent model, exactly one overflow pulse | `tb/tb_timer.v` |
| Bus decode: timer ports handled inside `io_bus`, not forwarded to peripherals | `tb/tb_io_bus.v` |
| End to end vs golden simulator | `tests/conformance/sample06_timer16.asm`, `sample07_timer_overflow.asm` |

The golden simulator (`tools/dsd8sim.py`) models the timer at one tick per retired
instruction. That matches the RTL while no instruction stalls on `io_ready`, so
timer programs should avoid SLOW_ECHO (port `0x40`).

## Integration note

The earlier 8-bit timer model in `sim/peripherals.v` was removed: before this change
ports `0x30`/`0x31` were decoded to `0x00` by `io_bus` and the timer was unreachable.
