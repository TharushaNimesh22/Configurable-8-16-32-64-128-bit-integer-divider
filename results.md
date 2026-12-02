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
