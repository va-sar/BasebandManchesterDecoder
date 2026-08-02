# Simulation Model

## 1. Purpose

The simulation creates deterministic, synthetic complex I/Q captures for receiver development and repeatable validation. It is designed to exercise timing acquisition, envelope recovery, frame detection, quantization handling, and noise robustness without relying on external captures.

The frame structure is inspired by the publicly available ISO/IEC 18092 / FeliCa 212 kbps specification for testing purposes.

The generator is implemented in:

```text
matlab/generate_synthetic_dataset.m
```

All frame constants are repository-defined test values configured in the source. They should be described as synthetic framing fields rather than as elements of a commercial protocol.

## 2. Generated frame

The generated bitstream consists of:

```text
zero-valued preamble
    ↓
configurable sync field
    ↓
configurable payload / test frame
```

The preamble provides a known acquisition context. The sync field identifies the beginning of the test frame. The payload is fixed or deterministically generated so the receiver can calculate exact bit errors.

The current implementation uses a 48-bit zero preamble. Sync and payload bytes are converted to bits in most-significant-bit-first order.

## 3. Manchester envelope

Each bit is represented by two amplitude levels over one bit period.

For logical zero:

$$
0 \rightarrow [A_H, A_L]
$$

For logical one:

$$
1 \rightarrow [A_L, A_H]
$$

where:

- $A_H$ is the configured high envelope level;
- $A_L$ is the configured low envelope level.

If the sample rate is $F_s$ and the bit rate is $R_b$, the integer samples per bit are:

$$
N_b = \operatorname{round}\left(\frac{F_s}{R_b}\right)
$$

The generator requires an even $N_b$ so both Manchester half-bits contain the same number of samples.

## 4. Leading-sample delay

A random number of samples is inserted before the active preamble:

$$
D \sim \mathcal{U}\{0, D_{\max}\}
$$

The delay is intentionally not restricted to whole bit periods. This forces the receiver to distinguish:

- timing phase within one bit period;
- absolute frame position in the capture.

For example, if $N_b=64$ and $D=250$:

$$
D = 3\cdot64 + 58
$$

so the expected timing phase is approximately 58 samples, while the absolute leading length remains 250 samples.

For a timing-stress dataset, the prefix should be generated independently from the active modulation. A noise-only or baseline-plus-noise prefix is more useful than repeating the active high envelope because it tests false-lock rejection.

## 5. Complex I/Q model

The real-valued envelope $a[n]$ is mapped to complex baseband as:

$$
x[n] = a[n]e^{j(\phi_0 + 2\pi \Delta f n/F_s)} + d
$$

where:

- $\phi_0$ is a random initial phase;
- $\Delta f$ is an optional residual frequency offset;
- $d$ is a complex DC offset.

### Random phase

The initial phase is sampled independently for each frame:

$$
\phi_0 \sim \mathcal{U}[0,2\pi)
$$

This ensures the receiver cannot rely on a fixed I/Q orientation. Magnitude combining should produce the same nominal envelope for any constant phase rotation.

### Complex DC offset

A constant complex offset models baseline leakage:

$$
d = d_I + jd_Q
$$

The magnitude receiver does not eliminate this offset automatically. It therefore provides a controlled test for the running DC-removal stage.

### Frequency offset

The model supports a residual phase rotation through $\Delta f$. In a pure envelope receiver with constant amplitude plateaus, a small frequency offset has limited effect after exact magnitude extraction, but it remains useful when evaluating alternative I/Q processing paths or quantization interactions.

## 6. Complex additive noise

The generator adds circular complex Gaussian noise:

$$
w[n] = w_I[n] + jw_Q[n]
$$

with independent components:

$$
w_I,w_Q \sim \mathcal{N}(0,\sigma^2/2)
$$

The noisy signal is:

$$
y[n]=x[n]+w[n]
$$

For configured generator SNR:

$$
P_n = \frac{P_s}{10^{\mathrm{SNR}_{dB}/10}}
$$

The simulation should define $P_s$ from the active frame region rather than from an arbitrarily long prefix. Otherwise, changing the prefix length or prefix noise can unintentionally change the active-frame SNR.

## 7. Scaling and Q15 quantization

The generated I and Q components are scaled to a controlled fraction of full scale, quantized, and saturated:

$$
q_I[n] = \operatorname{sat}_{16}\left(\operatorname{round}(sI[n]2^{15})\right)
$$

$$
q_Q[n] = \operatorname{sat}_{16}\left(\operatorname{round}(sQ[n]2^{15})\right)
$$

with signed limits:

$$
-32768 \le q[n] \le 32767
$$

This stage models:

- finite ADC or interface precision;
- rounding error;
- hard clipping at signed 16-bit limits;
- file input compatible with a fixed-point embedded implementation.

Per-frame peak normalization is convenient for preventing accidental clipping, but it removes absolute gain variation between frames. A later stress model may instead use one global gain and report clipping statistics.

## 8. Reproducibility

Each frame uses a deterministic random seed derived from its frame index. Re-running the generator with the same configuration produces the same:

- leading delay;
- random phase;
- noise realization;
- Q15 sample file;
- metadata row.

The output metadata should include at least:

```text
frame ID
leading delay in samples
initial phase
configured SNR
frame description
```

Generated sample folders and metadata are build artifacts and should not be committed to the public repository.

## 9. Effects represented by the model

The simulation currently represents:

| Effect | Representation |
|---|---|
| Manchester modulation | two-level half-bit envelope |
| unknown sample alignment | random leading-sample delay |
| unknown I/Q orientation | random complex phase |
| baseline leakage | constant complex DC offset |
| additive channel disturbance | complex Gaussian noise |
| finite precision | signed Q15 rounding |
| hard converter limits | signed 16-bit saturation |
| optional phase drift | residual complex frequency offset |

## 10. Assumptions and boundaries

The generator is deliberately a controlled engineering model. Its main assumptions are:

1. The bit rate and sample rate are constant within a frame.
2. Manchester transitions are ideal before filtering and noise.
3. The channel is memoryless apart from the optional phase drift.
4. Noise is Gaussian and independent between samples.
5. I/Q gain and quadrature errors are not currently modeled.
6. There is no multipath, fading, analog bandwidth limit, AGC transient, oscillator phase noise, or sample-clock drift.
7. The frame structure is known to the receiver and is intended for algorithm validation rather than protocol interoperability.

These omissions are acceptable for isolating receiver logic. They should be added one at a time only when a specific design question requires them.

## 11. Relationship to the validation sweep

The generator and the BER validation script perform different experiments:

- The generator adds noise in complex I/Q before quantization.
- The validation sweep adds controlled scalar noise after magnitude extraction and before DC removal.

The first tests the complete synthetic capture path. The second produces a repeatable envelope-domain receiver stress curve. The validation SNR must therefore not be described as a calibrated RF-channel SNR.
