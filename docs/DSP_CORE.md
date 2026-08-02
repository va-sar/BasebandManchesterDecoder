# DSP Core

## 1. Receiver objective

The DSP core recovers a known synthetic Manchester frame from signed Q15 I/Q samples with unknown phase, arbitrary leading delay, baseline offset, and noise.

The reference processing chain is:

```text
Q15 I/Q samples
    ↓
normalization to floating point
    ↓
magnitude extraction
    ↓
running or global DC removal
    ↓
causal low-pass FIR filtering
    ↓
Manchester timing-phase search
    ↓
half-bit integrate-and-dump metrics
    ↓
preamble-aware sync acquisition
    ↓
payload extraction and error metrics
```

The core implementation is contained in:

```text
matlab/process_single_file.m
```

Shared receiver parameters are defined in:

```text
matlab/dsp_config.m
```

## 2. Input normalization and magnitude extraction

The input file contains two columns of signed Q15 values. They are converted to floating point as:

$$
I[n] = \frac{I_{Q15}[n]}{32768}
$$

$$
Q[n] = \frac{Q_{Q15}[n]}{32768}
$$

The scalar envelope is:

$$
r[n] = \sqrt{I[n]^2 + Q[n]^2}
$$

Magnitude extraction is insensitive to a constant I/Q phase rotation, which is useful for synthetic captures with random initial phase.

### Tradeoff

Magnitude discards phase information. It is suitable for the amplitude-coded signal used in this project, but it cannot exploit coherent phase information or distinguish impairments that only affect phase.

## 3. DC removal

The magnitude contains a substantial positive baseline. Two modes are supported.

### Global mean

$$
y[n] = r[n] - \frac{1}{N}\sum_{k=0}^{N-1}r[k]
$$

This is simple and useful for comparison, but it requires the complete capture.

### Running mean

For a window of $M$ samples:

$$
\hat d[n] = \frac{1}{M}\sum r[k]
$$

$$
y[n] = r[n]-\hat d[n]
$$

The window is configured in bit periods:

$$
M \approx W_{bits}N_b
$$

The running method is the default because it can track slow baseline changes and has a direct streaming implementation.

For offline plots, a centered moving average provides symmetric alignment. A production receiver must use a causal or delayed implementation and account for its latency.

## 4. FIR smoothing

The DC-removed magnitude is filtered by a Hamming-window low-pass FIR:

```matlab
cfg.filterOrder = 16;
cfg.cutoff = 500000;
```

For a filter order of 16, the FIR has 17 taps and a nominal linear-phase group delay of:

$$
D = \frac{16}{2}=8\text{ samples}
$$

The MATLAB implementation uses causal `filter` and compensates this known delay when producing offline-aligned results.

The FIR reduces sample-to-sample noise while preserving the half-bit envelope structure used by the Manchester decision stage.

## 5. Manchester decision metric

Let $N_b$ be the samples per bit and $N_h=N_b/2$ the samples per half-bit. For candidate timing phase $\tau$, bit $i$ begins at:

$$
n_i = \tau + iN_b
$$

A small guard interval is removed around the center transition. The receiver computes:

$$
\mu_1[i] = \operatorname{mean}(\text{first guarded half})
$$

$$
\mu_2[i] = \operatorname{mean}(\text{second guarded half})
$$

and the decision metric:

$$
m[i] = \mu_2[i]-\mu_1[i]
$$

The hard decision is:

$$
\hat b[i] =
\begin{cases}
1,&m[i]\ge0\\
0,&m[i]<0
\end{cases}
$$

Because both halves contain many samples, this is an integrate-and-dump detector rather than a single-sample threshold decision.

## 6. Timing phase versus absolute frame position

The receiver searches phase only within one bit period:

$$
\tau \in \{0,\Delta\tau,2\Delta\tau,\ldots,N_b-1\}
$$

where:

```matlab
cfg.timingSearchStep = Δτ;
```

The returned `timing_offset` is therefore a modulo-$N_b$ phase. It is not the complete number of samples before the frame.

If the known preamble begins at decoded bit index $p_0$, the absolute leading-sample estimate is reconstructed as:

$$
D_{est} = \tau + (p_0-1)N_b
$$

The implementation reports this separately as `estimated_leading_samples`.

A coarse search step quantizes the selected phase. For example, step 8 evaluates only phases 0, 8, 16, and so on. Preamble-aware ranking can still recover the correct frame even when the exact phase is not tested, but step 1 is preferred for detailed timing analysis.

![Filtered magnitude, timing boundaries, and detected frame regions](../figures/signal_0001_bit_boundaries.png)

## 7. Preamble-aware acquisition

Searching only for a short sync pattern can lock to a random match in a long noise prefix. The robust acquisition logic evaluates the complete known acquisition sequence:

```text
known zero preamble + configured sync field
```

For each phase and candidate sync position, it evaluates:

- preamble bit errors;
- sync bit errors;
- signed Manchester evidence over the full preamble-plus-sync sequence;
- payload availability after the candidate;
- estimated leading-sample position.

A candidate is accepted only if it satisfies the configured limits and contains enough decoded bits for the payload comparison.

### Signed sequence evidence

For expected bit $b_k$, define expected metric sign:

$$
s_k = 2b_k-1
$$

The signed evidence is:

$$
e_k = s_km_k
$$

A correct, confident bit produces positive evidence. The mean sequence margin is:

$$
M_{seq}=\frac{1}{L}\sum_{k=0}^{L-1}e_k
$$

This is more informative than ranking candidates only by the absolute magnitude of sync metrics, because noise can produce large absolute values with incorrect polarity.

## 8. Candidate ranking

The receiver prioritizes:

1. candidates that pass all acquisition checks;
2. fewer total preamble-plus-sync errors;
3. fewer sync errors;
4. fewer preamble errors;
5. larger signed sequence margin;
6. larger sync decision margin;
7. deterministic position and phase tie-breakers.

This ranking separates frame credibility from raw signal amplitude and avoids selecting an early false sync simply because it has a large noise excursion.

## 9. Frame extraction

After acquisition, payload bits begin immediately after the configured sync field. The recovered payload is compared with the known synthetic reference.

The output contains:

```text
status
failure_reason
timing_offset
estimated_leading_samples
preamble_errors
sync_errors
sequence_signed_margin
payload_errors
payload_ber
frame_error
```

The decoded frame view is generated by `visualize_single_file.m`.

![Decoded preamble, sync, payload, and payload-error markers](../figures/signal_0001_decoded_bits.png)

## 10. Design decisions

| Block | Reference choice | Reason |
|---|---|---|
| I/Q reduction | exact magnitude | phase-independent envelope extraction |
| baseline removal | running mean | local drift tracking and streaming path |
| smoothing | short FIR | stable, deterministic delay, fixed-point friendly |
| bit detector | half-bit sums/means | processing gain from oversampling |
| timing acquisition | phase search | removes dependence on file alignment |
| frame acquisition | preamble + sync | rejects false sync in prefix noise |
| ranking | signed sequence margin | rewards correct polarity and confidence |

## 11. Receiver limitations and engineering risks

These limits belong to the receiver design and should be interpreted together with the validation results.

1. **Known-rate assumption.** The bit rate is configured rather than estimated online. Sample-clock error and long-frame timing drift are not tracked.
2. **Magnitude-only processing.** Phase information is discarded, so the design is not a coherent demodulator.
3. **Known frame template.** Acquisition uses a known preamble and sync pattern. It is not a blind frame detector.
4. **Finite timing grid.** A coarse search step can reduce the decision margin even when acquisition still succeeds.
5. **Offline alignment support.** The plotting path compensates known FIR delay. A real-time implementation must carry explicit pipeline latency.
6. **Running-mean edge behavior.** Centered offline windows and causal embedded windows are not identical near the start of a capture.
7. **Short reference payload.** A small fixed payload is useful for debugging but provides limited BER observations per frame.
8. **No clock recovery loop.** The implementation performs acquisition per capture rather than continuous timing tracking.

These are deliberate scope boundaries, not hidden assumptions. The embedded strategy document describes the next implementation steps.
