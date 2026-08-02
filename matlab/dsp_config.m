function cfg = dsp_config(mode)
%DSP_CONFIG Shared configuration for validation and visualization.
%
% Usage:
%   cfg = dsp_config('batch');
%   cfg = dsp_config('visual');
%
% timing_offset is always a phase inside one bit period. It is not the
% absolute number of leading samples. The receiver also reports
% estimated_leading_samples, reconstructed from phase + sync position +
% known preamble length.

    if nargin < 1
        mode = 'batch';
    end

    cfg = struct();

    % ------------------------------------------------------------
    % Data location
    % ------------------------------------------------------------
    cfg.baseFolder = '../data/generated/';
    cfg.inputFilename = 'input_data.txt';

    % Used by validate_ber_batch.m
    cfg.startSignal = 1;
    cfg.endSignal = 100;

    % Used by visualize_single_file.m
    cfg.signalId = '0001';

    % ------------------------------------------------------------
    % Signal parameters
    % ------------------------------------------------------------
    cfg.samplingRate = 13.56e6;
    cfg.bitRate = 211875;

    % ------------------------------------------------------------
    % Magnitude processing
    % ------------------------------------------------------------
    cfg.filterOrder = 16;
    cfg.cutoff = 500000;

    % 'global'  -> subtract full-capture mean
    % 'running' -> subtract a moving baseline
    cfg.dcRemovalMode = 'running';

    % 'centered' is best for offline validation and diagnostic plots.
    % 'causal' is closer to a streaming embedded implementation.
    cfg.dcRunningAlignment = 'centered';
    cfg.dcAverageWindowBits = 8;

    % ------------------------------------------------------------
    % Frame definition
    % ------------------------------------------------------------
    cfg.syncHex = 'B2 4D';
    cfg.expectedPayloadHex = '03 AB CD 90 35';

    % Six zero bytes before sync.
    cfg.preambleBitCount = 48;

    % Keep true only if the recovered bit polarity is inverted.
    cfg.invertBits = false;

    % ------------------------------------------------------------
    % Robust timing / frame acquisition
    % ------------------------------------------------------------
    cfg.timingSearchStep = 8;

    % Sync and preamble acceptance thresholds.
    cfg.maxSyncBitErrors = 1;
    cfg.maxPreambleBitErrors = 8;

    % Reject candidates whose signed Manchester evidence contradicts the
    % expected preamble + sync sequence. Zero is a conservative default.
    cfg.minSequenceSignedMargin = 0.0;

    % Optional absolute leading-prefix limit. Use Inf if arbitrary prefix
    % lengths are allowed. A finite value reduces false candidates.
    cfg.maxLeadingSamples = Inf;

    % Ignore samples close to the Manchester middle transition.
    cfg.manchesterGuardFraction = 0.10;

    % ------------------------------------------------------------
    % BER/SNR validation settings
    % ------------------------------------------------------------
    cfg.snrDbValues = -20:2:30;
    cfg.berTrials = 5;

    % 'ac' uses variance around the mean; 'total' includes DC.
    cfg.noisePowerMode = 'ac';

    % 'frame' estimates added-noise power from the detected active frame,
    % so a long noisy prefix does not redefine the requested SNR.
    % 'all' uses the complete capture, matching the old behavior.
    cfg.noisePowerRegionMode = 'frame';

    cfg.clipNegativeMagnitude = false;
    cfg.randomSeed = 1234;

    % ------------------------------------------------------------
    % Visualization settings
    % ------------------------------------------------------------
    cfg.exampleSnrDb = [-12, -6, 0, 10];
    cfg.visualRandomSeed = 2025;

    cfg.startSample = 1;
    cfg.samplesToPlot = 7000;

    cfg.figureSmallPosition = [100 100 950 420];
    cfg.figureGridPosition = [100 100 1000 620];
    cfg.figureBerPosition = [100 100 950 520];

    % ------------------------------------------------------------
    % Output folders
    % ------------------------------------------------------------
    cfg.batchOutputFolder = 'ber_batch_results_matlab';
    cfg.visualOutputFolder = 'diagnostic_plots_matlab';

    switch lower(mode)
        case 'batch'
            cfg.outputFolder = cfg.batchOutputFolder;
            cfg.randomSeed = 1234;

        case 'visual'
            cfg.outputFolder = cfg.visualOutputFolder;
            cfg.randomSeed = cfg.visualRandomSeed;

        otherwise
            error('Unknown config mode "%s". Use "batch" or "visual".', mode);
    end
end