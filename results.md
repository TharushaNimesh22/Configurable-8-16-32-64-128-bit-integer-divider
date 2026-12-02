# Configurable Integer Divider: Implementation Results

Unsigned division: q = n / d, r = n % d. Divide by zero returns q = all ones, r = n (the RISC-V rule).

## Test setup

| Item | Value |
|---|---|
| Board / device | DE0-Nano, Cyclone IV E **EP4CE22F17C6** (22,320 LEs, 132 embedded 9-bit multipliers, 608,256 memory bits) |
| Tool | Quartus Prime Lite Edition 22.1std.0 Build 915 |
| Top-level entity | `int_div_top` (parameters `WIDTH`, `ARCH`, `ROWS_PER_STAGE = 1`) |
| Clock constraint | `create_clock -period 5.000` (200 MHz target) in `div.sdc` |
| Timing model | Slow 1200mV 85C (worst case) |
| Data ports | `n`, `d`, `q`, `r` set as **virtual pins**, so the divider is measured on its own, without I/O pin delays |
| Auto Shift Register Replacement | **Off** (`AUTO_SHIFT_REGISTER_RECOGNITION OFF`), so register chains are not mapped to RAM |
| Simulator | ModelSim–Intel FPGA Starter Edition (Quartus 22.1std), testbench `tb_int_div.v` |

**How results are checked.** The testbench does not use the `/` or `%` operators. A result is correct exactly when **q × d + r = n and r < d** (for d ≠ 0), or **q = all ones and r = n** (for d = 0). 8-bit runs are exhaustive (all 65,536 pairs, including every divide by zero); wider runs use 16 directed corner cases plus 2,000 random pairs.

**How to read the numbers.** As in the multiplier results: **Fmax** is the design's own speed limit; Restricted Fmax is capped at 250 MHz by the clock pin. **Latency (ns) = latency (cycles) × clock period at Fmax.** **Throughput** is Fmax ÷ cycles per division for the sequential designs, and Fmax for the designs that accept a new division every cycle. **Embedded multipliers = 0** confirms that the hand-built structures were synthesized.

| ARCH | Architecture |
|---|---|
| 0 | Sequential restoring divider (radix-2) |
| 1 | Sequential non-restoring divider (radix-2) |
| 2 | Sequential radix-4 divider (digit recurrence) |
| 3 | Combinational restoring array divider |
| 4 | Pipelined restoring array divider |
| 5 | Newton–Raphson reciprocal divider |

---

## Architecture 1: Sequential Restoring Divider (radix-2)

`ARCH = 0` · files `div_restoring_seq.v`, `div_restoring_step.v`

Long division done one bit per clock cycle, reusing one division step. Each cycle shifts the next dividend bit into the remainder, tries subtracting the divisor, and keeps the result (quotient bit 1) or restores the old remainder (quotient bit 0).

### 8-bit division (`WIDTH = 8`)

_Pending._

### 16-bit division (`WIDTH = 16`)

_Pending._

### 32-bit division (`WIDTH = 32`)

_Pending._

### 64-bit division (`WIDTH = 64`)

_Pending._

### 128-bit division (`WIDTH = 128`)

_Pending._

### Summary across widths

| WIDTH | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (div/µs) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|
| 8 | | | | | | | | | | |
| 16 | | | | | | | | | | |
| 32 | | | | | | | | | | |
| 64 | | | | | | | | | | |
| 128 | | | | | | | | | | |
