# Synthetic Manchester I/Q Receiver

A MATLAB reference implementation for generating synthetic complex I/Q captures, acquiring Manchester timing, detecting a configurable frame header, decoding a known payload, and measuring receiver robustness with BER and frame-error statistics.

This repository is an independent, educational reference implementation for digital signal processing. It is not affiliated with, endorsed by, or connected to Sony Corporation, NXP, or any other trademark holder. All frame values are synthetic test constants.

![Manchester acquisition with detected frame regions](figures/signal_0001_bit_boundaries.png)

## What this project demonstrates

The repository covers the complete path from a controlled signal model to an embedded-oriented receiver design:

- deterministic generation of Manchester-coded complex I/Q samples;
- random leading delay and unknown I/Q phase;
- complex DC offset, additive noise, Q15 quantization, and saturation;
- magnitude-based envelope extraction;
- local DC removal and causal FIR smoothing;
- Manchester half-bit integrate-and-dump decisions;
- timing-phase search over one bit period;
- preamble-aware frame acquisition and sync matching;
- payload BER, frame-error rate, and zero-error confidence reporting;
- an implementation path toward a Cortex-M4-class target.

The frame values are repository-defined test constants. They are not intended to model or identify a commercial protocol.

## Repository structure

```text
synthetic-manchester-receiver/
├── README.md
├── matlab/
│   ├── generate_synthetic_dataset.m
│   ├── dsp_config.m
│   ├── process_single_file.m
│   ├── visualize_single_file.m
│   └── validate_ber_batch.m
├── docs/
│   ├── SIMULATION_MODEL.md
│   ├── DSP_CORE.md
│   ├── VALIDATION_METHODOLOGY.md
│   └── EMBEDDED_DEPLOYMENT.md
├── data/
│   └── generated/                
├── figures/                   
└── .gitignore
```

The documentation is intentionally compact:

- [`docs/SIMULATION_MODEL.md`](docs/SIMULATION_MODEL.md) defines the synthetic signal, channel effects, quantization model, and assumptions.
- [`docs/DSP_CORE.md`](docs/DSP_CORE.md) explains the receiver algorithm, acquisition logic, engineering tradeoffs, and receiver limitations.
- [`docs/VALIDATION_METHODOLOGY.md`](docs/VALIDATION_METHODOLOGY.md) defines the BER/FER experiments, statistics, plots, and interpretation limits.
- [`docs/EMBEDDED_DEPLOYMENT.md`](docs/EMBEDDED_DEPLOYMENT.md) maps the MATLAB reference chain to a streaming fixed-point implementation.

## Processing flow

```text
Synthetic frame definition
        ↓
Manchester envelope generation
        ↓
Complex I/Q channel model
        ↓
Q15 quantization and file export
        ↓
Magnitude extraction
        ↓
DC removal and FIR smoothing
        ↓
Timing-phase search
        ↓
Preamble + sync acquisition
        ↓
Payload extraction
        ↓
BER / FER aggregation and plots
```

The main implementation flow is:

1. `generate_synthetic_dataset.m` creates deterministic test captures and metadata.
2. `visualize_single_file.m` inspects one selected capture and exports diagnostic figures.
3. `validate_ber_batch.m` calls `process_single_file.m` over the configured dataset and SNR sweep.
4. Selected generated plots are copied into `figures/` for use by this README and the documents.

## Requirements

- MATLAB with `readmatrix`, `writematrix`, `writetable`, `movmean`, and tiled plotting support.
- Signal Processing Toolbox for `fir1`.

The receiver uses causal FIR filtering followed by explicit group-delay compensation for offline alignment. It does not depend on `filtfilt`.

## Quick start

### 1. Configure the project

Open `matlab/dsp_config.m` and verify:

```matlab
cfg.baseFolder = '../data/generated/';
cfg.startSignal = 1;
cfg.endSignal = 100;
cfg.signalId = '0001';
```

The receiver parameters, frame constants, timing-search step, validation SNR values, and output folders are centralized in this file.

### 2. Generate synthetic captures

From MATLAB, run:

```matlab
generate_synthetic_dataset
```

Expected output:

```text
data/generated/
├── 0001/
│   ├── input_data.txt
│   └── reference.txt
├── 0002/
│   ├── input_data.txt
│   └── reference.txt
├── ...
├── generator_metadata.csv
└── generator_metadata.mat
```

Each `input_data.txt` contains two columns of signed Q15 I/Q samples. The metadata records the deterministic seed-dependent delay, phase, and frame description for each generated capture.

### 3. Inspect one frame

Run:

```matlab
visualize_single_file
```

The script prints the acquisition result and generates:

```text
matlab/diagnostic_plots_matlab/
├── signal_0001_bit_boundaries.png
├── signal_0001_decoded_bits.png
└── signal_0001_noisy_magnitude_examples.png
```

The plots show:

- the filtered magnitude with timing boundaries and frame regions;
- the recovered preamble, sync, and payload bits;
- receiver input examples under additional validation noise.

### 4. Run BER/FER validation

Run:

```matlab
validate_ber_batch
```

Expected outputs:

```text
matlab/ber_batch_results_matlab/
├── ber_vs_snr_all_files_matlab.png
├── ber_by_file_and_snr.csv
├── ber_summary_by_file.csv
├── ber_summary_by_snr_all_files.csv
└── skipped_files.csv
```

The main numeric output is `ber_summary_by_snr_all_files.csv`. It contains aggregate payload BER, frame-error rate, acquisition success rate, total compared bits, and zero-error observation limits for every SNR point.

![BER and frame-error rate versus validation SNR](figures/ber_vs_snr_all_files_matlab.png)
