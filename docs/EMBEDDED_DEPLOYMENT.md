# Embedded Deployment Strategy

## 1. Goal

The MATLAB receiver is a readable offline reference. The embedded objective is a streaming implementation on a Cortex-M4-class MCU or comparable DSP-capable microcontroller while preserving the validated acquisition and decoding behavior.

The target chain is:

```text
ADC or frontend samples
    ↓
DMA ping-pong buffers
    ↓
fixed-point magnitude approximation
    ↓
causal baseline tracker
    ↓
causal FIR or reduced-cost smoother
    ↓
Manchester half-bit accumulators
    ↓
coarse-to-fine acquisition
    ↓
preamble + sync detector
    ↓
frame parser and integrity checks
```

## 2. Throughput constraint

At sample rate $F_s$ and CPU clock $F_{CPU}$, the average cycle budget is:

$$
C_{sample}=\frac{F_{CPU}}{F_s}
$$

For example, at 120 MHz and 13.56 MHz:

$$
C_{sample}\approx8.85\text{ cycles/sample}
$$

That budget is too small for an unoptimized floating-point square root, a 17-tap FIR, and repeated full phase searches on every sample. The design must separate continuous low-cost preprocessing from occasional acquisition work.

## 3. Data movement

Use DMA ping-pong buffers:

```text
DMA fills buffer A while CPU processes buffer B
DMA fills buffer B while CPU processes buffer A
```

The receive path should avoid dynamic allocation and file-oriented processing. Persistent state includes:

```text
I/Q input buffer
magnitude or energy buffer
DC-tracker state
FIR state
half-bit accumulators
acquisition state
bit shift register
frame parser state
```

## 4. Magnitude alternatives

### Exact magnitude

$$
r=\sqrt{I^2+Q^2}
$$

This is the MATLAB reference but is expensive per sample.

### Squared magnitude

$$
r^2=I^2+Q^2
$$

This removes the square root but increases dynamic range and may require 32- or 64-bit intermediate arithmetic.

### Approximate magnitude

A practical approximation is:

$$
r\approx\max(|I|,|Q|)+\frac{1}{4}\min(|I|,|Q|)
$$

which can be implemented with absolute values, comparisons, addition, and a shift.

The embedded version should be validated against the MATLAB reference using identical Q15 vectors.

## 5. Baseline tracking

A sliding sum implements a causal moving average:

$$
S[n]=S[n-1]+x[n]-x[n-M]
$$

$$
\hat d[n]=\frac{S[n]}{M}
$$

For a power-of-two window, division becomes a shift. The window should be long enough to preserve Manchester modulation but short enough to track slow baseline changes.

The startup transient must be defined explicitly. Options include:

- a gradually increasing divisor while the history buffer fills;
- preloading the buffer with the first sample;
- delaying acquisition until the tracker is initialized.

## 6. FIR implementation

The 17-tap reference FIR is suitable for CMSIS-DSP or a hand-optimized multiply-accumulate loop, but its cost must be measured at the target sample rate.

Possible paths:

1. Q15 FIR with a 32- or 64-bit accumulator.
2. Polyphase or decimated processing if the analog/digital bandwidth allows it.
3. A shorter FIR designed against the same validation vectors.
4. A low-cost boxcar or cascaded integrator-comb structure when its passband is acceptable.

The causal group delay must be carried into the timing reference rather than removed by offline sample shifting.

## 7. Manchester accumulation

The embedded receiver does not need to divide by the number of samples in each half-bit. With equal half lengths:

$$
m[i]=\sum H_2-\sum H_1
$$

The sign of $m[i]$ gives the bit decision. Guard samples can be excluded by controlling the accumulator start and stop indices.

Accumulator width must cover the maximum input value and the number of samples per half-bit without overflow.

## 8. Acquisition strategy

A continuous exhaustive search across all phases is expensive. A practical strategy is:

### Stage 1: coarse search

Evaluate phases separated by a configurable step, such as 4 or 8 samples.

### Stage 2: local refinement

Evaluate neighboring phases around the best coarse candidate.

### Stage 3: acquisition confirmation

Require the known preamble and sync sequence, not sync alone. Confirm:

- error limits;
- positive signed sequence margin;
- plausible frame position;
- sufficient following bits.

### Stage 4: tracking

After a frame is acquired, search only a narrow neighborhood around the previous phase or use early/late timing metrics.

The MATLAB result that coarse step 8 can still acquire the frame is useful evidence for this staged approach, but the embedded implementation must be benchmarked across the full synthetic stress set.

## 9. Sync and preamble matching

Decoded bits can be packed into machine words. A short sync comparison can use:

```c
errors = popcount(candidate ^ expected_sync);
```

The preamble can be evaluated through:

- a running count of nonzero decisions;
- accumulated signed decision margin;
- a compact shift-register pattern check.

Candidate ranking should preserve the reference ordering: validity, sequence errors, sync errors, preamble errors, signed margin, then deterministic tie-breakers.

## 10. Fixed-point plan

Suggested initial types:

| Quantity | Candidate type |
|---|---|
| ADC I/Q | `int16_t` |
| approximate magnitude | `uint16_t` or `uint32_t` |
| DC sliding sum | `int32_t` or `int64_t` |
| FIR coefficients | Q15 |
| FIR accumulator | `int32_t` or `int64_t` |
| half-bit sums | `int32_t` |
| decision metrics | `int32_t` |
| decoded bits | packed integer / byte buffer |

Every stage should define:

- numeric range;
- scaling convention;
- saturation behavior;
- accumulator width;
- acceptable difference from the floating-point reference.

## 11. Verification path

A safe migration sequence is:

1. Freeze a deterministic synthetic vector set.
2. Export intermediate MATLAB reference arrays for selected frames.
3. Implement each block in host-side C using the intended fixed-point arithmetic.
4. Compare block outputs and final decisions against MATLAB.
5. Run the complete BER/FER suite with the C receiver.
6. Measure cycle count and memory on the target MCU.
7. Optimize only after numerical equivalence is established.

Useful comparison checkpoints are:

```text
normalized I/Q
magnitude approximation
DC-removed signal
FIR output
half-bit metrics
selected timing phase
estimated frame start
preamble/sync error counts
payload bits
```

## 12. Deployment risks and open work

1. The raw sample rate may exceed the sustainable per-sample budget of the selected MCU.
2. Decimation may be necessary, but it must preserve half-bit timing resolution and acquisition margin.
3. Fixed-point magnitude and FIR approximations may change candidate ranking near threshold.
4. A causal DC tracker has different startup and phase behavior from centered offline processing.
5. Continuous streams require frame re-acquisition, timeout handling, and state reset logic.
6. Sample-clock mismatch requires timing tracking for longer frames.
7. The current MATLAB validation does not provide a measured cycle budget or MCU memory profile.
8. Hardware-in-the-loop validation is still required because the synthetic channel omits analog frontend effects.

The embedded implementation should be presented as a migration strategy until fixed-point equivalence, runtime performance, and hardware tests are complete.
