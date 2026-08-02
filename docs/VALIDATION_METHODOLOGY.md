# Validation Methodology

## 1. Objective

The validation workflow measures how the complete receiver behaves as controlled disturbance increases. It evaluates both bit-level accuracy and complete-frame usability.

The batch implementation is:

```text
matlab/validate_ber_batch.m
```

For each generated capture and each configured validation SNR, the script performs multiple independent noise trials and calls:

```text
matlab/process_single_file.m
```

## 2. Two distinct noise experiments

The repository contains two related but different noise models.

### Synthetic-capture noise

`generate_synthetic_dataset.m` adds circular complex Gaussian noise to I/Q before Q15 quantization. This exercises:

```text
complex noise → quantization → magnitude → receiver
```

### Validation-sweep noise

`process_single_file.m` adds scalar Gaussian noise after magnitude extraction and before DC removal and FIR filtering:

```text
stored Q15 I/Q
    ↓
magnitude
    ↓
additional validation noise
    ↓
DC removal and FIR
    ↓
acquisition and decode
```

This second experiment is intentionally an envelope-domain receiver stress test. Its SNR value is a controlled experimental axis and must not be interpreted as a calibrated RF link-budget SNR.

## 3. Dataset and trial structure

The configured batch range is:

```matlab
cfg.startSignal = 1;
cfg.endSignal = 100;
```

The default SNR sweep is:

```matlab
cfg.snrDbValues = -20:2:30;
```

The number of independent noise trials per capture and SNR point is:

```matlab
cfg.berTrials = 5;
```

For each capture, the script first performs a clean decode. It then repeats the complete preprocessing, timing search, frame acquisition, and payload comparison for every noisy trial.

## 4. Validation noise power

For magnitude sequence $r[n]$, AC power is estimated as:

$$
P_s = \frac{1}{N}\sum_{n=0}^{N-1}(r[n]-\bar r)^2
$$

For target validation SNR:

$$
P_n = \frac{P_s}{10^{\mathrm{SNR}_{dB}/10}}
$$

The noisy magnitude is:

$$
r_v[n]=r[n]+\sqrt{P_n}w[n]
$$

where:

$$
w[n]\sim\mathcal{N}(0,1)
$$

When a long random prefix is present, signal power should be estimated from the active frame region rather than the complete capture. This prevents prefix duration or prefix noise from redefining the intended active-frame stress level.

## 5. Receiver execution per trial

Every trial executes the full receiver chain:

1. magnitude-domain noise injection;
2. running or global DC removal;
3. causal FIR smoothing;
4. timing-phase search;
5. Manchester hard decisions;
6. preamble and sync evaluation;
7. payload extraction;
8. payload BER and frame-error classification.

The receiver is not given the generated leading delay. Acquisition must recover the phase and frame location from the waveform.

![Magnitude-domain stress examples before and after filtering](../figures/signal_0001_noisy_magnitude_examples.png)

## 6. Payload BER

For one successful payload comparison:

$$
\mathrm{BER}_i = \frac{e_i}{N_{payload}}
$$

where $e_i$ is the number of wrong payload bits.

The preferred aggregate BER at one SNR point is count-based:

$$
\mathrm{BER}_{agg} =
\frac{\sum_i e_i}{\sum_i N_i}
$$

This is preferable to averaging per-trial percentages when trials can contain different numbers of compared bits.

A failed acquisition is treated as a failed frame. The implementation may also assign a full-payload error count to failed trials for a conservative aggregate, so the exact CSV column definitions should remain synchronized with the code.

## 7. Frame-error rate

A frame is counted as erroneous if any of the following occurs:

- no valid acquisition candidate is found;
- the preamble or sync exceeds the configured error limit;
- insufficient bits remain after sync;
- the payload contains one or more wrong bits;
- a tolerated sync error is present in an otherwise decodable frame.

Frame-error rate is:

$$
\mathrm{FER}=
\frac{N_{failed\ frames}}{N_{total\ trials}}
$$

BER and FER answer different questions:

- BER measures individual payload-bit quality;
- FER measures whether the complete recovered frame is usable.

## 8. Acquisition metrics

The batch output also records acquisition behavior, including:

```text
success count
sync-not-found count
insufficient-data count
no-decoded-bits count
timing phase statistics
estimated leading-sample statistics
preamble-error statistics
sync-error statistics
sequence-margin statistics
```

These fields are important when the BER curve alone hides the failure mode. For example, high FER at low SNR may result primarily from acquisition failure rather than from payload decisions after correct acquisition.

## 9. Zero-error results

A measured zero cannot be plotted directly on a logarithmic BER axis.

If zero errors are observed over $N$ compared bits, the display point is placed at:

$$
\frac{1}{N}
$$

The approximate 95% upper bound from the rule of three is:

$$
\frac{3}{N}
$$

A high-SNR result must therefore be reported as:

```text
0 observed errors over N compared bits
```

rather than as proof that the true BER is zero.

## 10. BER and FER plot

The batch script exports a log-scale figure containing:

- aggregate payload BER;
- frame-error rate;
- the approximate 95% zero-error upper bound;
- markers for SNR points with zero observed payload errors.

![Aggregate payload BER and frame-error rate](../figures/ber_vs_snr_all_files_matlab.png)

A typical receiver curve should transition through three regions:

1. **Acquisition-limited region:** preamble and sync detection fail frequently.
2. **Decision-limited region:** acquisition succeeds, but payload errors remain.
3. **Observation-limited region:** no payload errors are observed within the finite experiment.

The documentation should describe the measured data rather than claiming a universal SNR threshold.

## 11. Generated outputs

The main output directory is:

```text
matlab/ber_batch_results_matlab/
```

Files:

```text
ber_vs_snr_all_files_matlab.png
ber_by_file_and_snr.csv
ber_summary_by_file.csv
ber_summary_by_snr_all_files.csv
skipped_files.csv
```

`ber_summary_by_snr_all_files.csv` is the primary source for aggregate plots and reported totals.

## 12. Validation checks

Before publishing results, verify:

1. all clean synthetic captures acquire successfully or any failures are explained;
2. recovered `estimated_leading_samples` agrees with generator metadata within the expected phase/filter tolerance;
3. high-SNR payload bytes match the synthetic reference;
4. aggregate error counts in CSV files match the plotted points;
5. zero-error markers use the correct total compared-bit count;
6. skipped files are empty or documented;
7. figures are regenerated after any change to the receiver or configuration.

## 13. Interpretation limits

1. The validation sweep injects noise after magnitude extraction, not into complex I/Q.
2. The sweep is layered on top of captures that may already contain generator noise and quantization error.
3. The SNR axis is therefore a repeatable stress parameter, not a direct physical channel measurement.
4. A fixed short payload limits the number of BER observations per frame.
5. The finite dataset limits claims at high SNR.
6. The synthetic channel does not include fading, multipath, analog filtering, AGC behavior, sample-clock drift, or phase noise.
7. Results apply to the configured frame model, rates, filter, and acquisition thresholds.

These limits should be stated alongside the results rather than separated into a standalone limitations document.
