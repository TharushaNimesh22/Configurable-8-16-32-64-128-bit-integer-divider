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

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 35 | 22,320 | < 1 % |
| Total registers | 30 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 32 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 35 (0) | 30 (0) |
| └ `div_restoring_seq:g_seq.g_rest.u_core` | 35 (25) | 30 (30) |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:u_step` | 10 (10) | 0 (0) |

**Register count check.** `rem` (8) + `nq` (8) + `d_r` (8) + `cnt` (4) + `busy` (1) + `done` (1) = **30**, exactly as in the code. No registers were removed.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **343.64 MHz** |
| Restricted Fmax | 250.0 MHz (limited by the clock pin's maximum I/O toggle rate) |
| Critical path delay (clock period at Fmax) | 2.910 ns |
| Setup slack at the 5 ns target | +2.090 ns |
| Latency | 9 cycles |
| **Latency (ns)** | **9 × 2.910 = 26.2 ns** |
| **Throughput** | **38.2 divisions/µs** (one division per 9 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_restoring_seq:g_seq.g_rest.u_core\|nq[7]` |
| To | `div_restoring_seq:g_seq.g_rest.u_core\|rem[4]` |
| Data delay | 2.843 ns |
| Clock skew | −0.062 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 13 | 1.795 ns | 63 % |
| IC (routing) | 12 | 0.849 ns | 30 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 7 % |

The 10 slowest paths start at `nq[7]`, `d_r[0]` or `rem[0]` and end in `rem[2]`, `rem[4]`, `rem[5]` or `nq[0]`.

**Interpretation.** The critical path is one complete restoring step:

```verilog
wire [WIDTH:0]   rem_sh = {rem_in, nq_in[WIDTH-1]};          // shift in next dividend bit
wire [WIDTH+1:0] diff   = {1'b0, rem_sh} - {2'b00, d};       // try subtracting d
wire             qbit   = ~diff[WIDTH+1];                    // borrow decides the quotient bit
assign rem_out = qbit ? diff[WIDTH-1:0] : rem_sh[WIDTH-1:0]; // keep diff, or restore
```

`nq[7]` is the dividend bit being shifted into the remainder. It enters the subtractor, the borrow ripples through the full carry chain, and the final borrow is both the new quotient bit (`nq[0]`) and the select of the restore multiplexer for every remainder bit (`rem[...]`). That is 2 logic levels: the carry chain, then the multiplexer. Unlike the shift-and-add multiplier, where the add decision (`lo[0]`) is known before the adder starts, the divider only knows its decision after the subtraction finishes.

**Compared with the shift-and-add multiplier (8-bit).** The two designs are almost identical in cost and speed: 35 against 36 logic elements, 30 registers each, 343.64 against 348.55 MHz, and the same 9-cycle latency (26.2 against 25.8 ns). Both reuse one WIDTH-bit adder or subtractor once per bit.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | Exhaustive: all 65,536 (n, d) pairs, including all 256 divisions by zero |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 9 cycles (max 9) |
| Simulated time | 5,898,305 ns |

ModelSim transcript:

```
# WIDTH=8 ARCH=0 : 65536 tests, 0 errors, latency=9 (max 9) cycles -> PASS
```

### 16-bit division (`WIDTH = 16`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 60 | 22,320 | < 1 % |
| Total registers | 55 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 64 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 60 (0) | 55 (0) |
| └ `div_restoring_seq:g_seq.g_rest.u_core` | 60 (42) | 55 (55) |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:u_step` | 18 (18) | 0 (0) |

**Register count check.** `rem` (16) + `nq` (16) + `d_r` (16) + `cnt` (5) + `busy` (1) + `done` (1) = **55**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **251.19 MHz** |
| Restricted Fmax | 250.0 MHz (limited by the clock pin's maximum I/O toggle rate) |
| Critical path delay (clock period at Fmax) | 3.981 ns |
| Setup slack at the 5 ns target | +1.019 ns |
| Latency | 17 cycles |
| **Latency (ns)** | **17 × 3.981 = 67.7 ns** |
| **Throughput** | **14.8 divisions/µs** (one division per 17 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_restoring_seq:g_seq.g_rest.u_core\|d_r[2]` |
| To | `div_restoring_seq:g_seq.g_rest.u_core\|rem[8]` |
| Data delay | 3.914 ns |
| Clock skew | −0.062 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 19 | 2.132 ns | 54 % |
| IC (routing) | 18 | 1.583 ns | 40 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 5 % |

The 10 slowest paths start at `d_r[0]`, `d_r[2]`, `nq[15]` or `rem[0]` (all inputs of the subtractor) and end in `rem[0]`, `rem[5]`, `rem[7]` or `rem[8]`.

**Interpretation.** The same restoring step as at 8 bits: subtraction → final borrow → restore multiplexer. The final borrow is known only at the end of the carry chain, and it must then drive the restore multiplexer of every remainder bit. The worst path therefore ends at whichever remainder bit is placed furthest from the borrow output, here a middle bit (`rem[8]`), rather than at the top of the carry chain.

**Compared with 8-bit.** Fmax fell 27 % (343.64 → 251.19 MHz). Total data delay grew from 2.843 ns to 3.914 ns, mostly in routing (0.849 → 1.583 ns). The 32-bit result shows that this routing increase was mainly placement variation, not a trend: routing fell again at 32 bits, while cell delay grew steadily.

**Compared with the shift-and-add multiplier (16-bit).** The same logic elements (60) and registers (55), but Fmax is 17 % lower (302.76 → 251.19 MHz), and latency is 67.7 ns against 56.2 ns. Part of the difference is structural. In the multiplier, the "add or not" signal (`lo[0]`) is a register, available at the start of the cycle. In the divider, the "keep or restore" signal is the subtractor's final borrow, available only at the end of the carry chain, and it must still fan out to every remainder bit in the same cycle. But most of the 16-bit gap came from routing variation: the gap is only 1.4 % at 8 bits and 6 % at 32 bits.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 17 cycles (max 17) |
| Simulated time | 342,785 ns |

ModelSim transcript:

```
# WIDTH=16 ARCH=0 : 2016 tests, 0 errors, latency=17 (max 17) cycles -> PASS
```

### 32-bit division (`WIDTH = 32`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 118 | 22,320 | < 1 % |
| Total registers | 104 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 128 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 118 (0) | 104 (0) |
| └ `div_restoring_seq:g_seq.g_rest.u_core` | 118 (84) | 104 (104) |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:u_step` | 34 (34) | 0 (0) |

**Register count check.** `rem` (32) + `nq` (32) + `d_r` (32) + `cnt` (6) + `busy` (1) + `done` (1) = **104**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **215.89 MHz** |
| Restricted Fmax | 215.89 MHz (below the 250 MHz clock-pin limit, so limited by the logic) |
| Critical path delay (clock period at Fmax) | 4.632 ns |
| Setup slack at the 5 ns target | +0.368 ns |
| Latency | 33 cycles |
| **Latency (ns)** | **33 × 4.632 = 152.9 ns** |
| **Throughput** | **6.5 divisions/µs** (one division per 33 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_restoring_seq:g_seq.g_rest.u_core\|rem[0]` |
| To | `div_restoring_seq:g_seq.g_rest.u_core\|rem[23]` |
| Data delay | 4.566 ns |
| Clock skew | −0.061 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 36 | 3.063 ns | 67 % |
| IC (routing) | 35 | 1.304 ns | 29 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 4 % |

The 10 slowest paths start at the low remainder bits `rem[0]`–`rem[2]` and end in the upper remainder bits `rem[23]`–`rem[31]`.

**Interpretation.** The same restoring step: subtraction → final borrow → restore multiplexer. The path starts at the low end of the remainder, at the start of the subtractor's borrow chain (`rem[0]` is bit 1 of the shifted remainder), and ends at upper remainder bits through the restore multiplexer. The carry chain now dominates the path (67 % cell delay).

**Compared with 16-bit.** Fmax fell 14 % (251.19 → 215.89 MHz). Cell delay grew from 2.132 ns to 3.063 ns, about 58 ps per extra bit: the same carry-chain rate as in the multipliers. Routing fell from 1.583 ns to 1.304 ns, showing that the 16-bit routing increase was placement variation rather than a trend.

**Compared with the shift-and-add multiplier (32-bit).** 118 against 109 logic elements and the same 104 registers. Fmax is 6 % lower (229.1 → 215.89 MHz), and latency is 152.9 ns against 144.0 ns. The gap reflects a divider overhead on top of the same carry chain: the late borrow driving the restore multiplexer of every remainder bit. This overhead grows with width (see the Architecture 1 conclusions), with additional placement variation at 16 bits.
#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 33 cycles (max 33) |
| Simulated time | 665,345 ns |

ModelSim transcript:

```
# WIDTH=32 ARCH=0 : 2016 tests, 0 errors, latency=33 (max 33) cycles -> PASS
```

### 64-bit division (`WIDTH = 64`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 236 | 22,320 | 1 % |
| Total registers | 201 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 256 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 236 (0) | 201 (0) |
| └ `div_restoring_seq:g_seq.g_rest.u_core` | 236 (170) | 201 (201) |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:u_step` | 66 (66) | 0 (0) |

**Register count check.** `rem` (64) + `nq` (64) + `d_r` (64) + `cnt` (7) + `busy` (1) + `done` (1) = **201**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **152.79 MHz** |
| Restricted Fmax | 152.79 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 6.545 ns |
| Setup slack at the 5 ns target | −1.545 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 65 cycles |
| **Latency (ns)** | **65 × 6.545 = 425.4 ns** |
| **Throughput** | **2.35 divisions/µs** (one division per 65 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_restoring_seq:g_seq.g_rest.u_core\|rem[0]` |
| To | `div_restoring_seq:g_seq.g_rest.u_core\|rem[47]` |
| Data delay | 6.479 ns |
| Clock skew | −0.061 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 68 | 4.677 ns | 72 % |
| IC (routing) | 67 | 1.603 ns | 25 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 3 % |

All 10 slowest paths start at `rem[0]` and end in middle remainder bits, `rem[32]`–`rem[53]`.

**Interpretation.** The same restoring step: subtraction → final borrow → restore multiplexer. As at 16 and 32 bits, the worst paths end at middle remainder bits rather than the top: after the borrow chain finishes, the final borrow must reach the restore multiplexer of every remainder bit, and the bits placed furthest from the borrow output are reached last.

**Compared with 32-bit.** Fmax fell 29 % (215.89 → 152.79 MHz). Cell delay grew from 3.063 ns to 4.677 ns, about 50 ps per extra bit, and routing from 1.304 ns to 1.603 ns.

**Compared with the shift-and-add multiplier (64-bit).** 236 against 206 logic elements and the same 201 registers. Fmax is 10 % lower (169.81 → 152.79 MHz), and latency is 425.4 ns against 382.8 ns. The carry-chain delay is practically identical (4.677 ns against 4.670 ns); the whole difference is routing (1.603 ns against 0.949 ns). Across all widths so far, the divider's routing has been equal to or higher than the multiplier's, by 0–0.65 ns depending on placement: the cost of the late borrow fanning out to every remainder bit.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 65 cycles (max 65) |
| Simulated time | 1,310,465 ns |

ModelSim transcript:

```
# WIDTH=64 ARCH=0 : 2016 tests, 0 errors, latency=65 (max 65) cycles -> PASS
```

### 128-bit division (`WIDTH = 128`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 471 | 22,320 | 2 % |
| Total registers | 394 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 512 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 471 (0) | 394 (0) |
| └ `div_restoring_seq:g_seq.g_rest.u_core` | 471 (341) | 394 (394) |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:u_step` | 130 (130) | 0 (0) |

**Register count check.** `rem` (128) + `nq` (128) + `d_r` (128) + `cnt` (8) + `busy` (1) + `done` (1) = **394**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **94.65 MHz** |
| Restricted Fmax | 94.65 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 10.565 ns |
| Setup slack at the 5 ns target | −5.565 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 129 cycles |
| **Latency (ns)** | **129 × 10.565 = 1,362.9 ns** |
| **Throughput** | **0.73 divisions/µs** (one division per 129 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_restoring_seq:g_seq.g_rest.u_core\|rem[0]` |
| To | `div_restoring_seq:g_seq.g_rest.u_core\|rem[38]` |
| Data delay | 10.502 ns |
| Clock skew | −0.058 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 132 | 8.389 ns | 80 % |
| IC (routing) | 131 | 1.914 ns | 18 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 2 % |

The 10 slowest paths start at low remainder bits (`rem[0]`, `rem[1]`, `rem[2]`, `rem[4]`) and end in `rem[36]`–`rem[38]`.

**Interpretation.** The same restoring step as at every width: borrow chain → final borrow → restore multiplexer, ending at a remainder bit placed far from the borrow output. The carry chain makes up 80 % of the path.

**Compared with 64-bit.** Fmax fell 38 % (152.79 → 94.65 MHz). Cell delay grew from 4.677 ns to 8.389 ns, about 58 ps per extra bit, the same steady carry-chain rate seen from 8 to 64 bits.

**Compared with the shift-and-add multiplier (128-bit).** 471 against 399 logic elements and the same 394 registers. Fmax is 12 % lower (107.32 → 94.65 MHz), and latency is 1,362.9 ns against 1,202.0 ns.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 129 cycles (max 129) |
| Simulated time | 2,600,705 ns |

ModelSim transcript:

```
# WIDTH=128 ARCH=0 : 2016 tests, 0 errors, latency=129 (max 129) cycles -> PASS
```

### Summary across widths

| WIDTH | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (div/µs) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|
| 8 | 35 | 30 | 0 | 0 | 343.64 | 9 | 26.2 | 38.2 | `nq[7]` → `rem[4]` | PASS (65,536 / 65,536) |
| 16 | 60 | 55 | 0 | 0 | 251.19 | 17 | 67.7 | 14.8 | `d_r[2]` → `rem[8]` | PASS (2,016 / 2,016) |
| 32 | 118 | 104 | 0 | 0 | 215.89 | 33 | 152.9 | 6.5 | `rem[0]` → `rem[23]` | PASS (2,016 / 2,016) |
| 64 | 236 | 201 | 0 | 0 | 152.79 | 65 | 425.4 | 2.35 | `rem[0]` → `rem[47]` | PASS (2,016 / 2,016) |
| 128 | 471 | 394 | 0 | 0 | 94.65 | 129 | 1,362.9 | 0.73 | `rem[0]` → `rem[38]` | PASS (2,016 / 2,016) |

### Conclusions for the Sequential Restoring Divider

**Resources grow linearly with width.** Logic elements rise from 35 to 471, about 3.7 per bit: one subtractor bit, one restore-multiplexer bit and the shift logic. Registers are exactly 3 × WIDTH + log2(WIDTH + 1) + 2 at every width (`rem`, `nq`, `d_r`, the counter and two flags); unlike the multipliers, synthesis removed none. Even at 128 bits the design uses only 2 % of the device. No memory bits and **no embedded multipliers** were used at any width.

**The critical path is one restoring step: subtract → borrow → restore.** At every width the path has 2 logic levels: the subtractor's borrow chain, then the restore multiplexer controlled by the final borrow. The path ends at a remainder bit placed far from the borrow output (middle bits such as `rem[23]`, `rem[38]` or `rem[47]`), rather than at the top of the carry chain. The clock period fits:

    T ≈ 2.40 ns + 0.064 ns × WIDTH

| WIDTH | Clock period (ns) | Model 2.40 + 0.064 × W (ns) |
|---|---|---|
| 8 | 2.910 | 2.91 |
| 16 | 3.981 | 3.42 |
| 32 | 4.632 | 4.45 |
| 64 | 6.545 | 6.50 |
| 128 | 10.565 | 10.59 |

The 16-bit point is above the line because of extra routing from placement.

**Comparison with the shift-and-add multiplier.** The two designs have the same structure (one WIDTH-bit adder or subtractor reused once per bit), the same registers and the same cycle count, and almost the same logic. The divider is slower by an amount that grows with width:

| WIDTH | Multiplier period | Divider period | Divider extra | Fmax difference |
|---|---|---|---|---|
| 8 | 2.869 ns | 2.910 ns | +0.04 ns | −1.4 % |
| 16 | 3.303 ns | 3.981 ns | +0.68 ns | −17 % |
| 32 | 4.365 ns | 4.632 ns | +0.27 ns | −6 % |
| 64 | 5.889 ns | 6.545 ns | +0.66 ns | −10 % |
| 128 | 9.318 ns | 10.565 ns | +1.25 ns | −12 % |

Both share the same carry-chain rate (about 54–58 ps per bit) and the same constant overhead (about 2.4 ns). The divider's period grows about 18 % faster with width (0.064 against 0.054 ns per bit), apart from placement noise at 16 bits. The reason is when the decision is known. The multiplier's "add or not" signal (`lo[0]`) is a register, available at the start of the cycle. The divider's "keep or restore" signal is the subtractor's final borrow, available only at the end of the carry chain, and it must then reach the restore multiplexer of every remainder bit, a fan-out that grows with width.

**Latency grows almost quadratically.** WIDTH + 1 cycles, each getting longer with width: 26.2, 67.7, 152.9, 425.4 and 1,362.9 ns.

**Overall.** The minimum-cost divider, and the baseline for the other divider architectures. Its weakness is the late-decision restore multiplexer, which is exactly what the non-restoring divider (Architecture 2) removes.


---

## Architecture 2: Sequential Non-Restoring Divider (radix-2)

`ARCH = 1` · file `div_nonrestoring_seq.v`

Like the restoring divider, one quotient bit per cycle with one adder, but it **never restores**. The remainder is allowed to go negative; the next step then **adds** the divisor instead of subtracting it. The choice between add and subtract comes from the sign of the remainder, which is a register, known at the start of the cycle, so no multiplexer waits on the adder's result. One extra cycle at the end corrects a negative final remainder (r = r + d). Latency is WIDTH + 2 cycles.

| Remainder sign before the step | Operation | Quotient bit |
|---|---|---|
| ≥ 0 | shift, then **subtract** d | 1 if the result is ≥ 0 |
| < 0 | shift, then **add** d | 1 if the result is ≥ 0 |

### 8-bit division (`WIDTH = 8`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 59 | 22,320 | < 1 % |
| Total registers | 33 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 32 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 59 (0) | 33 (0) |
| └ `div_nonrestoring_seq:g_seq.g_nrest.u_core` | 59 (59) | 33 (33) |

**Register count check.** `rem` (10, two's complement with 2 extra bits) + `nq` (8) + `d_r` (8) + `cnt` (4) + `fix` (1) + `busy` (1) + `done` (1) = **33**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **282.09 MHz** |
| Restricted Fmax | 250.0 MHz (limited by the clock pin's maximum I/O toggle rate) |
| Critical path delay (clock period at Fmax) | 3.545 ns |
| Setup slack at the 5 ns target | +1.455 ns |
| Latency | 10 cycles (8 steps + 1 correction + 1) |
| **Latency (ns)** | **10 × 3.545 = 35.5 ns** |
| **Throughput** | **28.2 divisions/µs** (one division per 10 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|rem[9]` (sign bit of the remainder) |
| To | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|rem[5]` |
| Data delay | 3.478 ns |
| Clock skew | −0.062 ns |
| Number of logic levels | **3** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 10 | 1.920 ns | 55 % |
| IC (routing) | 9 | 1.359 ns | 39 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 6 % |

The 10 slowest paths start at `rem[9]` (the sign `neg`), `fix`, or low remainder bits (`rem[1]`, `rem[2]`), and end in `rem[5]` or `nq[0]`.

**Interpretation.** The add-or-subtract decision comes from registers (`neg` = `rem[9]`, and `fix`), as intended. But it is still on the critical path, because each adder input must be selected before the carry chain:

```verilog
wire [RW-1:0] op_a = fix ? rem : rem_sh;                   // select operand A
wire [RW-1:0] op_b = neg ? dx : (fix ? {RW{1'b0}} : ~dx);  // select operand B
wire [RW-1:0] sum  = op_a + op_b + cin;                    // one adder
```

A Cyclone IV logic element in arithmetic mode adds two input bits plus the carry. The restoring divider's subtractor (shifted remainder + inverted divisor) fits that directly. Here each operand bit is a function of three signals, so the selection needs its own LUT level in front of the carry chain. Non-restoring division therefore does not remove a multiplexer on this FPGA; it moves it from after the adder (restore) to before it (operand select). `neg` and `fix` also fan out to every adder bit, which is why the slowest paths start at them.

**Compared with the restoring divider (Architecture 1, 8-bit).** Fmax is 18 % lower (343.64 → 282.09 MHz), logic is 69 % higher (35 → 59 LEs), and with one extra cycle, latency is 35 % higher (26.2 → 35.5 ns). The textbook advantage of non-restoring division (no restore step) assumes separate gates, as in an ASIC. On a LUT-plus-carry-chain FPGA it does not apply.

**Note: coding style.** The first version of this design described the step as `neg ? (rem_sh + dx) : (rem_sh - dx)`, with a separate `rem + dx` for the correction. Synthesis built what the code described: three adders running in parallel, with multiplexers after them. The current version uses one shared adder whose operands are selected from registers. The same algorithm gave very different hardware depending on how it was written:

| 8-bit | Original coding (three adders + output muxes) | Current coding (one shared adder) |
|---|---|---|
| Logic elements | 72 | **59** |
| Registers | 33 | 33 |
| Fmax | 241.25 MHz | **282.09 MHz** (+17 %) |
| Critical path | `d_r[1]` → `rem[9]` (adder → mux → mux), data delay 4.078 ns | `rem[9]` → `rem[5]`, data delay 3.478 ns |
| Delay split | Cell 2.043 ns (50 %), IC 1.836 ns (45 %), uTco 0.199 ns (5 %) | Cell 1.920 ns (55 %), IC 1.359 ns (39 %), uTco 0.199 ns (6 %) |
| Latency | 10 cycles, 41.5 ns | 10 cycles, **35.5 ns** |

All other widths use the current coding.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | Exhaustive: all 65,536 (n, d) pairs, including all 256 divisions by zero |
| Result | **PASS** (both codings) |
| Errors | 0 |
| Measured latency | 10 cycles (max 10) |
| Simulated time | 6,553,665 ns |

ModelSim transcript:

```
# WIDTH=8 ARCH=1 : 65536 tests, 0 errors, latency=10 (max 10) cycles -> PASS
```

### 16-bit division (`WIDTH = 16`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 101 | 22,320 | < 1 % |
| Total registers | 58 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 64 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 101 (0) | 58 (0) |
| └ `div_nonrestoring_seq:g_seq.g_nrest.u_core` | 101 (101) | 58 (58) |

**Register count check.** `rem` (18) + `nq` (16) + `d_r` (16) + `cnt` (5) + `fix` + `busy` + `done` (3) = **58**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **237.76 MHz** |
| Restricted Fmax | 237.76 MHz (below the 250 MHz clock-pin limit, so limited by the logic) |
| Critical path delay (clock period at Fmax) | 4.206 ns |
| Setup slack at the 5 ns target | +0.794 ns |
| Latency | 18 cycles |
| **Latency (ns)** | **18 × 4.206 = 75.7 ns** |
| **Throughput** | **13.2 divisions/µs** (one division per 18 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|fix` (correction-cycle flag) |
| To | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|rem[10]` |
| Data delay | 4.137 ns |
| Clock skew | −0.064 ns |
| Number of logic levels | 3 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 14 | 2.263 ns | 55 % |
| IC (routing) | 13 | 1.675 ns | 40 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 5 % |

Nine of the 10 slowest paths start at `fix` and one at `rem[2]`. They end in `rem[10]` or `rem[13]`.

**Interpretation.** The same structure as at 8 bits: operand select → carry chain → remainder register, 3 logic levels. The path now starts at `fix`, which selects operand A for all 18 adder bits as well as operand B and the carry-in, making it the signal with the highest fan-out. At 8 bits the sign bit `neg` was slightly slower; both are register-driven select signals of the same operand multiplexers.

**Compared with 8-bit.** Fmax fell 16 % (282.09 → 237.76 MHz).

**Compared with the restoring divider (Architecture 1, 16-bit).** Fmax is only 5 % lower (251.19 → 237.76 MHz), against 18 % lower at 8 bits. Logic is still 68 % higher (60 → 101 LEs), and with the extra cycle latency is 12 % higher (67.7 → 75.7 ns). As the carry chain grows, the fixed extra LUT level for operand selection matters less.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 18 cycles (max 18) |
| Simulated time | 362,945 ns |

ModelSim transcript:

```
# WIDTH=16 ARCH=1 : 2016 tests, 0 errors, latency=18 (max 18) cycles -> PASS
```

### 32-bit division (`WIDTH = 32`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 182 | 22,320 | < 1 % |
| Total registers | 107 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 128 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 182 (0) | 107 (0) |
| └ `div_nonrestoring_seq:g_seq.g_nrest.u_core` | 182 (182) | 107 (107) |

**Register count check.** `rem` (34) + `nq` (32) + `d_r` (32) + `cnt` (6) + `fix` + `busy` + `done` (3) = **107**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **201.01 MHz** |
| Restricted Fmax | 201.01 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 4.975 ns |
| Setup slack at the 5 ns target | +0.025 ns |
| Latency | 34 cycles |
| **Latency (ns)** | **34 × 4.975 = 169.2 ns** |
| **Throughput** | **5.9 divisions/µs** (one division per 34 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|fix` (correction-cycle flag) |
| To | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|rem[33]` (sign bit of the remainder) |
| Data delay | 4.904 ns |
| Clock skew | −0.066 ns |
| Number of logic levels | 3 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 38 | 3.331 ns | 68 % |
| IC (routing) | 37 | 1.374 ns | 28 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 4 % |

All 10 slowest paths end at `rem[33]`. They start at `fix`, `rem[33]` (the sign `neg`) or `rem[0]`.

**Interpretation.** Operand select → full carry chain → sign bit. The path now ends at the top of the carry chain, `rem[33]`, because nothing follows the adder: its last carry is the slowest result. This differs from the restoring divider, whose paths end at middle remainder bits (for example `rem[23]` at 32 bits) because its final borrow must still fan out through the restore multiplexer after the chain. The two designs place their extra LUT level at opposite ends of the carry chain: non-restoring before it (operand select), restoring after it (restore multiplexer).

**Compared with 16-bit.** Fmax fell 15 % (237.76 → 201.01 MHz). Cell delay grew from 2.263 ns to 3.331 ns, about 67 ps per extra bit. The carry chain now makes up 68 % of the path.

**Compared with the restoring divider (Architecture 1, 32-bit).** Fmax is 7 % lower (215.89 → 201.01 MHz), so the gap has settled at about 5–7 % (it was 18 % at 8 bits). Logic is 54 % higher (118 → 182 LEs), and latency is 11 % higher (152.9 → 169.2 ns).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 34 cycles (max 34) |
| Simulated time | 685,505 ns |

ModelSim transcript:

```
# WIDTH=32 ARCH=1 : 2016 tests, 0 errors, latency=34 (max 34) cycles -> PASS
```

### 64-bit division (`WIDTH = 64`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 343 | 22,320 | 2 % |
| Total registers | 204 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 256 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 343 (0) | 204 (0) |
| └ `div_nonrestoring_seq:g_seq.g_nrest.u_core` | 343 (343) | 204 (204) |

**Register count check.** `rem` (66) + `nq` (64) + `d_r` (64) + `cnt` (7) + `fix` + `busy` + `done` (3) = **204**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **147.23 MHz** |
| Restricted Fmax | 147.23 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 6.792 ns |
| Setup slack at the 5 ns target | −1.792 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 66 cycles |
| **Latency (ns)** | **66 × 6.792 = 448.3 ns** |
| **Throughput** | **2.23 divisions/µs** (one division per 66 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|fix` (correction-cycle flag) |
| To | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|rem[65]` (sign bit of the remainder) |
| Data delay | 6.733 ns |
| Clock skew | −0.054 ns |
| Number of logic levels | 3 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 65 | 4.531 ns | 67 % |
| IC (routing) | 64 | 2.003 ns | 30 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 3 % |

The 10 slowest paths start at `fix` or `rem[65]` (the sign `neg`) and end at `rem[65]`, `rem[62]` or `rem[63]`.

**Interpretation.** The same structure as at 32 bits: operand select → full carry chain → sign bit. Paths to `rem[62]` and `rem[63]` have longer data delays (up to 6.915 ns), but their clock skew is +0.302 ns, so the path to `rem[65]` is critical.

**Compared with 32-bit.** Fmax fell 27 % (201.01 → 147.23 MHz). Cell delay grew from 3.331 ns to 4.531 ns (about 38 ps per extra bit), while routing grew from 1.374 ns to 2.003 ns. `fix` and `neg` must reach the operand multiplexer of all 66 adder bits, so their wires lengthen with width. This is non-restoring's fan-out cost, at the start of the carry chain, mirroring the restoring divider's borrow fan-out at the end.

**Compared with the restoring divider (Architecture 1, 64-bit).** Fmax is 4 % lower (152.79 → 147.23 MHz), the smallest gap so far. Logic is 45 % higher (236 → 343 LEs), and latency is 5 % higher (425.4 → 448.3 ns).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 66 cycles (max 66) |
| Simulated time | 1,330,625 ns |

ModelSim transcript:

```
# WIDTH=64 ARCH=1 : 2016 tests, 0 errors, latency=66 (max 66) cycles -> PASS
```

### 128-bit division (`WIDTH = 128`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 664 | 22,320 | 3 % |
| Total registers | 397 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 512 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 664 (0) | 397 (0) |
| └ `div_nonrestoring_seq:g_seq.g_nrest.u_core` | 664 (664) | 397 (397) |

**Register count check.** `rem` (130) + `nq` (128) + `d_r` (128) + `cnt` (8) + `fix` + `busy` + `done` (3) = **397**, exactly as in the code.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **92.73 MHz** |
| Restricted Fmax | 92.73 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 10.784 ns |
| Setup slack at the 5 ns target | −5.784 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 130 cycles |
| **Latency (ns)** | **130 × 10.784 = 1,401.9 ns** |
| **Throughput** | **0.71 divisions/µs** (one division per 130 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|rem[129]` (the sign `neg`) |
| To | `div_nonrestoring_seq:g_seq.g_nrest.u_core\|rem[127]` |
| Data delay | 10.717 ns |
| Clock skew | −0.062 ns |
| Number of logic levels | 3 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 128 | 8.624 ns | 80 % |
| IC (routing) | 127 | 1.894 ns | 18 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 2 % |

All 10 slowest paths start at `rem[129]` (`neg`) and end at the top of the remainder, `rem[125]`–`rem[129]`.

**Interpretation.** Operand select (driven by `neg`) → full 130-bit carry chain → top remainder bits. At this width the sign bit `neg` is slightly slower than `fix`; both drive the same operand multiplexers. The carry chain makes up 80 % of the path.

**Compared with 64-bit.** Fmax fell 37 % (147.23 → 92.73 MHz). Cell delay grew from 4.531 ns to 8.624 ns, about 64 ps per extra bit, while routing fell slightly (2.003 → 1.894 ns).

**Compared with the restoring divider (Architecture 1, 128-bit).** Fmax is only 2 % lower (94.65 → 92.73 MHz), the smallest gap at any width. Logic is 41 % higher (471 → 664 LEs), and latency is 3 % higher (1,362.9 → 1,401.9 ns).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 130 cycles (max 130) |
| Simulated time | 2,620,865 ns |

ModelSim transcript:

```
# WIDTH=128 ARCH=1 : 2016 tests, 0 errors, latency=130 (max 130) cycles -> PASS
```

### Summary across widths

| WIDTH | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (div/µs) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|
| 8 | 59 | 33 | 0 | 0 | 282.09 | 10 | 35.5 | 28.2 | `rem[9]` → `rem[5]` | PASS (65,536 / 65,536) |
| 16 | 101 | 58 | 0 | 0 | 237.76 | 18 | 75.7 | 13.2 | `fix` → `rem[10]` | PASS (2,016 / 2,016) |
| 32 | 182 | 107 | 0 | 0 | 201.01 | 34 | 169.2 | 5.9 | `fix` → `rem[33]` | PASS (2,016 / 2,016) |
| 64 | 343 | 204 | 0 | 0 | 147.23 | 66 | 448.3 | 2.23 | `fix` → `rem[65]` | PASS (2,016 / 2,016) |
| 128 | 664 | 397 | 0 | 0 | 92.73 | 130 | 1,401.9 | 0.71 | `rem[129]` → `rem[127]` | PASS (2,016 / 2,016) |

### Conclusions for the Sequential Non-Restoring Divider

**Resources grow linearly with width.** Logic elements rise from 59 to 664, about 5.2 per bit, against about 3.7 for the restoring divider. The extra logic is the operand selection in front of the adder. Registers are exactly as coded at every width: a remainder two bits wider than WIDTH (two's complement), plus the quotient, divisor, counter and three flags. No memory bits and **no embedded multipliers** were used at any width.

**The critical path is operand select → full carry chain.** At every width it has 3 logic levels, starting at a register-driven select signal (`fix` or the sign `neg`) and ending at the top of the carry chain. Nothing follows the adder, so from 32 bits on the path ends at the sign bit itself. The clock period fits:

    T ≈ 3.06 ns + 0.060 ns × WIDTH

| WIDTH | Clock period (ns) | Model 3.06 + 0.060 × W (ns) |
|---|---|---|
| 8 | 3.545 | 3.54 |
| 16 | 4.206 | 4.02 |
| 32 | 4.975 | 4.98 |
| 64 | 6.792 | 6.90 |
| 128 | 10.784 | 10.74 |

**Coding style mattered.** The first version, written as `neg ? (rem_sh + dx) : (rem_sh - dx)`, was synthesized as three adders with multiplexers after them: 72 LEs and 241.25 MHz at 8 bits. Rewritten as one shared adder with register-selected operands, the same algorithm needs 59 LEs and runs at 282.09 MHz (see the 8-bit note).

## Restoring vs. non-restoring division

| WIDTH | Fmax A1 / A2 (MHz) | Fmax difference | Latency A1 / A2 (ns) | Latency difference | Logic elements A1 / A2 | Extra logic |
|---|---|---|---|---|---|---|
| 8 | 343.64 / 282.09 | −18 % | 26.2 / 35.5 | +35 % | 35 / 59 | +69 % |
| 16 | 251.19 / 237.76 | −5 % | 67.7 / 75.7 | +12 % | 60 / 101 | +68 % |
| 32 | 215.89 / 201.01 | −7 % | 152.9 / 169.2 | +11 % | 118 / 182 | +54 % |
| 64 | 152.79 / 147.23 | −4 % | 425.4 / 448.3 | +5 % | 236 / 343 | +45 % |
| 128 | 94.65 / 92.73 | −2 % | 1,362.9 / 1,401.9 | +3 % | 471 / 664 | +41 % |

**The restoring divider is better at every width on this FPGA:** faster per cycle, one cycle shorter, and 41–69 % smaller.

**Why the textbook advantage of non-restoring division does not appear.** Non-restoring division avoids the restore step by choosing add or subtract from the remainder's sign, a register known at the start of the cycle. In an ASIC this removes a multiplexer from after the adder. On a Cyclone IV, a logic element in arithmetic mode adds two input bits plus a carry, so each operand still needs its own LUT for the selection. The multiplexer moves from after the carry chain (restoring) to before it (non-restoring), and both designs end up with an extra LUT level:

| | Restoring | Non-restoring |
|---|---|---|
| Logic levels | 2 | 3 |
| Extra LUT level | Restore multiplexer, **after** the carry chain | Operand select, **before** the carry chain |
| High-fan-out signal | Final borrow (late) | `fix` and `neg` (early) |
| Clock period model | 2.40 + 0.064 × W ns | 3.06 + 0.060 × W ns |

Non-restoring has a larger fixed cost (+0.66 ns) but a slightly smaller slope, because its fan-out happens before the carry chain rather than after it. The two lines would cross only at about 165 bits, beyond the widths tested here. With one extra cycle per division, non-restoring division would not win on latency at any width.


---

## Architecture 3: Sequential Radix-4 Divider (digit recurrence)

`ARCH = 2` · file `div_radix4_seq.v`

Processes **two quotient bits per cycle**. Each cycle shifts two new dividend bits into the remainder (×4), then tries three subtractions in parallel: remainder − d, remainder − 2d and remainder − 3d. The largest one that does not go negative gives the quotient digit (0–3) and the new remainder. 2d is a shift of d; 3d = d + 2d is computed once, in an extra cycle at the start. Latency is WIDTH/2 + 2 cycles. (A related, more advanced method used in processors is SRT division, which picks the digit from only the top few remainder bits.)

### 8-bit division (`WIDTH = 8`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 89 | 22,320 | < 1 % |
| Total registers | 40 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 32 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 89 (0) | 40 (0) |
| └ `div_radix4_seq:g_seq.g_r4.u_core` | 89 (89) | 40 (40) |

**Register count check.** The code has 52 register bits: `rem` (8) + `nq` (8) + `d1`, `d2`, `d3` (10 each = 30) + `cnt` (3) + `init` + `busy` + `done` (3). Synthesis removed 12, leaving **40**:

- `d2` (= 2d) is `d1` shifted left by one bit, so each of its bits is either a constant 0 or an exact copy of a bit of `d1`. The whole `d2` register (10 bits) is redundant.
- The top two bits of `d1` (= d, zero-extended) are always 0 (2 bits).

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **211.69 MHz** |
| Restricted Fmax | 211.69 MHz (below the 250 MHz clock-pin limit, so limited by the logic) |
| Critical path delay (clock period at Fmax) | 4.724 ns |
| Setup slack at the 5 ns target | +0.276 ns |
| Latency | 6 cycles (1 cycle to compute 3d + 4 digit cycles + 1) |
| **Latency (ns)** | **6 × 4.724 = 28.3 ns** |
| **Throughput** | **35.3 divisions/µs** (one division per 6 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_radix4_seq:g_seq.g_r4.u_core\|nq[7]` |
| To | `div_radix4_seq:g_seq.g_r4.u_core\|rem[4]` |
| Data delay | 4.657 ns |
| Clock skew | −0.062 ns |
| Number of logic levels | **5** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 16 | 2.470 ns | 53 % |
| IC (routing) | 15 | 1.988 ns | 43 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 4 % |

The 10 slowest paths start at `nq[7]` (a dividend bit being shifted in) or at remainder bits (`rem[0]`, `rem[1]`, `rem[7]`), and end in `rem[1]`, `rem[4]` or `rem[7]`.

**Interpretation.** The digit can only be chosen after all three trial subtractions have finished:

```verilog
wire [RW:0] t1 = {1'b0, rem_sh} - {1'b0, d1};   // three subtractors
wire [RW:0] t2 = {1'b0, rem_sh} - {1'b0, d2};   // in parallel
wire [RW:0] t3 = {1'b0, rem_sh} - {1'b0, d3};
...
if      (ok3) rem_nx = t3;                      // priority select of the
else if (ok2) rem_nx = t2;                      // largest non-negative
else if (ok1) rem_nx = t1;                      // result: a 4-way
else          rem_nx = rem_sh;                  // multiplexer
```

The path goes through a subtractor's borrow chain, the priority logic that combines the three borrows, and a 4-way multiplexer on every remainder bit: 5 logic levels, against 2 for the restoring divider. A 4-way multiplexer controlled by three late signals needs more than one level of 4-input LUTs. It is the restoring divider's "late decision" problem made larger: three borrows and a 4-way choice instead of one borrow and a 2-way choice.

**Compared with the restoring divider (Architecture 1, 8-bit).** Latency fell from 9 to 6 cycles (−33 %), but Fmax fell 38 % (343.64 → 211.69 MHz), so latency in nanoseconds is **8 % higher** (26.2 → 28.3 ns). Logic is 2.5× (35 → 89 LEs). At 8 bits, radix-4 does not pay off.

**Compared with the radix-4 Booth multiplier.** The Booth multiplier was 18 % faster than shift-and-add at 8 bits, because its digit is chosen from register bits before the adder. The radix-4 divider's digit is chosen after the subtractors, so its per-cycle cost is much higher. The extra multiplexer levels are a fixed cost, while the cycle saving approaches 50 % with width, so radix-4 should overtake the restoring divider at larger widths.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | Exhaustive: all 65,536 (n, d) pairs, including all 256 divisions by zero |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 6 cycles (max 6) |
| Simulated time | 3,932,355 ns |

ModelSim transcript:

```
# WIDTH=8 ARCH=2 : 65536 tests, 0 errors, latency=6 (max 6) cycles -> PASS
```

### 16-bit division (`WIDTH = 16`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 152 | 22,320 | < 1 % |
| Total registers | 73 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 64 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 152 (0) | 73 (0) |
| └ `div_radix4_seq:g_seq.g_r4.u_core` | 152 (152) | 73 (73) |

**Register count check.** The code has 93 register bits: `rem` (16) + `nq` (16) + `d1`, `d2`, `d3` (18 each = 54) + `cnt` (4) + `init` + `busy` + `done` (3). Synthesis removed 20, leaving **73**: the whole `d2` register (18 bits, a shifted copy of `d1`) and the two always-zero top bits of `d1`, as at 8 bits.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **194.70 MHz** |
| Restricted Fmax | 194.70 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 5.136 ns |
| Setup slack at the 5 ns target | −0.136 ns (target just missed) |
| Latency | 10 cycles |
| **Latency (ns)** | **10 × 5.136 = 51.4 ns** |
| **Throughput** | **19.5 divisions/µs** (one division per 10 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_radix4_seq:g_seq.g_r4.u_core\|rem[1]` |
| To | `div_radix4_seq:g_seq.g_r4.u_core\|rem[5]` |
| Data delay | 5.070 ns |
| Clock skew | −0.061 ns |
| Number of logic levels | **5** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 22 | 2.599 ns | 51 % |
| IC (routing) | 21 | 2.272 ns | 45 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 4 % |

The 10 slowest paths start at the remainder (`rem[1]`, `rem[8]`) or at the stored divisor multiples (`d1[1]`, `d3[0]`) and end in remainder bits (`rem[1]`, `rem[4]`, `rem[5]`, `rem[6]`, `rem[8]`, `rem[11]`).

**Interpretation.** The same structure as at 8 bits: three trial subtractions → priority logic on the three borrows → 4-way multiplexer on every remainder bit, 5 logic levels. As in the other dividers, the path ends at middle remainder bits, reached last by the late select signals. Routing is 45 % of the delay, reflecting the three borrows fanning out to all multiplexer bits.

**Compared with 8-bit.** Fmax fell only 8 % (211.69 → 194.70 MHz), much less than the restoring divider over the same step (−27 %), because the fixed multiplexer cost is already part of the 8-bit period.

**Compared with the restoring divider (Architecture 1, 16-bit).** Latency fell from 17 to 10 cycles (−41 %), and Fmax is 22 % lower (251.19 → 194.70 MHz), against 38 % lower at 8 bits. The net result is **51.4 ns against 67.7 ns, 24 % faster**: the first width at which radix-4 pays off. Logic is 2.5× (60 → 152 LEs).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 10 cycles (max 10) |
| Simulated time | 201,665 ns |

ModelSim transcript:

```
# WIDTH=16 ARCH=2 : 2016 tests, 0 errors, latency=10 (max 10) cycles -> PASS
```

### 32-bit division (`WIDTH = 32`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 263 | 22,320 | 1 % |
| Total registers | 138 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 128 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 263 (0) | 138 (0) |
| └ `div_radix4_seq:g_seq.g_r4.u_core` | 263 (263) | 138 (138) |

**Register count check.** The code has 174 register bits: `rem` (32) + `nq` (32) + `d1`, `d2`, `d3` (34 each = 102) + `cnt` (5) + `init` + `busy` + `done` (3). Synthesis removed 36, leaving **138**: the whole `d2` register (34 bits, a shifted copy of `d1`) and the two always-zero top bits of `d1`, the same pattern as at 8 and 16 bits.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **164.72 MHz** |
| Restricted Fmax | 164.72 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 6.071 ns |
| Setup slack at the 5 ns target | −1.071 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 18 cycles |
| **Latency (ns)** | **18 × 6.071 = 109.3 ns** |
| **Throughput** | **9.2 divisions/µs** (one division per 18 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_radix4_seq:g_seq.g_r4.u_core\|rem[0]` |
| To | `div_radix4_seq:g_seq.g_r4.u_core\|rem[2]` |
| Data delay | 6.005 ns |
| Clock skew | −0.061 ns |
| Number of logic levels | 4 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 38 | 3.477 ns | 58 % |
| IC (routing) | 37 | 2.329 ns | 39 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 3 % |

Most of the 10 slowest paths start at `rem[0]`. They end mainly in low remainder bits (`rem[1]`, `rem[2]`, `rem[4]`, `rem[6]`), with one path to `rem[26]`.

**Interpretation.** `rem[0]` enters the trial subtractors at the bottom of their borrow chains. The signal runs up the full 34-bit chains to the borrows at the top, through the priority logic, and the resulting 4-way select then has to travel back to the low end of the remainder. As in the other dividers, the late select signal reaches the furthest multiplexer bit last; at this width the furthest bits are at the bottom. Quartus packed the priority logic and multiplexer into one fewer LUT level than at 8 and 16 bits (4 logic levels instead of 5).

**Compared with 16-bit.** Fmax fell 15 % (194.70 → 164.72 MHz).

**Compared with the restoring divider (Architecture 1, 32-bit).** Latency fell from 33 to 18 cycles (−45 %), while Fmax is 24 % lower (215.89 → 164.72 MHz). The net result is **109.3 ns against 152.9 ns, 29 % faster**. Logic is 2.2× (118 → 263 LEs). The Fmax penalty has levelled off at about 22–24 % (it was 38 % at 8 bits), but the latency saving keeps growing as the cycle saving approaches 50 %.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 18 cycles (max 18) |
| Simulated time | 362,945 ns |

ModelSim transcript:

```
# WIDTH=32 ARCH=2 : 2016 tests, 0 errors, latency=18 (max 18) cycles -> PASS
```

### 64-bit division (`WIDTH = 64`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 497 | 22,320 | 2 % |
| Total registers | 267 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 256 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 497 (0) | 267 (0) |
| └ `div_radix4_seq:g_seq.g_r4.u_core` | 497 (497) | 267 (267) |

**Register count check.** The code has 335 register bits: `rem` (64) + `nq` (64) + `d1`, `d2`, `d3` (66 each = 198) + `cnt` (6) + `init` + `busy` + `done` (3). Synthesis removed 68, leaving **267**: the whole `d2` register (66 bits) and the two always-zero top bits of `d1`, the same pattern as at every other width.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **125.25 MHz** |
| Restricted Fmax | 125.25 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 7.984 ns |
| Setup slack at the 5 ns target | −2.984 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 34 cycles |
| **Latency (ns)** | **34 × 7.984 = 271.5 ns** |
| **Throughput** | **3.68 divisions/µs** (one division per 34 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_radix4_seq:g_seq.g_r4.u_core\|nq[63]` (dividend bit being shifted in) |
| To | `div_radix4_seq:g_seq.g_r4.u_core\|rem[11]` |
| Data delay | 7.916 ns |
| Clock skew | −0.063 ns |
| Number of logic levels | 4 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 71 | 5.150 ns | 65 % |
| IC (routing) | 70 | 2.567 ns | 32 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 3 % |

The 10 slowest paths start at the incoming dividend bits (`nq[62]`, `nq[63]`), the low remainder bits (`rem[0]`, `rem[1]`) or `d1[0]`, and all end in `rem[4]` or `rem[11]`.

**Interpretation.** The same structure as at 32 bits: the bottom of the trial subtractors' borrow chains (shifted-in dividend bits and low remainder bits) → full 66-bit borrow chains → priority logic → 4-way multiplexer, ending at low remainder bits reached last by the select signals. The carry chain now makes up 65 % of the path.

**Compared with 32-bit.** Fmax fell 24 % (164.72 → 125.25 MHz).

**Compared with the restoring divider (Architecture 1, 64-bit).** Latency fell from 65 to 34 cycles (−48 %), while Fmax is 18 % lower (152.79 → 125.25 MHz). The net result is **271.5 ns against 425.4 ns, 36 % faster**. Logic is 2.1× (236 → 497 LEs). With the carry chain now dominating, the Fmax penalty has started shrinking again (38 %, 22 %, 24 % and 18 % at 8, 16, 32 and 64 bits).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 34 cycles (max 34) |
| Simulated time | 685,505 ns |

ModelSim transcript:

```
# WIDTH=64 ARCH=2 : 2016 tests, 0 errors, latency=34 (max 34) cycles -> PASS
```

### 128-bit division (`WIDTH = 128`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 1,000 | 22,320 | 4 % |
| Total registers | 524 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 512 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 1,000 (0) | 524 (0) |
| └ `div_radix4_seq:g_seq.g_r4.u_core` | 1,000 (1,000) | 524 (524) |

**Register count check.** The code has 656 register bits: `rem` (128) + `nq` (128) + `d1`, `d2`, `d3` (130 each = 390) + `cnt` (7) + `init` + `busy` + `done` (3). Synthesis removed 132, leaving **524**: the whole `d2` register (130 bits) and the two always-zero top bits of `d1`, the same pattern as at every other width.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **82.77 MHz** |
| Restricted Fmax | 82.77 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 12.082 ns |
| Setup slack at the 5 ns target | −7.082 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 66 cycles |
| **Latency (ns)** | **66 × 12.082 = 797.4 ns** |
| **Throughput** | **1.25 divisions/µs** (one division per 66 cycles) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_radix4_seq:g_seq.g_r4.u_core\|d1[1]` (stored divisor) |
| To | `div_radix4_seq:g_seq.g_r4.u_core\|rem[1]` |
| Data delay | 12.016 ns |
| Clock skew | −0.061 ns |
| Number of logic levels | 4 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 135 | 9.132 ns | 76 % |
| IC (routing) | 134 | 2.685 ns | 22 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 2 % |

The 10 slowest paths start at the low bits of the stored divisor (`d1[0]`–`d1[2]`) or of the remainder (`rem[0]`, `rem[4]`, `rem[5]`, `rem[7]`, `rem[9]`) and end in `rem[1]` or `rem[8]`.

**Interpretation.** The same structure as at every width: bottom of the trial subtractors' borrow chains → full 130-bit borrow chains → priority logic → 4-way multiplexer, ending at low remainder bits reached last by the select signals. The carry chain makes up 76 % of the path.

**Compared with 64-bit.** Fmax fell 34 % (125.25 → 82.77 MHz).

**Compared with the restoring divider (Architecture 1, 128-bit).** Latency fell from 129 to 66 cycles (−49 %), while Fmax is 13 % lower (94.65 → 82.77 MHz). The net result is **797.4 ns against 1,362.9 ns, 41 % faster**. Logic is 2.1× (471 → 1,000 LEs).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 66 cycles (max 66) |
| Simulated time | 1,330,625 ns |

ModelSim transcript:

```
# WIDTH=128 ARCH=2 : 2016 tests, 0 errors, latency=66 (max 66) cycles -> PASS
```

### Summary across widths

| WIDTH | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (div/µs) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|
| 8 | 89 | 40 | 0 | 0 | 211.69 | 6 | 28.3 | 35.3 | `nq[7]` → `rem[4]` | PASS (65,536 / 65,536) |
| 16 | 152 | 73 | 0 | 0 | 194.70 | 10 | 51.4 | 19.5 | `rem[1]` → `rem[5]` | PASS (2,016 / 2,016) |
| 32 | 263 | 138 | 0 | 0 | 164.72 | 18 | 109.3 | 9.2 | `rem[0]` → `rem[2]` | PASS (2,016 / 2,016) |
| 64 | 497 | 267 | 0 | 0 | 125.25 | 34 | 271.5 | 3.68 | `nq[63]` → `rem[11]` | PASS (2,016 / 2,016) |
| 128 | 1,000 | 524 | 0 | 0 | 82.77 | 66 | 797.4 | 1.25 | `d1[1]` → `rem[1]` | PASS (2,016 / 2,016) |

### Conclusions for the Sequential Radix-4 Divider

**Resources grow linearly with width.** Logic elements rise from 89 to 1,000, about 7.8 per bit, roughly twice the restoring divider's: three trial subtractors instead of one, plus the priority logic and 4-way multiplexer. At every width synthesis removed the whole `d2` register (2d is just d shifted, so every bit is a constant or a copy of `d1`) and the two always-zero top bits of `d1`, leaving about 4 × WIDTH registers. No memory bits and **no embedded multipliers** were used at any width.

**The critical path is three subtractors → priority logic → 4-way multiplexer.** The quotient digit can only be chosen after all three trial subtractions finish, so the selection logic follows the carry chain: 5 logic levels at 8 and 16 bits, 4 from 32 bits on. As in the restoring divider, the late select signals reach the furthest remainder bits last, so the paths end at low or middle remainder bits rather than the top of the carry chain. The clock period fits:

    T ≈ 4.23 ns + 0.061 ns × WIDTH

| WIDTH | Clock period (ns) | Model 4.23 + 0.061 × W (ns) |
|---|---|---|
| 8 | 4.724 | 4.72 |
| 16 | 5.136 | 5.21 |
| 32 | 6.071 | 6.18 |
| 64 | 7.984 | 8.13 |
| 128 | 12.082 | 12.04 |

**Radix-4 pays off from 16 bits on.** At 8 bits the extra selection logic costs more than halving the cycle count saves (28.3 ns against 26.2 ns for restoring). From 16 bits on, radix-4 is faster, and its advantage grows with width (24 %, 29 %, 36 % and 41 % at 16–128 bits), approaching the 50 % limit of two quotient bits per cycle.

**Comparison with the radix-4 Booth multiplier.** Both process two bits per cycle, but the Booth multiplier chooses its digit from register bits before the adder, while the radix-4 divider chooses its digit from three borrows after the subtractors. The divider's per-cycle penalty is therefore larger (13–38 % in Fmax, against 5–19 % for Booth), and it pays off only from 16 bits on, against 8 bits for Booth.

## Comparison of the sequential dividers (Architectures 1–3)

**Latency (ns, lower is better)**

| WIDTH | A1 Restoring | A2 Non-restoring | A3 Radix-4 |
|---|---|---|---|
| 8 | **26.2** | 35.5 | 28.3 |
| 16 | 67.7 | 75.7 | **51.4** |
| 32 | 152.9 | 169.2 | **109.3** |
| 64 | 425.4 | 448.3 | **271.5** |
| 128 | 1,362.9 | 1,401.9 | **797.4** |

**Logic elements (lower is better)**

| WIDTH | A1 | A2 | A3 |
|---|---|---|---|
| 8 | **35** | 59 | 89 |
| 16 | **60** | 101 | 152 |
| 32 | **118** | 182 | 263 |
| 64 | **236** | 343 | 497 |
| 128 | **471** | 664 | 1,000 |

**Area × latency (LE·ns, lower is better)**

| WIDTH | A1 | A2 | A3 |
|---|---|---|---|
| 8 | **917** | 2,095 | 2,519 |
| 16 | **4,062** | 7,646 | 7,813 |
| 32 | **18,042** | 30,794 | 28,746 |
| 64 | **100,394** | 153,767 | 134,936 |
| 128 | **641,926** | 930,862 | 797,400 |

**Clock period models**

| Design | Model | Logic levels | Where the extra LUT level sits |
|---|---|---|---|
| A1 Restoring | 2.40 + 0.064 × W ns | 2 | Restore multiplexer, after the carry chain |
| A2 Non-restoring | 3.06 + 0.060 × W ns | 3 | Operand select, before the carry chain |
| A3 Radix-4 | 4.23 + 0.061 × W ns | 4–5 | Priority logic and 4-way multiplexer, after the carry chains |

All three share the same carry-chain slope (about 0.06 ns per bit). They differ in the fixed cost of their decision logic and in the number of cycles per division.

**Findings**

- **Lowest latency:** restoring at 8 bits; radix-4 from 16 bits on (up to 41 % faster than restoring at 128 bits).
- **Lowest cost and best area × latency:** restoring at every width.
- **Non-restoring** is never the best choice on this FPGA: it is larger than restoring, slightly slower per cycle, and needs one extra cycle.

---

## Architecture 4: Combinational Restoring Array Divider

`ARCH = 3` · files `div_array_comb.v`, `div_restoring_step.v`

The restoring divider unrolled in space: WIDTH copies of the restoring division step chained one after another, computing the whole division in a single pass. Each row needs the previous row's remainder, so the rows work strictly one after another: every row's full subtraction, borrow and restore multiplexer must finish before the next row can start. `int_div_top` registers the inputs and outputs, so the latency is 2 cycles, and a new division can start every cycle.

### 8-bit division (`WIDTH = 8`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 145 | 22,320 | < 1 % |
| Total registers | 34 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 32 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 145 (26) | 34 (34) |
| └ `div_array_comb:g_comb.u_core` | 128 (0) | 0 (0) |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:g_row[0].u_step` | 16 | 0 |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:g_row[1]` … `g_row[5]` | 18 each | 0 |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:g_row[6]`, `g_row[7]` | 11 each | 0 |

**Register count check.** All 34 registers are in `int_div_top`: input registers `n_r` (8) + `d_r` (8), output registers `q_r` (8) + `r_r` (8), and valid flags `v1` + `v2` (2). The array has no registers; it is purely combinational. Row 0 is smaller because its remainder input is constant zero; the last two rows were partly simplified by synthesis.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **53.20 MHz** |
| Restricted Fmax | 53.20 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 18.798 ns |
| Setup slack at the 5 ns target | −13.798 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 2 cycles (input register → output register) |
| **Latency (ns)** | **2 × 18.798 = 37.6 ns** |
| **Throughput** | **53.2 divisions/µs** (one division per cycle) |

#### Critical path

| Item | Value |
|---|---|
| From | `g_comb.n_r[7]` (input register: top dividend bit) |
| To | `g_comb.r_r[1]` (output register: remainder) |
| Data delay | 19.055 ns |
| Clock skew | +0.262 ns |
| Number of logic levels | **15** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 79 | 11.328 ns | 59 % |
| IC (routing) | 78 | 7.528 ns | 40 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 1 % |

All 10 slowest paths start at `n_r[7]` and end in the remainder output register, `r_r[1]`–`r_r[7]`, with the same data delay (19.055 ns).

**Interpretation.** The top dividend bit enters row 0, and the signal passes through all 8 rows in series. Each row's full borrow chain must finish, and its restore multiplexer settle, before the next row can start, because the next row's remainder input is the multiplexer output. That is about 2 logic levels per row (15 in total) and about 2.4 ns per row, close to one cycle of the sequential restoring divider (2.91 ns, which also includes register overhead). Total delay is therefore about WIDTH × (one restoring step), and since each step's carry chain also grows with WIDTH, the delay should grow roughly with WIDTH².

**Compared with the array multiplier (Architecture 3 of the multiplier, 8-bit).** Similar logic (145 against 160 LEs), but 3.1× slower (53.20 against 167.08 MHz). The multiplier's rows are carry-save adders: no carry travels along a row, so each row adds only a constant delay of about 0.74 ns. The divider's rows each contain a full borrow chain whose result decides the row's output, so nothing can overlap.

**Compared with the restoring divider (Architecture 1, 8-bit).** Throughput is 39 % higher (53.2 against 38.2 divisions/µs), because a new division can start every cycle. Latency is 44 % worse (37.6 against 26.2 ns): the 2-cycle latency includes one full clock period for the input register stage, and the array's single cycle costs about as much as the sequential divider's 8 steps. Logic is 4.1× (35 → 145 LEs).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | Exhaustive: all 65,536 (n, d) pairs, including all 256 divisions by zero |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 2 cycles (max 2) |
| Simulated time | 873,675 ns |

ModelSim transcript:

```
# WIDTH=8 ARCH=3 : 65536 tests, 0 errors, latency=2 (max 2) cycles -> PASS
```

### 16-bit division (`WIDTH = 16`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 545 | 22,320 | 2 % |
| Total registers | 66 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 64 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 545 (47) | 66 (66) |
| └ `div_array_comb:g_comb.u_core` (16 rows) | 512 (0) | 0 (0) |

**Register count check.** All 66 registers are in `int_div_top`: `n_r` + `d_r` (32), `q_r` + `r_r` (32), and `v1` + `v2` (2). The array has no registers.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **19.73 MHz** |
| Restricted Fmax | 19.73 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 50.672 ns |
| Setup slack at the 5 ns target | −45.672 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 2 cycles (input register → output register) |
| **Latency (ns)** | **2 × 50.672 = 101.3 ns** |
| **Throughput** | **19.7 divisions/µs** (one division per cycle) |

#### Critical path

| Item | Value |
|---|---|
| From | `g_comb.d_r[0]` (input register: divisor) |
| To | `g_comb.r_r[1]` (output register: remainder) |
| Data delay | 50.930 ns |
| Clock skew | +0.263 ns |
| Number of logic levels | **31** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 272 | 28.645 ns | 56 % |
| IC (routing) | 271 | 22.086 ns | 43 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | < 1 % |

All 10 slowest paths start at `d_r[0]` and end in the remainder output register (`r_r[1]`–`r_r[8]`), with practically the same data delay.

**Interpretation.** The divisor feeds every row's subtractor, and the path passes through all 16 rows in series: about 2 logic levels per row (31 in total), and about 3.18 ns per row.

**Compared with 8-bit: the delay grows with WIDTH².** The clock period grew 2.70× (18.798 → 50.672 ns), more than the 2× of the doubled row count, because each row also got slower (2.38 → 3.18 ns, a longer borrow chain). Delay = (number of rows) × (delay per row), and both grow with width. Logic grew 3.76× (145 → 545 LEs), also about WIDTH².

| | 8-bit | 16-bit | Growth |
|---|---|---|---|
| Rows in series | 8 | 16 | 2× |
| Delay per row | 2.38 ns | 3.18 ns | 1.34× |
| Clock period | 18.798 ns | 50.672 ns | **2.70×** |
| Logic elements | 145 | 545 | 3.76× |

**Compared with the sequential dividers (16-bit).** Latency (101.3 ns) is 50 % worse than the restoring divider's (67.7 ns) and about twice the radix-4 divider's (51.4 ns). Throughput is 33 % higher than the restoring divider's (19.7 against 14.8 divisions/µs), for 9.1× its logic (60 → 545 LEs).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 2 cycles (max 2) |
| Simulated time | 27,015 ns |

ModelSim transcript:

```
# WIDTH=16 ARCH=3 : 2016 tests, 0 errors, latency=2 (max 2) cycles -> PASS
```

### 32-bit division (`WIDTH = 32`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 2,116 | 22,320 | 9 % |
| Total registers | 130 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 128 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 2,116 (85) | 130 (130) |
| └ `div_array_comb:g_comb.u_core` (32 rows) | 2,048 (0) | 0 (0) |

**Register count check.** All 130 registers are in `int_div_top`: `n_r` + `d_r` (64), `q_r` + `r_r` (64), and `v1` + `v2` (2). The array has no registers.

**The array's logic is exactly 2 × WIDTH²** at every width so far (128, 512 and 2,048 logic cells at 8, 16 and 32 bits): each of the WIDTH rows is a WIDTH-bit subtractor plus a WIDTH-bit restore multiplexer.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **7.22 MHz** |
| Restricted Fmax | 7.22 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 138.592 ns |
| Setup slack at the 5 ns target | −133.592 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 2 cycles (input register → output register) |
| **Latency (ns)** | **2 × 138.592 = 277.2 ns** |
| **Throughput** | **7.2 divisions/µs** (one division per cycle) |

#### Critical path

| Item | Value |
|---|---|
| From | `g_comb.d_r[0]` (input register: divisor) |
| To | `g_comb.r_r[25]` (output register: remainder) |
| Data delay | 138.874 ns |
| Clock skew | +0.287 ns |
| Number of logic levels | **63** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 974 | 82.020 ns | 59 % |
| IC (routing) | 973 | 56.655 ns | 41 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | < 1 % |

All 10 slowest paths start at `d_r[0]` and end at `r_r[25]`.

**Interpretation.** The same path as at 16 bits: the divisor passes through all 32 rows in series, about 2 logic levels per row (63 in total) and about 4.34 ns per row.

**Compared with 16-bit.** The clock period grew 2.74× (50.672 → 138.592 ns), and logic grew 3.88× (545 → 2,116 LEs). The delay per row keeps growing with the row's borrow-chain length:

| WIDTH | Delay per row | Clock period |
|---|---|---|
| 8 | 2.38 ns | 18.8 ns |
| 16 | 3.18 ns | 50.7 ns |
| 32 | 4.34 ns | 138.6 ns |

The delay per row fits about 1.7 + 0.08 × WIDTH ns, so the clock period is about WIDTH × (1.7 + 0.08 × WIDTH) ns.

**Compared with the sequential dividers (32-bit).** Latency (277.2 ns) is 81 % worse than the restoring divider's (152.9 ns) and 2.5× the radix-4 divider's (109.3 ns). Throughput (7.2 divisions/µs) is only 11 % above the restoring divider's (6.5), and now **below** the radix-4 divider's (9.2), while using 18× the restoring divider's logic (118 → 2,116 LEs) and 8× the radix-4 divider's (263).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 2 cycles (max 2) |
| Simulated time | 27,015 ns |

ModelSim transcript:

```
# WIDTH=32 ARCH=3 : 2016 tests, 0 errors, latency=2 (max 2) cycles -> PASS
```

### 64-bit division (`WIDTH = 64`)

**Result: compilation did not complete.** Quartus did not finish compiling this design within a practical time (more than 15 minutes), both with the standard 5 ns clock constraint and with a relaxed 500 ns constraint. No measured resource or timing results are available.

**Likely cause.** The design is large (about 8,400 logic elements, about 37 % of the device) and has an extremely long combinational path, about 127 logic levels through 64 rows in series. With a clock target far below what the path can achieve, the timing-driven fitter spends a very long time trying to improve placement and routing.

**Estimate, from the 8–32-bit measurements (not measured).** The array's logic has been exactly 2 × WIDTH² logic cells, plus the top-level registers, and its clock period about WIDTH × (1.7 + 0.08 × WIDTH) ns:

| Metric | Estimated value |
|---|---|
| Total logic elements | ≈ 8,350 (2 × 64² = 8,192 in the array, plus the top level), about 37 % of the device |
| Total registers | 258 (`n_r`, `d_r`, `q_r`, `r_r` = 4 × 64, plus `v1`, `v2`) |
| Logic levels on the critical path | ≈ 127 (about 2 per row) |
| Clock period | ≈ 64 × (1.7 + 0.08 × 64) ≈ 440 ns |
| Fmax | ≈ 2.3 MHz |
| Latency | 2 cycles, ≈ 870 ns |
| Throughput | ≈ 2.3 divisions/µs |

#### Functional simulation

Not run.

### 128-bit division (`WIDTH = 128`)

**Result: not compiled.** Given the 64-bit result, this design was not compiled. It would also not fit on the device.

**Estimate, from the 8–32-bit measurements (not measured).**

| Metric | Estimated value |
|---|---|
| Total logic elements | ≈ 33,100 (2 × 128² = 32,768 in the array, plus the top level), **about 148 % of the device: does not fit** |
| Total registers | 514 (4 × 128 + 2) |
| Logic levels on the critical path | ≈ 255 |
| Clock period | ≈ 128 × (1.7 + 0.08 × 128) ≈ 1,530 ns |
| Fmax | ≈ 0.65 MHz |
| Latency | 2 cycles, ≈ 3,060 ns |
| Throughput | ≈ 0.65 divisions/µs |

#### Functional simulation

Not run.

### Summary across widths

| WIDTH | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (div/µs) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|
| 8 | 145 | 34 | 0 | 0 | 53.20 | 2 | 37.6 | 53.2 | `n_r[7]` → `r_r[1]` (8 rows) | PASS (65,536 / 65,536) |
| 16 | 545 | 66 | 0 | 0 | 19.73 | 2 | 101.3 | 19.7 | `d_r[0]` → `r_r[1]` (16 rows) | PASS (2,016 / 2,016) |
| 32 | 2,116 | 130 | 0 | 0 | 7.22 | 2 | 277.2 | 7.2 | `d_r[0]` → `r_r[25]` (32 rows) | PASS (2,016 / 2,016) |
| 64 | est. ≈ 8,350 | 258 | – | – | **compilation did not complete** (est. ≈ 2.3) | 2 | est. ≈ 870 | est. ≈ 2.3 | – | not run |
| 128 | est. ≈ 33,100 (148 %) | 514 | – | – | **not compiled; would not fit** (est. ≈ 0.65) | 2 | est. ≈ 3,060 | est. ≈ 0.65 | – | not run |

### Conclusions for the Combinational Restoring Array Divider

**Logic grows exactly with 2 × WIDTH².** The array has WIDTH rows, each a WIDTH-bit subtractor plus a WIDTH-bit restore multiplexer: 128, 512 and 2,048 logic cells at 8, 16 and 32 bits. The only registers are the input and output registers in `int_div_top` (4 × WIDTH + 2). No memory bits and **no embedded multipliers** were used.

**Delay grows with WIDTH², and this is the decisive weakness.** Every row must finish its full borrow chain and restore multiplexer before the next row can start, because the next row's remainder input is that multiplexer's output. The rows therefore work strictly one after another, at about 2 logic levels per row (15, 31 and 63 logic levels at 8, 16 and 32 bits). Each row also gets slower as its borrow chain lengthens:

| WIDTH | Delay per row | Clock period | Growth per doubling |
|---|---|---|---|
| 8 | 2.38 ns | 18.8 ns | – |
| 16 | 3.18 ns | 50.7 ns | 2.70× |
| 32 | 4.34 ns | 138.6 ns | 2.74× |

The clock period fits about WIDTH × (1.7 + 0.08 × WIDTH) ns: the number of rows times a delay per row that itself grows with WIDTH.

**Comparison with the array multiplier.** The array multiplier (Architecture 3 of the multiplier) has a similar structure and similar logic, but its rows are carry-save adders with no carry travelling along a row. Each row adds only a constant delay (about 0.74 ns), so its delay grows only linearly with WIDTH. At 8 bits the divider array is already 3.1× slower (53.20 against 167.08 MHz), and the gap grows with width. Division cannot use carry-save rows in this way, because each row's result must be fully known (the sign of the remainder) before the next row can decide what to do.

**Comparison with the sequential dividers.** The array accepts a new division every cycle, but its clock is so slow that this advantage disappears quickly:

| WIDTH | Latency A1 / A3 / **A4** (ns) | Throughput A1 / A3 / **A4** (div/µs) | Logic elements A1 / A3 / **A4** |
|---|---|---|---|
| 8 | 26.2 / 28.3 / **37.6** | 38.2 / 35.3 / **53.2** | 35 / 89 / **145** |
| 16 | 67.7 / 51.4 / **101.3** | 14.8 / 19.5 / **19.7** | 60 / 152 / **545** |
| 32 | 152.9 / 109.3 / **277.2** | 6.5 / 9.2 / **7.2** | 118 / 263 / **2,116** |

The array has the worst latency of the three at every width. It has the highest throughput only at 8 and 16 bits (and only barely at 16); from 32 bits on, the radix-4 divider gives more throughput with an eighth of the logic. Beyond 32 bits the design becomes impractical to compile, and at 128 bits it does not fit.

**Overall.** Unrolling the restoring divider into a single-pass array is a poor trade on this FPGA: WIDTH² logic for no latency gain, and a throughput gain only at small widths. Pipelining the array (Architecture 5) addresses exactly this problem: registers between the rows shorten the clock period from WIDTH rows to a few rows.

---

## Architecture 5: Pipelined Restoring Array Divider

`ARCH = 4` · `ROWS_PER_STAGE = 1` · files `div_array_pipe.v`, `div_restoring_step.v`

The combinational array (Architecture 4) cut into a pipeline: a register after every row, so each clock period contains only one restoring step. Each stage carries its remainder, the shifting quotient and a copy of the divisor to the next stage. One division leaves the pipeline every cycle; the latency is WIDTH + 1 cycles (input register plus one stage per row). `in_valid` travels through a matching shift register to give `out_valid`.

### 8-bit division (`WIDTH = 8`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 222 | 22,320 | < 1 % |
| Total registers | 209 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 32 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 222 (0) | 209 (0) |
| └ `div_array_pipe:g_pipe.u_core` | 222 (143) | 209 (209) |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:g_row[0].u_step` | 17 | 0 |
| &nbsp;&nbsp;&nbsp;└ `div_restoring_step:g_row[1]` … `g_row[7]` | 18 each | 0 |

**Register count check.** The code has 217 register bits: input registers `n_r` + `d_r` (16), 8 pipeline stages × (`rem_r` + `nq_r` + `d_rr` = 24 bits) = 192, and the valid shift register (9). Synthesis removed 8, leaving **209**: the last stage's copy of the divisor (`d_rr` after row 7), which no later row uses.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **249.07 MHz** |
| Restricted Fmax | 249.07 MHz (just below the 250 MHz clock-pin limit, so limited by the logic) |
| Critical path delay (clock period at Fmax) | 4.015 ns |
| Setup slack at the 5 ns target | +0.985 ns |
| Latency | 9 cycles (input register + 8 stages) |
| **Latency (ns)** | **9 × 4.015 = 36.1 ns** |
| **Throughput** | **249.1 divisions/µs** (one division per cycle) |
| Throughput per LE | 1.12 divisions/µs per LE |

#### Critical path

| Item | Value |
|---|---|
| From | `div_array_pipe:g_pipe.u_core\|g_row[3].g_reg.rem_r[0]` (stage 3 register) |
| To | `div_array_pipe:g_pipe.u_core\|g_row[4].g_reg.rem_r[3]` (stage 4 register) |
| Data delay | 3.950 ns |
| Clock skew | −0.060 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 12 | 1.913 ns | 48 % |
| IC (routing) | 11 | 1.838 ns | 47 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 5 % |

All 10 slowest paths go from stage 3's registers (`rem_r`, `d_rr`, `nq_r`) to `g_row[4].g_reg.rem_r[3]`, through one row.

**Interpretation.** Pipelining reduced the critical path from all 8 rows (15 logic levels) to a single row: one restoring step, subtract → borrow → restore multiplexer, 2 logic levels. All stages are the same, so the slowest one is set by placement (here stage 4).

**Compared with the sequential restoring divider (Architecture 1, 8-bit).** Each pipeline stage is the same logic as the sequential divider's single step, but Fmax is 28 % lower (343.64 → 249.07 MHz). Logic is identical (2 levels, about 1.9 ns of cell delay), but routing is more than twice as long (0.849 → 1.838 ns). The sequential divider feeds one step back into its own registers, so everything is placed close together; the pipeline lays out 8 copies of the step in a line, and each stage's registers drive the next stage's logic over longer wires. Throughput is **6.5× higher** (38.2 → 249.1 divisions/µs) for 6.3× the logic (35 → 222 LEs); latency is 38 % higher (26.2 → 36.1 ns).

**Compared with the combinational array (Architecture 4, 8-bit).** Fmax and throughput are **4.7× higher** (53.20 → 249.07 MHz), and latency is slightly lower (37.6 → 36.1 ns), for 53 % more logic elements (145 → 222) and 6× the registers (34 → 209).

**Throughput per LE** is the best of all dividers so far at 8 bits: 1.12, against 1.09 (A1), 0.48 (A2), 0.40 (A3) and 0.37 (A4).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | Exhaustive: all 65,536 (n, d) pairs, including all 256 divisions by zero |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 9 cycles (max 9) |
| Simulated time | 873,745 ns |

The simulated time is 70 ns (7 cycles) longer than for the combinational array at 8 bits (873,675 ns), matching the 7 extra cycles of latency with the same one-per-cycle throughput.

ModelSim transcript:

```
# WIDTH=8 ARCH=4 : 65536 tests, 0 errors, latency=9 (max 9) cycles -> PASS
```

### 16-bit division (`WIDTH = 16`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 843 | 22,320 | 4 % |
| Total registers | 801 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 64 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 843 (0) | 801 (0) |
| └ `div_array_pipe:g_pipe.u_core` (16 stages) | 843 (556) | 801 (801) |

**Register count check.** The code has 817 register bits: `n_r` + `d_r` (32), 16 stages × (`rem_r` + `nq_r` + `d_rr` = 48 bits) = 768, and the valid shift register (17). Synthesis removed the last stage's unused divisor copy (16 bits), leaving **801**.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **226.50 MHz** |
| Restricted Fmax | 226.50 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 4.415 ns |
| Setup slack at the 5 ns target | +0.585 ns |
| Latency | 17 cycles (input register + 16 stages) |
| **Latency (ns)** | **17 × 4.415 = 75.1 ns** |
| **Throughput** | **226.5 divisions/µs** (one division per cycle) |
| Throughput per LE | 0.27 divisions/µs per LE |

#### Critical path

| Item | Value |
|---|---|
| From | `div_array_pipe:g_pipe.u_core\|g_row[4].g_reg.rem_r[0]` (stage 4 register) |
| To | `div_array_pipe:g_pipe.u_core\|g_row[5].g_reg.rem_r[2]` (stage 5 register) |
| Data delay | 4.343 ns |
| Clock skew | −0.067 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 20 | 1.974 ns | 45 % |
| IC (routing) | 19 | 2.170 ns | 50 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 5 % |

The 10 slowest paths are single-row paths from stage 4 to stage 5 (`rem_r[0]`, `rem_r[4]` → `rem_r[1]`–`rem_r[5]`) and from stage 12 to stage 13.

**Interpretation.** One restoring step per stage, 2 logic levels, as at 8 bits. All stages are identical, so the slowest one is set by placement.

**Compared with 8-bit.** Fmax fell only 9 % (249.07 → 226.50 MHz) for twice the width. Cell delay barely changed (1.913 → 1.974 ns), because the longer carry chain adds little; most of the increase is routing (1.838 → 2.170 ns), as each stage's registers drive a wider row.

**Compared with the sequential restoring divider (Architecture 1, 16-bit).** Fmax is 10 % lower (251.19 → 226.50 MHz; 28 % lower at 8 bits), and latency 11 % higher (67.7 → 75.1 ns). Throughput is **15× higher** (14.8 → 226.5 divisions/µs), for 14× the logic (60 → 843 LEs).

**Compared with the combinational array (Architecture 4, 16-bit).** Fmax and throughput are 11.5× higher (19.73 → 226.50 MHz), and latency is 26 % lower (101.3 → 75.1 ns), for 55 % more logic elements (545 → 843).

**Throughput per LE** is again the best of all dividers: 0.27, against 0.25 (A1), 0.13 (A2), 0.13 (A3) and 0.04 (A4).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 17 cycles (max 17) |
| Simulated time | 27,165 ns |

ModelSim transcript:

```
# WIDTH=16 ARCH=4 : 2016 tests, 0 errors, latency=17 (max 17) cycles -> PASS
```

### 32-bit division (`WIDTH = 32`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 3,283 | 22,320 | 15 % |
| Total registers | 3,137 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 128 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 3,283 (0) | 3,137 (0) |
| └ `div_array_pipe:g_pipe.u_core` (32 stages) | 3,283 (2,195) | 3,137 (3,137) |

**Register count check.** The code has 3,169 register bits: `n_r` + `d_r` (64), 32 stages × (`rem_r` + `nq_r` + `d_rr` = 96 bits) = 3,072, and the valid shift register (33). Synthesis removed the last stage's unused divisor copy (32 bits), leaving **3,137**. Registers are now 96 % of the logic-element count.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **203.21 MHz** |
| Restricted Fmax | 203.21 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 4.921 ns |
| Setup slack at the 5 ns target | +0.079 ns |
| Latency | 33 cycles (input register + 32 stages) |
| **Latency (ns)** | **33 × 4.921 = 162.4 ns** |
| **Throughput** | **203.2 divisions/µs** (one division per cycle) |
| Throughput per LE | 0.062 divisions/µs per LE |

#### Critical path

| Item | Value |
|---|---|
| From | `div_array_pipe:g_pipe.u_core\|g_row[10].g_reg.rem_r[2]` (stage 10 register) |
| To | `div_array_pipe:g_pipe.u_core\|g_row[11].g_reg.rem_r[18]` (stage 11 register) |
| Data delay | 4.857 ns |
| Clock skew | −0.059 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 34 | 2.675 ns | 55 % |
| IC (routing) | 33 | 1.983 ns | 41 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 4 % |

The 10 slowest paths are all single-row paths, spread over different stages (4→5, 10→11, 16→17, 17→18 and 28→29).

**Interpretation.** One restoring step per stage, 2 logic levels, as at every width. The slowest paths are spread across many stages, because all stages are identical and only placement differs.

**Compared with 16-bit.** Fmax fell 10 % (226.50 → 203.21 MHz), the same rate as from 8 to 16 bits (9 %). Cell delay grew from 1.974 ns to 2.675 ns as the row's carry chain doubled.

**Compared with the sequential restoring divider (Architecture 1, 32-bit).** Fmax is only 6 % lower (215.89 → 203.21 MHz), and latency 6 % higher (152.9 → 162.4 ns). Throughput is **31× higher** (6.5 → 203.2 divisions/µs), for 28× the logic (118 → 3,283 LEs).

**Compared with the combinational array (Architecture 4, 32-bit).** Fmax and throughput are 28× higher (7.22 → 203.21 MHz), and latency is 41 % lower (277.2 → 162.4 ns), for 55 % more logic elements (2,116 → 3,283).

**Throughput per LE** is still the best of all dividers, but the margin is narrowing: 0.062, against 0.055 (A1), 0.032 (A2), 0.035 (A3) and 0.003 (A4).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 33 cycles (max 33) |
| Simulated time | 27,325 ns |

ModelSim transcript:

```
# WIDTH=32 ARCH=4 : 2016 tests, 0 errors, latency=33 (max 33) cycles -> PASS
```

### 64-bit division (`WIDTH = 64`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 13,052 | 22,320 | **58 %** |
| Total registers | 12,417 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 256 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 13,052 (0) | 12,417 (0) |
| └ `div_array_pipe:g_pipe.u_core` (64 stages) | 13,052 | 12,417 (12,417) |

**Register count check.** The code has 12,481 register bits: `n_r` + `d_r` (128), 64 stages × (`rem_r` + `nq_r` + `d_rr` = 192 bits) = 12,288, and the valid shift register (65). Synthesis removed the last stage's unused divisor copy (64 bits), leaving **12,417**. Registers are 95 % of the logic-element count.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **141.30 MHz** |
| Restricted Fmax | 141.30 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 7.077 ns |
| Setup slack at the 5 ns target | −2.077 ns (target not met; expected, since the target is deliberately tight) |
| Latency | 65 cycles (input register + 64 stages) |
| **Latency (ns)** | **65 × 7.077 = 460.0 ns** |
| **Throughput** | **141.3 divisions/µs** (one division per cycle) |
| Throughput per LE | 0.0108 divisions/µs per LE |

#### Critical path

| Item | Value |
|---|---|
| From | `div_array_pipe:g_pipe.u_core\|g_row[51].g_reg.d_rr[10]` (stage 51 divisor copy) |
| To | `div_array_pipe:g_pipe.u_core\|g_row[52].g_reg.rem_r[15]` (stage 52 register) |
| Data delay | 7.010 ns |
| Clock skew | −0.062 ns |
| Number of logic levels | 2 |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 59 | 4.347 ns | 62 % |
| IC (routing) | 58 | 2.464 ns | 35 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 3 % |

The 10 slowest paths are single-row paths spread over many stages (1→2, 6→7, 27→28, 29→30, 51→52), starting at a stage's remainder (`rem_r`) or divisor copy (`d_rr`).

**Interpretation.** One restoring step per stage, 2 logic levels, as at every width. Each stage's carry chain is the full row width, so doubling the width added 1.67 ns of carry-chain delay (2.675 → 4.347 ns) and Fmax fell 30 % (203.21 → 141.30 MHz), much more than the 9–10 % drops from 8 to 32 bits.

**One pipeline stage ≈ one sequential restoring step.** Each stage is the same logic as the sequential divider's single step, with somewhat longer routing, because the stages are spread across the chip instead of looping back locally:

| WIDTH | Sequential step (A1) | Pipeline stage (A5) | Difference |
|---|---|---|---|
| 8 | 2.910 ns | 4.015 ns | +1.10 ns |
| 16 | 3.981 ns | 4.415 ns | +0.43 ns |
| 32 | 4.632 ns | 4.921 ns | +0.29 ns |
| 64 | 6.545 ns | 7.077 ns | +0.53 ns |

**Compared with the sequential restoring divider (Architecture 1, 64-bit).** Both need 65 cycles, and the pipeline stage is 8 % slower than the sequential step, so latency is 8 % higher (425.4 → 460.0 ns). Throughput is **60× higher** (2.35 → 141.3 divisions/µs), for 55× the logic (236 → 13,052 LEs).

**Compared with the radix-4 divider (Architecture 3, 64-bit).** Latency is 69 % higher (271.5 → 460.0 ns), but throughput is 38× higher (3.68 → 141.3 divisions/µs).

**Throughput per LE** is still the best of all dividers, by a small margin: 0.0108, against 0.0100 (A1), 0.0065 (A2) and 0.0074 (A3).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 65 cycles (max 65) |
| Simulated time | 27,645 ns |

ModelSim transcript:

```
# WIDTH=64 ARCH=4 : 2016 tests, 0 errors, latency=65 (max 65) cycles -> PASS
```

### 128-bit division (`WIDTH = 128`)

**Result: does not fit on the EP4CE22F17C6.** Analysis & Synthesis succeeded, but the Fitter failed.

#### Resources

| Resource | Needed | Available | Utilization |
|---|---|---|---|
| Total logic elements | 66,049 | 22,320 | **296 %** |
| Total registers | 49,409 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 512 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

**Register count check.** The code has 49,537 register bits: `n_r` + `d_r` (256), 128 stages × (`rem_r` + `nq_r` + `d_rr` = 384 bits) = 49,152, and the valid shift register (129). Synthesis removed the last stage's unused divisor copy (128 bits), leaving **49,409**, exactly as predicted from the smaller widths.

Fitter error:

```
Error (170011): Design contains 33664 blocks of type combinational node.  However, the device contains only 22320 blocks.
Error (171000): Can't fit design in device
```

The design does not fit on either count: the registers alone (49,409) are 2.2× the device, and the combinational logic alone (33,664 nodes, close to the array's 2 × 128² = 32,768) is 1.5×. Fewer pipeline registers (`ROWS_PER_STAGE` > 1) would therefore not make it fit.

#### Timing

No timing results are available, because timing analysis requires a placed design.

**Estimate, from the 8–64-bit measurements (not measured).** One pipeline stage is about one sequential restoring step plus extra routing; the 128-bit restoring step takes 10.565 ns in Architecture 1, which suggests:

| Metric | Estimated value |
|---|---|
| Clock period | ≈ 11 ns |
| Fmax | ≈ 90 MHz |
| Latency | 129 cycles, ≈ 1,400–1,450 ns |
| Throughput | ≈ 90 divisions/µs |

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 129 cycles (max 129) |
| Simulated time | 28,285 ns |

ModelSim transcript:

```
# WIDTH=128 ARCH=4 : 2016 tests, 0 errors, latency=129 (max 129) cycles -> PASS
```

The design is functionally correct at 128 bits; it is simply too large for this device.

### Summary across widths

| WIDTH | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles) | Latency (ns) | Throughput (div/µs) | Throughput per LE | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 8 | 222 | 209 | 0 | 0 | 249.07 | 9 | 36.1 | 249.1 | 1.12 | one row (stage 3 → 4) | PASS (65,536 / 65,536) |
| 16 | 843 | 801 | 0 | 0 | 226.50 | 17 | 75.1 | 226.5 | 0.27 | one row (stage 4 → 5) | PASS (2,016 / 2,016) |
| 32 | 3,283 | 3,137 | 0 | 0 | 203.21 | 33 | 162.4 | 203.2 | 0.062 | one row (stage 10 → 11) | PASS (2,016 / 2,016) |
| 64 | 13,052 | 12,417 | 0 | 0 | 141.30 | 65 | 460.0 | 141.3 | 0.011 | one row (stage 51 → 52) | PASS (2,016 / 2,016) |
| 128 | 66,049 (296 %) | 49,409 | 0 | 0 | **does not fit** (est. ≈ 90) | 129 | est. ≈ 1,400–1,450 | est. ≈ 90 | – | – | PASS (2,016 / 2,016) |

### Conclusions for the Pipelined Restoring Array Divider

**Pipelining turns the slowest divider into the one with the highest throughput.** With a register after every row, the critical path shrinks from all WIDTH rows of the combinational array to a single restoring step (2 logic levels). Fmax is 4.7× (8 bits), 11.5× (16 bits) and 28× (32 bits) that of the combinational array, and one division leaves the pipeline every cycle. Throughput is the highest of all dividers at every width that fits: 249.1, 226.5, 203.2 and 141.3 divisions/µs, which is 6.5×, 15×, 31× and 60× the sequential restoring divider's.

**Latency is the price.** The pipeline needs WIDTH + 1 cycles, the same as the sequential restoring divider, and each stage is slightly slower than the sequential step (by 0.3–1.1 ns, from longer routing across the chip). Its latency is therefore 6–38 % higher than the sequential divider's at every width, and well above the radix-4 divider's.

**Registers dominate the cost.** Each stage stores its remainder, the shifting quotient and a copy of the divisor, about 3 × WIDTH bits per stage over WIDTH stages, so registers grow with about 3 × WIDTH². They are 95–96 % of the logic-element count from 32 bits on. Synthesis removed only the last stage's unused divisor copy. At 64 bits the design uses 58 % of the device; at 128 bits it would need about 221 % and does not fit. No memory bits (Auto Shift Register Replacement was off) and **no embedded multipliers** were used.

**Throughput per LE is the best of all dividers, but only narrowly at large widths:** 1.12, 0.27, 0.062 and 0.011 at 8–64 bits, against 1.09, 0.25, 0.055 and 0.010 for the sequential restoring divider.

**Overall.** The right choice when many divisions must be performed back to back and throughput matters more than latency or area. For a single division, the sequential restoring (small) or radix-4 (fast) dividers are better.


---

## Architecture 6: Newton–Raphson Reciprocal Divider

`ARCH = 5` · files `div_newton_raphson.v`, `mult_comb.v`

A completely different method: instead of producing the quotient digit by digit, it computes the reciprocal 1/d by **Newton's method** and then multiplies, n / d = n × (1/d).

1. **Normalize** d so its top bit is 1 (a leading-zero count and a shift).
2. **First guess:** X₀ = 3 − 2D, good to about 3 bits.
3. **Iterate K times:** X = X × (2 − D × X). **The number of correct bits doubles every iteration** (3 → 6 → 12 → …), so K grows only logarithmically: K = 2, 3, 4, 5 and 6 for 8–128 bits.
4. **Quotient estimate:** q = n × X, shifted back by the normalization amount.
5. **Remainder:** r = n − q × d.
6. **Correction:** add or subtract 1 from q while r is out of range (0–2 cycles).

All multiplications use **one shared multiplier**, `mult_comb`: a simple (2 × WIDTH + 2)-bit shift-and-add array built as a chain of adders, written from scratch. The latency depends on the data (because of the correction step and the divide-by-zero shortcut), so the **maximum** latency measured by the testbench is reported.

### 8-bit division (`WIDTH = 8`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 773 | 22,320 | 3 % |
| Total registers | 97 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 32 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 773 (0) | 97 (0) |
| └ `div_newton_raphson:g_seq.g_nr.u_core` | 773 (415) | 97 (97) |
| &nbsp;&nbsp;&nbsp;└ `mult_comb:u_mul` (shared 18 × 18 multiplier) | 366 | 0 |

The 415 logic cells directly in `div_newton_raphson` are the operand multiplexers for the shared multiplier, the leading-zero count and normalization shift, the variable shift of the quotient estimate, the initial-guess and `2 − D·X` subtractors, and the remainder and correction logic.

**Register count check.** The code has 93 register bits: `n_r`, `d_r`, `dn` (8 each), `s` (4), `x` (10), `t` (18), `qe` (10), `rem` (20), `it` (2), `state` (3), `busy` and `done` (2). Quartus re-encoded the 7-state state machine as **one-hot** (7 flip-flops instead of 3; the path names `state.S_ITA` and `state.S_ITB` show this), giving **97**.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **34.28 MHz** |
| Restricted Fmax | 34.28 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 29.175 ns |
| Setup slack at the 5 ns target | −24.175 ns (target not met; expected, since the target is deliberately tight) |
| Latency | **10 cycles (maximum)**; 1 cycle for divide by zero |
| **Latency (ns)** | **10 × 29.175 = 291.8 ns** |
| **Throughput** | **3.4 divisions/µs** (one division per 10 cycles, worst case) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_newton_raphson:g_seq.g_nr.u_core\|state.S_ITA` (one-hot state register) |
| To | `div_newton_raphson:g_seq.g_nr.u_core\|qe[0]` (quotient estimate) |
| Data delay | 29.407 ns |
| Clock skew | +0.237 ns |
| Number of logic levels | **27** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 47 | 17.406 ns | 59 % |
| IC (routing) | 46 | 11.802 ns | 40 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | 1 % |

All 10 slowest paths start at a state register (`state.S_ITA` or `state.S_ITB`) and end in `qe[0]` or `qe[1]`.

**Interpretation.** The state register selects the shared multiplier's operands through a multiplexer. The product then ripples through `mult_comb`, a chain of adders (one per multiplier bit), and through the variable shifter that undoes the normalization (`mp >> (2N − s)`), into the quotient estimate `qe`: 27 logic levels in one clock period. Because the same multiplier is used by every step, this one multiply-and-store path sets the clock period for the whole divider. The timing analyzer does not know that the state machine only loads `qe` in one specific state, so it times the worst-case route through all the shared logic.

**Compared with the sequential dividers (8-bit).** Newton–Raphson is the worst divider on every measure at 8 bits: latency 291.8 ns (11× the restoring divider's 26.2 ns), throughput 3.4 divisions/µs (against 38.2), and 773 logic elements (22× the restoring divider's 35). Its advantage, a cycle count that grows only logarithmically with width, cannot show at 8 bits, where the restoring divider needs only 9 cycles. Each of Newton–Raphson's 10 cycles costs a full multiplication.

#### Functional simulation

| Item | Value |
|---|---|
| Test type | Exhaustive: all 65,536 (n, d) pairs, including all 256 divisions by zero |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 10 cycles maximum (1 cycle for the first test, 0 ÷ 0, which uses the divide-by-zero shortcut) |
| Simulated time | 5,887,985 ns |

ModelSim transcript:

```
# WIDTH=8 ARCH=5 : 65536 tests, 0 errors, latency=1 (max 10) cycles -> PASS
```

### 16-bit division (`WIDTH = 16`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 2,100 | 22,320 | 9 % |
| Total registers | 170 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 64 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 2,100 (0) | 170 (0) |
| └ `div_newton_raphson:g_seq.g_nr.u_core` | 2,100 (881) | 170 (170) |
| &nbsp;&nbsp;&nbsp;└ `mult_comb:u_mul` (shared 34 × 34 multiplier) | 1,238 | 0 |

**Register count check.** The code has 166 register bits: `n_r`, `d_r`, `dn` (16 each), `s` (5), `x` (18), `t` (34), `qe` (18), `rem` (36), `it` (2), `state` (3), `busy` and `done` (2). The one-hot state encoding adds 4, giving **170**.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **17.50 MHz** |
| Restricted Fmax | 17.50 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 57.158 ns |
| Setup slack at the 5 ns target | −52.158 ns (target not met; expected, since the target is deliberately tight) |
| Latency | **12 cycles (maximum)**; 1 cycle for divide by zero |
| **Latency (ns)** | **12 × 57.158 = 685.9 ns** |
| **Throughput** | **1.46 divisions/µs** (one division per 12 cycles, worst case) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_newton_raphson:g_seq.g_nr.u_core\|state.S_ITA` (one-hot state register) |
| To | `div_newton_raphson:g_seq.g_nr.u_core\|qe[17]` (quotient estimate) |
| Data delay | 57.416 ns |
| Clock skew | +0.263 ns |
| Number of logic levels | **44** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 82 | 30.830 ns | 54 % |
| IC (routing) | 81 | 26.387 ns | 46 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | < 1 % |

The 10 slowest paths start at a state register (`state.S_ITA`, or `state.S_QEST` for one) and end in `qe[2]`, `qe[5]`, `qe[11]` or `qe[17]`.

**Interpretation.** The same multiply-and-store path as at 8 bits: state register → operand multiplexer → shared multiplier (`mult_comb`, now 34 × 34 bits) → variable shifter → quotient estimate. The multiplier is a chain of adders, one per multiplier bit, so its depth grows with its width: 44 logic levels, against 27 at 8 bits.

**Compared with 8-bit.** The clock period grew 1.96× (29.175 → 57.158 ns), and logic 2.7× (773 → 2,100 LEs; the multiplier alone 3.4×, 366 → 1,238). The clock period is almost exactly proportional to WIDTH: about 3.6 ns per bit at both widths (29.175 / 8 and 57.158 / 16). The number of cycles grew only from 10 to 12.

**Compared with the other dividers (16-bit).** Latency is 685.9 ns: 10× the restoring divider's (67.7 ns), 13× the radix-4 divider's (51.4 ns), and 6.8× the combinational array's (101.3 ns). Throughput is the lowest of all dividers (1.46 divisions/µs).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 12 cycles maximum (1 cycle for the first test, 0 ÷ 0) |
| Simulated time | 209,415 ns |

ModelSim transcript:

```
# WIDTH=16 ARCH=5 : 2016 tests, 0 errors, latency=1 (max 12) cycles -> PASS
```

### 32-bit division (`WIDTH = 32`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 6,449 | 22,320 | 29 % |
| Total registers | 316 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 128 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 6,449 (0) | 316 (0) |
| └ `div_newton_raphson:g_seq.g_nr.u_core` | 6,449 (1,960) | 316 (316) |
| &nbsp;&nbsp;&nbsp;└ `mult_comb:u_mul` (shared 66 × 66 multiplier) | 4,518 | 0 |

**Register count check.** The code has 312 register bits: `n_r`, `d_r`, `dn` (32 each), `s` (6), `x` (34), `t` (66), `qe` (34), `rem` (68), `it` (3), `state` (3), `busy` and `done` (2). The one-hot state encoding adds 4, giving **316**.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **9.15 MHz** |
| Restricted Fmax | 9.15 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 109.313 ns |
| Setup slack at the 5 ns target | −104.313 ns (target not met; expected, since the target is deliberately tight) |
| Latency | **14 cycles (maximum)**; 1 cycle for divide by zero |
| **Latency (ns)** | **14 × 109.313 = 1,530.4 ns** |
| **Throughput** | **0.65 divisions/µs** (one division per 14 cycles, worst case) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_newton_raphson:g_seq.g_nr.u_core\|state.S_ITB` (one-hot state register) |
| To | `div_newton_raphson:g_seq.g_nr.u_core\|qe[1]` (quotient estimate) |
| Data delay | 109.258 ns |
| Clock skew | −0.050 ns |
| Number of logic levels | **76** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 172 | 59.595 ns | 55 % |
| IC (routing) | 171 | 49.464 ns | 45 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | < 1 % |

All 10 slowest paths run from `state.S_ITB` to `qe[1]`, with data delays between 109.210 and 109.258 ns. That is many near-identical routes through the same adder array.

**Interpretation.** This is the same multiply-and-store path as at 8 and 16 bits: state register → operand multiplexer → shared multiplier (`mult_comb`, now 66 × 66 bits) → variable shifter → quotient estimate. The path now starts at `S_ITB`, the second step of a Newton–Raphson iteration, instead of `S_ITA`. That is only because, at this width, the operands used in that step make the multiplier's path slightly longer. The structure of the path is the same. The split between logic and routing stays at about 55 / 45, as at 16 bits.

**Compared with 16-bit.**

- **Clock period:** grew 1.91× (57.158 → 109.313 ns), and logic levels went from 44 to 76.
- **Logic:** grew 3.07× (2,100 → 6,449 LEs). The multiplier alone grew 3.65× (1,238 → 4,518), close to the 4× expected from its square-law size. The multiplier is now 70 % of the design.
- **Cycles:** grew only from 12 to 14.
- **Delay per bit:** the clock period is still roughly proportional to WIDTH, at about 3.4 ns per bit (3.6 ns at 8 and 16 bits).

**Compared with the other dividers (32-bit).** Latency is 1,530.4 ns:

| Divider | Latency (ns) | Newton–Raphson is slower by |
|---|---|---|
| Restoring | 152.9 | 10.0× |
| Non-restoring | 169.2 | 9.0× |
| Radix-4 | 109.3 | 14.0× |
| Combinational array | 277.2 | 5.5× |
| Pipelined array | 162.4 | 9.4× |

It uses 55× the logic of the restoring divider (6,449 against 118 LEs) and has the lowest throughput of all dividers (0.65 divisions/µs).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 14 cycles maximum (1 cycle for the first test, 0 ÷ 0) |
| Simulated time | 253,655 ns |

ModelSim transcript:

```
# WIDTH=32 ARCH=5 : 2016 tests, 0 errors, latency=1 (max 14) cycles -> PASS
```

### 64-bit division (`WIDTH = 64`)

#### Resources

| Resource | Used | Available | Utilization |
|---|---|---|---|
| Total logic elements | 21,405 | 22,320 | **96 %** |
| Total registers | 605 | – | – |
| Total pins | 5 | 154 | 3 % |
| Total virtual pins | 256 | – | – |
| Total memory bits | 0 | 608,256 | 0 % |
| Embedded multiplier 9-bit elements | **0** | 132 | 0 % |
| Total PLLs | 0 | 4 | 0 % |

Breakdown by entity (Fitter Resource Utilization by Entity):

| Entity | Logic cells | Dedicated logic registers |
|---|---|---|
| `int_div_top` | 21,405 (0) | 605 (0) |
| └ `div_newton_raphson:g_seq.g_nr.u_core` | 21,405 (4,254) | 605 (605) |
| &nbsp;&nbsp;&nbsp;└ `mult_comb:u_mul` (shared 130 × 130 multiplier) | 17,222 | 0 |

**Register count check.** The code has 601 register bits: `n_r`, `d_r`, `dn` (64 each), `s` (7), `x` (66), `t` (130), `qe` (66), `rem` (132), `it` (3), `state` (3), `busy` and `done` (2). The one-hot state encoding adds 4, giving **605**.

At 96 % utilization, this is the largest divider configuration that fits the EP4CE22. The shared multiplier alone takes 77 % of the device's logic elements.

#### Timing

| Metric | Value |
|---|---|
| **Fmax** | **4.68 MHz** |
| Restricted Fmax | 4.68 MHz (limited by the logic) |
| Critical path delay (clock period at Fmax) | 213.724 ns |
| Setup slack at the 5 ns target | −208.724 ns (target not met; expected, since the target is deliberately tight) |
| Latency | **16 cycles (maximum)**; 1 cycle for divide by zero |
| **Latency (ns)** | **16 × 213.724 = 3,419.6 ns** |
| **Throughput** | **0.29 divisions/µs** (one division per 16 cycles, worst case) |

#### Critical path

| Item | Value |
|---|---|
| From | `div_newton_raphson:g_seq.g_nr.u_core\|state.S_ITA` (one-hot state register) |
| To | `div_newton_raphson:g_seq.g_nr.u_core\|qe[20]` (quotient estimate) |
| Data delay | 214.007 ns |
| Clock skew | +0.288 ns |
| Number of logic levels | **141** |

Data-delay breakdown (Path #1, data arrival):

| Component | Count | Delay | Share |
|---|---|---|---|
| Cell (logic) | 329 | 116.610 ns | 54 % |
| IC (routing) | 328 | 97.198 ns | 45 % |
| uTco (register clock-to-output) | 1 | 0.199 ns | < 1 % |

All 10 slowest paths run from `state.S_ITA` to `qe[20]`, with data delays between 214.004 and 214.007 ns.

**Interpretation.** This is the same multiply-and-store path as at the smaller widths: state register → operand multiplexer → shared multiplier (`mult_comb`, now 130 × 130 bits) → variable shifter → quotient estimate. The design fills 96 % of the device, yet the split between logic and routing stays at about 55 / 45. Routing congestion therefore does not visibly lengthen the path; it is dominated by the depth of the multiplier's adder chain.

**Compared with 32-bit.**

- **Clock period:** grew 1.96× (109.313 → 213.724 ns), and logic levels went from 76 to 141.
- **Logic:** grew 3.32× (6,449 → 21,405 LEs). The multiplier alone grew 3.81× (4,518 → 17,222), close to the 4× expected from its square-law size. The multiplier is now 80 % of the design.
- **Cycles:** grew only from 14 to 16.
- **Delay per bit:** the clock period is still roughly proportional to WIDTH, at about 3.3 ns per bit.

**Compared with the other dividers (64-bit).** Latency is 3,419.6 ns:

| Divider | Latency (ns) | Newton–Raphson is slower by |
|---|---|---|
| Restoring | 425.4 | 8.0× |
| Non-restoring | 448.3 | 7.6× |
| Radix-4 | 271.5 | 12.6× |
| Combinational array | did not compile (estimate ≈ 870) | ≈ 3.9× |
| Pipelined array | 460.0 | 7.4× |

It uses 91× the logic of the restoring divider (21,405 against 236 LEs) and has the lowest throughput of all dividers (0.29 divisions/µs).

#### Functional simulation

| Item | Value |
|---|---|
| Test type | 16 directed corner cases (including divide by zero) + 2,000 random input pairs |
| Result | **PASS** |
| Errors | 0 |
| Measured latency | 16 cycles maximum (1 cycle for the first test, 0 ÷ 0) |
| Simulated time | 298,535 ns |

ModelSim transcript:

```
# WIDTH=64 ARCH=5 : 2016 tests, 0 errors, latency=1 (max 16) cycles -> PASS
```

### 128-bit division (`WIDTH = 128`)

**Not compiled and not simulated.** At 128 bits the design cannot fit the EP4CE22. The shared multiplier grows to 258 × 258 bits, and it grows with the square of its width (×3.65 from 16 to 32 bits, ×3.81 from 32 to 64). Its size alone is estimated at about 67,800 LEs, three times the device's 22,320.

Estimates, extrapolated from the 8–64-bit results:

| Metric | Estimate | Basis |
|---|---|---|
| Logic elements | ≈ 77,000 (≈ 345 % of the device) | multiplier ≈ 17,222 × (258 / 130)² ≈ 67,800; the rest ≈ 4,254 × 2.1 ≈ 9,000 |
| Registers | ≈ 1,180 | the same register list as at 64 bits, with every width doubled |
| Clock period | ≈ 422 ns (≈ 2.4 MHz) | T ≈ 4.9 + 3.26·W ns (fitted to the 32- and 64-bit results) |
| Latency (cycles, max) | 18 | the measured pattern 2·log₂W + 4 (10, 12, 14, 16 at 8–64 bits) |
| Latency (ns) | ≈ 7,600 | 18 × 422 |
| Throughput | ≈ 0.13 divisions/µs | 2.4 MHz ÷ 18 |

For comparison, the sequential restoring divider measured 1,362.9 ns using 471 LEs at 128 bits: about 5.6× faster with about 1/160 of the logic.

### Summary: A6 Newton–Raphson divider

| WIDTH | Logic elements | Registers | Memory bits | Emb. mult. | Fmax (MHz) | Latency (cycles, max) | Latency (ns) | Throughput (div/µs) | Critical path | Simulation |
|---|---|---|---|---|---|---|---|---|---|---|
| 8 | 773 | 97 | 0 | 0 | 34.28 | 10 | 291.8 | 3.43 | `state.S_ITA` → `qe[0]` (operand mux → multiplier → shifter) | PASS (exhaustive, 65,536) |
| 16 | 2,100 | 170 | 0 | 0 | 17.50 | 12 | 685.9 | 1.46 | `state.S_ITA` → `qe[17]` (operand mux → multiplier → shifter) | PASS (2,016 / 2,016) |
| 32 | 6,449 | 316 | 0 | 0 | 9.15 | 14 | 1,530.4 | 0.65 | `state.S_ITB` → `qe[1]` (operand mux → multiplier → shifter) | PASS (2,016 / 2,016) |
| 64 | 21,405 (96 %) | 605 | 0 | 0 | 4.68 | 16 | 3,419.6 | 0.29 | `state.S_ITA` → `qe[20]` (operand mux → multiplier → shifter) | PASS (2,016 / 2,016) |
| 128 | does not fit (est. ≈ 77,000, ≈ 345 %) | est. ≈ 1,180 | – | – | est. ≈ 2.4 | 18 (est.) | est. ≈ 7,600 | est. ≈ 0.13 | – | not run |

**Observations**

1. **The cycle count grows logarithmically, as the theory predicts.** The maximum latency is exactly 2·log₂W + 4 cycles (10, 12, 14, 16). Newton–Raphson doubles the number of correct bits in each iteration, so doubling WIDTH costs only one more iteration of two multiplications.
2. **The clock period grows linearly with WIDTH**, at about 3.3–3.6 ns per bit (T ≈ 4.9 + 3.26·W ns). Every cycle goes through the shared combinational multiplier (`mult_comb`), which is a chain of adders, one row per multiplier bit. Logic levels grew 27 → 44 → 76 → 141.
3. **Logic grows with the square of WIDTH**, driven by the multiplier. The multiplier's share of the design grows from 47 % at 8 bits to 59 %, 70 % and 80 % at 64 bits. The 64-bit version fills 96 % of the device, and 128 bits cannot fit.
4. **Logarithmic cycles cannot make up for a linear clock period.** Latency ≈ (2·log₂W + 4) × 3.3·W, which grows faster than the sequential restoring divider's W × (2.40 + 0.064·W). Here, each restoring cycle is a single carry chain at about 0.064 ns per bit, about 50× cheaper per bit than one cycle through the multiplier. As a result, Newton–Raphson is the slowest divider at every width (7–14× behind the best) and the largest one except for the pipelined array.
5. **Why the textbook advantage doesn't appear.** Newton–Raphson pays off when multiplication is fast: a carry-save or Wallace-tree multiplier with logarithmic depth, or hard DSP blocks. The project rules forbid `*`, so no embedded multipliers are used (0 / 132 at every width). The ripple-adder multiplier in `mult_comb` then makes every iteration as slow as a combinational array divide.
6. **Ways to improve it** (not implemented):
   - replace `mult_comb` with the Booth + Wallace multiplier from the multiplier project, which has logarithmic depth;
   - pipeline the multiplier and let the state machine wait several cycles per multiplication;
   - use a small ROM-based reciprocal seed, which saves an iteration.
   Even so, on this device a sequential restoring or radix-4 divider remains the better choice at these widths.


## Final comparison of divider architectures

All results are for the Cyclone IV E EP4CE22F17C6 (DE0-Nano), Slow 1200mV 85C model, with a 5 ns timing target, virtual pins, no embedded multipliers and no `*` or `/` operators.

**Metrics used**

- **Latency (ns)** = worst-case cycles × clock period at Fmax.
- **Throughput:** for the sequential designs (A1, A2, A3, A6), Fmax ÷ cycles per division. For the combinational and pipelined arrays (A4, A5), Fmax, since they accept a new division every cycle.
- **Area × latency** = LEs × latency, in LE·µs. Lower is better: a combined measure of cost and speed.
- **Throughput per LE** = throughput ÷ LEs, in divisions/µs per 1,000 LEs. Higher is better: how efficiently the logic is used.

In each table, **bold** marks the best value in the column. "est." marks values extrapolated from the smaller widths, for configurations that did not compile or do not fit.

### 8-bit

| Architecture | LEs | Fmax (MHz) | Cycles | Latency (ns) | Throughput (div/µs) | Area × latency (LE·µs) | Throughput per LE (div/µs per kLE) |
|---|---|---|---|---|---|---|---|
| A1 Restoring (seq) | **35** | **343.64** | 9 | **26.2** | 38.18 | **0.92** | 1,091 |
| A2 Non-restoring (seq) | 59 | 282.09 | 10 | 35.5 | 28.21 | 2.09 | 478 |
| A3 Radix-4 (seq) | 89 | 211.69 | 6 | 28.3 | 35.28 | 2.52 | 396 |
| A4 Combinational array | 145 | 53.20 | 2 | 37.6 | 53.20 | 5.45 | 367 |
| A5 Pipelined array | 222 | 249.07 | 9 | 36.1 | **249.07** | 8.01 | **1,122** |
| A6 Newton–Raphson | 773 | 34.28 | 10 | 291.8 | 3.43 | 225.6 | 4.4 |

### 16-bit

| Architecture | LEs | Fmax (MHz) | Cycles | Latency (ns) | Throughput (div/µs) | Area × latency (LE·µs) | Throughput per LE (div/µs per kLE) |
|---|---|---|---|---|---|---|---|
| A1 Restoring (seq) | **60** | **251.19** | 17 | 67.7 | 14.78 | **4.06** | 246 |
| A2 Non-restoring (seq) | 101 | 237.76 | 18 | 75.7 | 13.21 | 7.65 | 131 |
| A3 Radix-4 (seq) | 152 | 194.70 | 10 | **51.4** | 19.47 | 7.81 | 128 |
| A4 Combinational array | 545 | 19.73 | 2 | 101.3 | 19.73 | 55.2 | 36 |
| A5 Pipelined array | 843 | 226.50 | 17 | 75.1 | **226.50** | 63.3 | **269** |
| A6 Newton–Raphson | 2,100 | 17.50 | 12 | 685.9 | 1.46 | 1,440 | 0.69 |

### 32-bit

| Architecture | LEs | Fmax (MHz) | Cycles | Latency (ns) | Throughput (div/µs) | Area × latency (LE·µs) | Throughput per LE (div/µs per kLE) |
|---|---|---|---|---|---|---|---|
| A1 Restoring (seq) | **118** | **215.89** | 33 | 152.9 | 6.54 | **18.0** | 55.4 |
| A2 Non-restoring (seq) | 182 | 201.01 | 34 | 169.2 | 5.91 | 30.8 | 32.5 |
| A3 Radix-4 (seq) | 263 | 164.72 | 18 | **109.3** | 9.15 | 28.7 | 34.8 |
| A4 Combinational array | 2,116 | 7.22 | 2 | 277.2 | 7.22 | 586.6 | 3.4 |
| A5 Pipelined array | 3,283 | 203.21 | 33 | 162.4 | **203.21** | 533.2 | **61.9** |
| A6 Newton–Raphson | 6,449 | 9.15 | 14 | 1,530.4 | 0.65 | 9,870 | 0.10 |

### 64-bit

| Architecture | LEs | Fmax (MHz) | Cycles | Latency (ns) | Throughput (div/µs) | Area × latency (LE·µs) | Throughput per LE (div/µs per kLE) |
|---|---|---|---|---|---|---|---|
| A1 Restoring (seq) | **236** | **152.79** | 65 | 425.4 | 2.35 | **100.4** | 9.96 |
| A2 Non-restoring (seq) | 343 | 147.23 | 66 | 448.3 | 2.23 | 153.8 | 6.50 |
| A3 Radix-4 (seq) | 497 | 125.25 | 34 | **271.5** | 3.68 | 134.9 | 7.41 |
| A4 Combinational array | est. ≈ 8,350 (did not compile) | est. ≈ 2.3 | 2 | est. ≈ 870 | est. ≈ 2.3 | est. ≈ 7,265 | est. ≈ 0.28 |
| A5 Pipelined array | 13,052 | 141.30 | 65 | 460.0 | **141.30** | 6,004 | **10.83** |
| A6 Newton–Raphson | 21,405 (96 %) | 4.68 | 16 | 3,419.6 | 0.29 | 73,197 | 0.014 |

### 128-bit

| Architecture | LEs | Fmax (MHz) | Cycles | Latency (ns) | Throughput (div/µs) | Area × latency (LE·µs) | Throughput per LE (div/µs per kLE) |
|---|---|---|---|---|---|---|---|
| A1 Restoring (seq) | **471** | **94.65** | 129 | 1,362.9 | 0.73 | **641.9** | **1.56** |
| A2 Non-restoring (seq) | 664 | 92.73 | 130 | 1,401.9 | 0.71 | 930.9 | 1.07 |
| A3 Radix-4 (seq) | 1,000 | 82.77 | 66 | **797.4** | **1.25** | 797.4 | 1.25 |
| A4 Combinational array | does not fit (est. ≈ 33,100, 148 %) | est. ≈ 0.65 | 2 | est. ≈ 3,060 | – | – | – |
| A5 Pipelined array | does not fit (66,049, 296 %) | – | 129 | – | – | – | – |
| A6 Newton–Raphson | does not fit (est. ≈ 77,000, 345 %) | est. ≈ 2.4 | 18 | est. ≈ 7,600 | – | – | – |

At 128 bits only the three sequential, digit-by-digit dividers fit the device. They use 2–4.5 % of its logic elements.

### Latency across widths (ns)

| Architecture | 8 | 16 | 32 | 64 | 128 |
|---|---|---|---|---|---|
| A1 Restoring | **26.2** | 67.7 | 152.9 | 425.4 | 1,362.9 |
| A2 Non-restoring | 35.5 | 75.7 | 169.2 | 448.3 | 1,401.9 |
| A3 Radix-4 | 28.3 | **51.4** | **109.3** | **271.5** | **797.4** |
| A4 Combinational array | 37.6 | 101.3 | 277.2 | est. ≈ 870 | does not fit |
| A5 Pipelined array | 36.1 | 75.1 | 162.4 | 460.0 | does not fit |
| A6 Newton–Raphson | 291.8 | 685.9 | 1,530.4 | 3,419.6 | does not fit |

Radix-4's speed-up over restoring grows with width: 0.93× at 8 bits, then 1.32×, 1.40×, 1.57× and 1.71× at 128 bits. Halving the cycle count matters more as the per-cycle overhead becomes a smaller share of each cycle.

### Logic cost across widths (LEs)

| Architecture | 8 | 16 | 32 | 64 | 128 | Growth |
|---|---|---|---|---|---|---|
| A1 Restoring | **35** | **60** | **118** | **236** | **471** | linear (≈ 3.7·W) |
| A2 Non-restoring | 59 | 101 | 182 | 343 | 664 | linear (≈ 5.2·W) |
| A3 Radix-4 | 89 | 152 | 263 | 497 | 1,000 | linear (≈ 7.8·W) |
| A4 Combinational array | 145 | 545 | 2,116 | est. ≈ 8,350 | est. ≈ 33,100 | square-law (2·W²) |
| A5 Pipelined array | 222 | 843 | 3,283 | 13,052 | 66,049 | square-law |
| A6 Newton–Raphson | 773 | 2,100 | 6,449 | 21,405 | est. ≈ 77,000 | square-law (the multiplier) |

### Rankings

| Criterion | 8-bit | 16-bit | 32-bit | 64-bit | 128-bit |
|---|---|---|---|---|---|
| Lowest latency | A1 Restoring | A3 Radix-4 | A3 Radix-4 | A3 Radix-4 | A3 Radix-4 |
| Lowest cost (LEs) | A1 Restoring | A1 Restoring | A1 Restoring | A1 Restoring | A1 Restoring |
| Best area × latency | A1 Restoring | A1 Restoring | A1 Restoring | A1 Restoring | A1 Restoring |
| Highest throughput | A5 Pipelined | A5 Pipelined | A5 Pipelined | A5 Pipelined | A3 Radix-4 |
| Best throughput per LE | A5 Pipelined (A1 close) | A5 Pipelined (A1 close) | A5 Pipelined (A1 close) | A5 Pipelined (A1 close) | A1 Restoring |
| Worst on every metric | A6 Newton–Raphson | A6 | A6 | A6 | – |

### Final Architecture Selection

**(i) For performance (latency): A3, sequential radix-4.**

- Lowest latency at every width from 16 to 128 bits: 1.3–1.7× faster than restoring.
- Costs only about 2.1–2.5× the restoring divider's logic, and fits easily at 128 bits (1,000 LEs, 4.5 %).
- At 8 bits, restoring is 2 ns faster (26.2 against 28.3 ns) with less than half the logic. A configurable top could therefore select restoring at WIDTH = 8 and radix-4 above that.
- If the requirement is **throughput** (a stream of divisions) rather than the latency of one division, the **A5 pipelined array** is the choice up to 64 bits: one result per clock at 141–249 MHz. Its cost is 30–55× the logic, almost all of it pipeline registers. Its latency per division is never better than restoring's.

**(ii) For logic resources (cost): A1, sequential restoring.**

- Smallest design at every width: 35 → 471 LEs, growing linearly at about 3.7 LEs per bit.
- Highest Fmax at every width.
- Best area × latency at every width, by 1.3–2.3× over the next design.
- Essentially the same throughput per LE as the pipelined array, at a tiny fraction of its absolute size.

**Not recommended on this FPGA:**

- **A2 non-restoring:** larger and slower than restoring at every width (see lesson 1).
- **A4 combinational array:** its delay grows with the square of the width, and it is beaten even by sequential designs at 8 bits.
- **A6 Newton–Raphson:** its iterations are only as fast as the multiplier it uses (see lesson 5).

### Lessons learned

1. **The FPGA's carry chain sets the rules.** A logic element in arithmetic mode adds two bits plus a carry, and the dedicated carry chain costs about 54–64 ps per bit. Any operand selection in front of the adder needs its own LUT level. That is why non-restoring division loses its textbook advantage here. It saves the restore multiplexer, but adds an add/subtract selection in front of the adder plus a final correction step. Restoring's selection comes after the adder, where it packs into the same logic elements.
2. **Fewer cycles beat a faster clock once the width is large.** Radix-4 has the lowest Fmax of the three sequential designs, yet the lowest latency from 16 bits up. Its extra LUT level per cycle (the 3-way comparison and quotient-digit selection) costs a roughly fixed amount. Its halved cycle count saves an amount that grows with width.
3. **Unrolling doesn't reduce latency on an FPGA.** The combinational array carries a borrow through W rows of W-bit subtractors. Its delay grows with the square of the width, T ≈ W·(1.7 + 0.08·W) ns, so a single-cycle array is slower than iterating one row per clock. It also grows with the square of the width in area (exactly 2·W² LEs of array logic), and the 64-bit version would not finish compiling.
4. **Pipelining buys throughput, not latency.** The pipelined array takes the same W + 1 cycles as restoring, with a slightly slower stage. So it can never beat restoring's latency, only its throughput. Its 95 % register share also exhausts the device at 128 bits (49,409 registers).
5. **An algorithm's advantage depends on its building blocks.** Newton–Raphson's logarithmic cycle count (2·log₂W + 4) is real. But each cycle goes through a ripple-adder multiplier whose delay grows with WIDTH (about 3.3 ns per bit), and whose size grows with its square. It needs a fast multiplier (Wallace tree, pipelined, or hard DSP blocks) to compete.
6. **Synthesis settings matter.**
   - `AUTO_SHIFT_REGISTER_RECOGNITION OFF` was needed so that pipeline registers stayed in logic elements instead of being moved into M9K RAM.
   - One-hot state-machine re-encoding (+4 registers in A6) and removal of constant registers (`d2` in A3) explain the differences between the register counts in the code and in the reports.
   - Coding style counts as well: the first non-restoring version (three adders) used 72 LEs at 241.25 MHz. The rewrite with one shared adder used 59 LEs at 282.09 MHz.   
