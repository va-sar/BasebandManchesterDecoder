function [cleanResult, rowsBySnr] = process_single_file(inputFile, cfg)
%PROCESS_SINGLE_FILE Robust Manchester acquisition and BER/SNR processing.
%
% Processing chain:
%   I/Q -> magnitude -> DC removal -> FIR smoothing
%   -> exhaustive timing-phase search
%   -> preamble-aware sync acquisition
%   -> payload BER / frame-error measurement
%
% Important output definitions:
%   timing_offset             phase in [0, samplesPerBit - 1]
%   estimated_leading_samples estimated absolute prefix length

    validate_config(cfg);

    [I, Q] = read_iq_data(inputFile);
    rawMagnitude = combine_iq(I, Q);

    cleanSmoothed = smooth_magnitude(rawMagnitude, cfg);
    cleanResult = calculate_payload_errors_after_acquisition(cleanSmoothed, cfg);
    cleanResult.num_samples = length(rawMagnitude);

    noiseReferenceIndices = choose_noise_reference_indices( ...
        rawMagnitude, cleanResult, cfg);

    rowsBySnr = [];

    for snrIndex = 1:length(cfg.snrDbValues)
        snrDb = cfg.snrDbValues(snrIndex);

        trialPayloadBers = ones(cfg.berTrials, 1);
        trialPayloadErrors = zeros(cfg.berTrials, 1);
        trialPayloadBits = zeros(cfg.berTrials, 1);
        trialFrameErrors = ones(cfg.berTrials, 1);

        trialStatuses = cell(cfg.berTrials, 1);
        trialTimingOffsets = nan(cfg.berTrials, 1);
        trialLeadingSamples = nan(cfg.berTrials, 1);
        trialSyncErrors = nan(cfg.berTrials, 1);
        trialPreambleErrors = nan(cfg.berTrials, 1);
        trialSyncScores = nan(cfg.berTrials, 1);
        trialSyncMargins = nan(cfg.berTrials, 1);
        trialSequenceMargins = nan(cfg.berTrials, 1);

        for trialIndex = 1:cfg.berTrials
            noisyRawMagnitude = add_noise_to_magnitude( ...
                rawMagnitude, ...
                snrDb, ...
                cfg.noisePowerMode, ...
                cfg.clipNegativeMagnitude, ...
                noiseReferenceIndices ...
            );

            noisySmoothed = smooth_magnitude(noisyRawMagnitude, cfg);
            result = calculate_payload_errors_after_acquisition(noisySmoothed, cfg);

            trialPayloadBers(trialIndex) = result.payload_ber;
            trialPayloadErrors(trialIndex) = result.payload_errors;
            trialPayloadBits(trialIndex) = result.payload_total_bits;
            trialFrameErrors(trialIndex) = result.frame_error;

            trialStatuses{trialIndex} = result.status;
            trialSyncErrors(trialIndex) = valid_or_nan(result.sync_errors);
            trialPreambleErrors(trialIndex) = valid_or_nan(result.preamble_errors);
            trialSyncScores(trialIndex) = valid_or_nan(result.sync_score);
            trialSyncMargins(trialIndex) = valid_or_nan(result.sync_margin_mean);
            trialSequenceMargins(trialIndex) = ...
                valid_or_nan(result.sequence_signed_margin);

            % Phase and absolute-delay statistics are meaningful only for
            % accepted frame acquisitions.
            if strcmp(result.status, 'success')
                trialTimingOffsets(trialIndex) = ...
                    valid_or_nan(result.timing_offset);

                trialLeadingSamples(trialIndex) = ...
                    valid_or_nan(result.estimated_leading_samples);
            end
        end

        successCount = sum(strcmp(trialStatuses, 'success'));
        syncNotFoundCount = sum(strcmp(trialStatuses, 'sync_not_found'));
        insufficientDataCount = sum(strcmp(trialStatuses, 'insufficient_data'));
        noDecodedBitsCount = sum(strcmp(trialStatuses, 'no_decoded_bits'));

        totalPayloadErrors = sum(trialPayloadErrors);
        totalPayloadBits = sum(trialPayloadBits);

        if totalPayloadBits > 0
            aggregatePayloadBer = totalPayloadErrors / totalPayloadBits;
        else
            aggregatePayloadBer = 1.0;
        end

        frameErrorCount = sum(trialFrameErrors);

        if cfg.berTrials > 0
            frameErrorRate = frameErrorCount / cfg.berTrials;
        else
            frameErrorRate = 1.0;
        end

        row = struct();
        row.snr_db = double(snrDb);

        row.payload_ber_mean = mean(trialPayloadBers);
        row.payload_ber_std = std(trialPayloadBers);
        row.payload_ber_min = min(trialPayloadBers);
        row.payload_ber_max = max(trialPayloadBers);

        row.aggregate_payload_ber = aggregatePayloadBer;
        row.total_payload_errors = totalPayloadErrors;
        row.total_payload_bits = totalPayloadBits;

        row.frame_error_count = frameErrorCount;
        row.frame_error_rate = frameErrorRate;

        row.success_count = successCount;
        row.sync_not_found_count = syncNotFoundCount;
        row.insufficient_data_count = insufficientDataCount;
        row.no_decoded_bits_count = noDecodedBitsCount;
        row.trials = cfg.berTrials;

        row.timing_offset_mean = finite_mean(trialTimingOffsets);
        row.timing_offset_median = finite_median(trialTimingOffsets);
        row.timing_offset_min = finite_min(trialTimingOffsets);
        row.timing_offset_max = finite_max(trialTimingOffsets);

        row.estimated_leading_samples_mean = ...
            finite_mean(trialLeadingSamples);

        row.estimated_leading_samples_median = ...
            finite_median(trialLeadingSamples);

        row.estimated_leading_samples_min = ...
            finite_min(trialLeadingSamples);

        row.estimated_leading_samples_max = ...
            finite_max(trialLeadingSamples);

        row.sync_errors_mean = finite_mean(trialSyncErrors);
        row.sync_errors_max = finite_max(trialSyncErrors);
        row.preamble_errors_mean = finite_mean(trialPreambleErrors);
        row.preamble_errors_max = finite_max(trialPreambleErrors);
        row.sync_score_mean = finite_mean(trialSyncScores);
        row.sync_margin_mean = finite_mean(trialSyncMargins);
        row.sequence_signed_margin_mean = ...
            finite_mean(trialSequenceMargins);

        if isempty(rowsBySnr)
            rowsBySnr = row;
        else
            rowsBySnr(end + 1) = row; %#ok<AGROW>
        end
    end
end


% ============================================================
% Configuration validation
% ============================================================

function validate_config(cfg)
    requiredFields = { ...
        'samplingRate', 'bitRate', 'filterOrder', 'cutoff', ...
        'dcRemovalMode', 'dcAverageWindowBits', ...
        'syncHex', 'expectedPayloadHex', 'invertBits', ...
        'timingSearchStep', 'maxSyncBitErrors', ...
        'preambleBitCount', 'maxPreambleBitErrors', ...
        'manchesterGuardFraction', 'snrDbValues', 'berTrials', ...
        'noisePowerMode', 'clipNegativeMagnitude' ...
    };

    for index = 1:length(requiredFields)
        if ~isfield(cfg, requiredFields{index})
            error('Missing cfg.%s', requiredFields{index});
        end
    end

    samplesPerBit = round(cfg.samplingRate / cfg.bitRate);

    if samplesPerBit <= 1
        error('Invalid samplesPerBit = %d.', samplesPerBit);
    end

    if cfg.timingSearchStep < 1 || ...
            cfg.timingSearchStep > samplesPerBit
        error('cfg.timingSearchStep must be in [1, samplesPerBit].');
    end

    if cfg.preambleBitCount < 1
        error('cfg.preambleBitCount must be positive.');
    end
end


% ============================================================
% Basic input and preprocessing
% ============================================================

function [I, Q] = read_iq_data(filename)
    data = readmatrix(filename);

    if size(data, 2) < 2
        error('Input file must contain at least two columns: I, Q');
    end

    I = double(data(:, 1));
    Q = double(data(:, 2));

    % Automatically normalize integer Q15-style input.
    % Floating-point input around [-1, 1] is left unchanged.
    peak = max([abs(I(:)); abs(Q(:))]);

    if peak > 2.0
        I = I / 32768.0;
        Q = Q / 32768.0;
    end
end


function rawMagnitude = combine_iq(I, Q)
    rawMagnitude = hypot(I, Q);
end


function smoothedMagnitude = smooth_magnitude(magnitude, cfg)
    magnitude = double(magnitude(:));

    dcRemoved = remove_dc_component(magnitude, cfg);

    nyquist = cfg.samplingRate / 2.0;
    normalizedCutoff = cfg.cutoff / nyquist;

    if normalizedCutoff <= 0 || normalizedCutoff >= 1
        error( ...
            'Normalized cutoff must be between 0 and 1. Got %.6f', ...
            normalizedCutoff ...
        );
    end

    coefficients = fir1( ...
        cfg.filterOrder, ...
        normalizedCutoff, ...
        'low', ...
        hamming(cfg.filterOrder + 1), ...
        'scale' ...
    );

    rawFiltered = filter(coefficients, 1, dcRemoved);
    groupDelay = round(cfg.filterOrder / 2);

    if groupDelay <= 0
        smoothedMagnitude = rawFiltered;
        return;
    end

    if length(rawFiltered) <= groupDelay
        smoothedMagnitude = rawFiltered;
        return;
    end

    % Offline group-delay compensation.
    smoothedMagnitude = zeros(size(rawFiltered));

    smoothedMagnitude(1:(end - groupDelay)) = ...
        rawFiltered((groupDelay + 1):end);

    smoothedMagnitude((end - groupDelay + 1):end) = ...
        rawFiltered(end);
end


function y = remove_dc_component(x, cfg)
    x = double(x(:));

    switch lower(cfg.dcRemovalMode)
        case 'global'
            y = x - mean(x);

        case 'running'
            samplesPerBit = round(cfg.samplingRate / cfg.bitRate);

            windowSamples = max( ...
                1, ...
                round(cfg.dcAverageWindowBits * samplesPerBit) ...
            );

            if isfield(cfg, 'dcRunningAlignment')
                alignment = lower(cfg.dcRunningAlignment);
            else
                alignment = 'centered';
            end

            switch alignment
                case 'centered'
                    if mod(windowSamples, 2) == 0
                        windowSamples = windowSamples + 1;
                    end

                    dcEstimate = movmean( ...
                        x, ...
                        windowSamples, ...
                        'Endpoints', ...
                        'shrink' ...
                    );

                case 'causal'
                    dcEstimate = movmean( ...
                        x, ...
                        [windowSamples - 1, 0], ...
                        'Endpoints', ...
                        'shrink' ...
                    );

                otherwise
                    error( ...
                        'cfg.dcRunningAlignment must be centered or causal.' ...
                    );
            end

            y = x - dcEstimate;

        otherwise
            error('cfg.dcRemovalMode must be global or running.');
    end
end


function indices = choose_noise_reference_indices( ...
    magnitude, cleanResult, cfg)

    n = length(magnitude);
    indices = 1:n;

    if ~isfield(cfg, 'noisePowerRegionMode')
        return;
    end

    switch lower(cfg.noisePowerRegionMode)
        case 'all'
            return;

        case 'frame'
            if strcmp(cleanResult.status, 'success') && ...
                    cleanResult.preamble_start_sample >= 1 && ...
                    cleanResult.preamble_start_sample <= n

                indices = cleanResult.preamble_start_sample:n;
            end

        otherwise
            error('cfg.noisePowerRegionMode must be all or frame.');
    end
end


function noisyMagnitude = add_noise_to_magnitude( ...
    magnitude, ...
    snrDb, ...
    powerMode, ...
    clipNegative, ...
    referenceIndices)

    magnitude = double(magnitude(:));

    if nargin < 5 || isempty(referenceIndices)
        referenceIndices = 1:length(magnitude);
    end

    referenceIndices = referenceIndices( ...
        referenceIndices >= 1 & ...
        referenceIndices <= length(magnitude) ...
    );

    if isempty(referenceIndices)
        referenceIndices = 1:length(magnitude);
    end

    reference = magnitude(referenceIndices);

    switch lower(powerMode)
        case 'ac'
            signalForPower = reference - mean(reference);

        case 'total'
            signalForPower = reference;

        otherwise
            error('powerMode must be either ac or total.');
    end

    signalPower = mean(signalForPower .^ 2);

    if ~isfinite(signalPower) || signalPower <= 0
        error('Signal power is zero, negative, or non-finite.');
    end

    noisePower = signalPower / (10.0 ^ (snrDb / 10.0));
    noise = sqrt(noisePower) * randn(size(magnitude));

    noisyMagnitude = magnitude + noise;

    if clipNegative
        noisyMagnitude = max(noisyMagnitude, 0.0);
    end
end


% ============================================================
% Manchester decoding and robust acquisition
% ============================================================

function [bits, metrics, timingMetrics] = ...
    decode_manchester_with_timing_offset( ...
        signal, ...
        samplesPerBit, ...
        timingOffset, ...
        guardFraction)

    signal = double(signal(:));

    halfBit = floor(samplesPerBit / 2);
    guard = round(halfBit * guardFraction);
    guard = max(0, min(guard, floor(halfBit / 3)));

    nBits = floor((length(signal) - timingOffset) / samplesPerBit);
    nBits = max(0, nBits);

    bits = zeros(1, nBits);
    metrics = zeros(1, nBits);
    timingMetrics = zeros(1, nBits);

    outCount = 0;

    for bitIndex = 0:(nBits - 1)
        startIdx = 1 + timingOffset + bitIndex * samplesPerBit;
        midIdx = startIdx + halfBit;
        endIdx = startIdx + samplesPerBit - 1;

        if endIdx > length(signal)
            break;
        end

        firstStart = startIdx + guard;
        firstEnd = midIdx - 1 - guard;

        secondStart = midIdx + guard;
        secondEnd = endIdx - guard;

        if firstEnd < firstStart
            firstStart = startIdx;
            firstEnd = midIdx - 1;
        end

        if secondEnd < secondStart
            secondStart = midIdx;
            secondEnd = endIdx;
        end

        firstHalf = signal(firstStart:firstEnd);
        secondHalf = signal(secondStart:secondEnd);

        if isempty(firstHalf) || isempty(secondHalf)
            continue;
        end

        % Guarded metric for robust hard decisions.
        metric = mean(secondHalf) - mean(firstHalf);

        % Unguarded metric for phase ranking. Using the guarded metric for
        % timing creates a flat plateau and can bias the phase by the guard
        % length.
        timingMetric = mean(signal(midIdx:endIdx)) - ...
            mean(signal(startIdx:(midIdx - 1)));

        outCount = outCount + 1;

        metrics(outCount) = metric;
        timingMetrics(outCount) = timingMetric;
        bits(outCount) = double(metric >= 0);
    end

    bits = bits(1:outCount);
    metrics = metrics(1:outCount);
    timingMetrics = timingMetrics(1:outCount);
end


function acquisition = acquire_manchester_frame(smoothedSignal, cfg)
    signal = double(smoothedSignal(:));

    samplesPerBit = round(cfg.samplingRate / cfg.bitRate);

    syncBits = hex_to_bits(cfg.syncHex);
    payloadBits = hex_to_bits(cfg.expectedPayloadHex);

    syncLen = length(syncBits);
    payloadLen = length(payloadBits);
    preambleLen = cfg.preambleBitCount;

    if isfield(cfg, 'minSequenceSignedMargin')
        minSequenceSignedMargin = cfg.minSequenceSignedMargin;
    else
        minSequenceSignedMargin = 0.0;
    end

    if isfield(cfg, 'maxLeadingSamples')
        maxLeadingSamples = cfg.maxLeadingSamples;
    else
        maxLeadingSamples = Inf;
    end

    bestExists = false;
    best = empty_acquisition(syncLen, preambleLen);

    for timingOffset = ...
            0:cfg.timingSearchStep:(samplesPerBit - 1)

        [decodedBits, decisionMetrics, timingMetrics] = ...
            decode_manchester_with_timing_offset( ...
                signal, ...
                samplesPerBit, ...
                timingOffset, ...
                cfg.manchesterGuardFraction ...
            );

        if cfg.invertBits
            decodedBits = 1 - decodedBits;
            decisionMetrics = -decisionMetrics;
            timingMetrics = -timingMetrics;
        end

        firstSyncPosition = preambleLen + 1;

        lastSyncPosition = ...
            length(decodedBits) - syncLen - payloadLen + 1;

        if lastSyncPosition < firstSyncPosition
            continue;
        end

        for syncPosition = firstSyncPosition:lastSyncPosition
            preambleStart = syncPosition - preambleLen;

            preambleRange = ...
                preambleStart:(syncPosition - 1);

            syncRange = ...
                syncPosition:(syncPosition + syncLen - 1);

            preambleErrors = ...
                sum(decodedBits(preambleRange) ~= 0);

            syncErrors = ...
                sum(decodedBits(syncRange) ~= syncBits);

            sequenceErrors = preambleErrors + syncErrors;

            expectedSequence = ...
                [zeros(1, preambleLen), syncBits];

            sequenceRange = ...
                preambleStart:(syncPosition + syncLen - 1);

            sequenceMetrics = timingMetrics(sequenceRange);
            expectedMetricSigns = 2.0 * expectedSequence - 1.0;

            % For bit 0, the correct metric is negative.
            % For bit 1, the correct metric is positive.
            signedEvidence = ...
                expectedMetricSigns .* sequenceMetrics;

            sequenceSignedMargin = mean(signedEvidence);
            sequenceMinSignedMargin = min(signedEvidence);

            syncMarginMean = ...
                mean(abs(decisionMetrics(syncRange)));

            syncStartSample = ...
                1 + timingOffset + ...
                (syncPosition - 1) * samplesPerBit;

            preambleStartSample = ...
                syncStartSample - ...
                preambleLen * samplesPerBit;

            estimatedLeadingSamples = ...
                preambleStartSample - 1;

            enoughPayload = ...
                syncPosition + syncLen + payloadLen - 1 <= ...
                length(decodedBits);

            validCandidate = ...
                syncErrors <= cfg.maxSyncBitErrors && ...
                preambleErrors <= cfg.maxPreambleBitErrors && ...
                sequenceSignedMargin > ...
                    minSequenceSignedMargin && ...
                estimatedLeadingSamples >= 0 && ...
                estimatedLeadingSamples <= ...
                    maxLeadingSamples && ...
                enoughPayload;

            candidate = struct();

            candidate.decoded_bits = decodedBits;
            candidate.decision_metrics = decisionMetrics;

            candidate.timing_offset = timingOffset;
            candidate.sync_position = syncPosition;

            candidate.sync_errors = syncErrors;
            candidate.sync_score = ...
                1.0 - 2.0 * syncErrors / syncLen;

            candidate.sync_margin_mean = syncMarginMean;

            candidate.preamble_errors = preambleErrors;
            candidate.preamble_score = ...
                1.0 - 2.0 * preambleErrors / preambleLen;

            candidate.sequence_errors = sequenceErrors;
            candidate.sequence_signed_margin = ...
                sequenceSignedMargin;

            candidate.sequence_min_signed_margin = ...
                sequenceMinSignedMargin;

            candidate.sync_start_sample = syncStartSample;
            candidate.preamble_start_sample = ...
                preambleStartSample;

            candidate.estimated_leading_samples = ...
                estimatedLeadingSamples;

            candidate.valid_frame_candidate = validCandidate;
            candidate.status = 'sync_not_found';
            candidate.failure_reason = '';

            if ~bestExists || ...
                    is_better_acquisition(candidate, best)

                best = candidate;
                bestExists = true;
            end
        end
    end

    if ~bestExists
        acquisition = ...
            empty_acquisition(syncLen, preambleLen);

        acquisition.status = 'no_decoded_bits';

        acquisition.failure_reason = ...
            'not_enough_bits_for_preamble_sync_and_payload';

        return;
    end

    if best.valid_frame_candidate
        best.status = 'success';
        best.failure_reason = '';
    else
        best.status = 'sync_not_found';

        best.failure_reason = acquisition_failure_reason( ...
            best, ...
            cfg, ...
            minSequenceSignedMargin, ...
            maxLeadingSamples ...
        );
    end

    acquisition = best;
end


function tf = is_better_acquisition(candidate, best)
    tf = false;

    if candidate.valid_frame_candidate ~= ...
            best.valid_frame_candidate

        tf = candidate.valid_frame_candidate;
        return;
    end

    % Compare the complete known preamble + sync sequence.
    if candidate.sequence_errors ~= best.sequence_errors
        tf = candidate.sequence_errors < best.sequence_errors;
        return;
    end

    if candidate.sync_errors ~= best.sync_errors
        tf = candidate.sync_errors < best.sync_errors;
        return;
    end

    if candidate.preamble_errors ~= best.preamble_errors
        tf = candidate.preamble_errors < best.preamble_errors;
        return;
    end

    if candidate.sequence_signed_margin ~= ...
            best.sequence_signed_margin

        tf = candidate.sequence_signed_margin > ...
            best.sequence_signed_margin;

        return;
    end

    if candidate.sync_margin_mean ~= best.sync_margin_mean
        tf = candidate.sync_margin_mean > best.sync_margin_mean;
        return;
    end

    % Deterministic final tie-breaker: earliest valid frame.
    if candidate.estimated_leading_samples ~= ...
            best.estimated_leading_samples

        tf = candidate.estimated_leading_samples < ...
            best.estimated_leading_samples;

        return;
    end

    tf = candidate.timing_offset < best.timing_offset;
end


function reason = acquisition_failure_reason( ...
    candidate, ...
    cfg, ...
    minSequenceSignedMargin, ...
    maxLeadingSamples)

    if candidate.sync_errors > cfg.maxSyncBitErrors
        reason = 'sync_error_limit';

    elseif candidate.preamble_errors > ...
            cfg.maxPreambleBitErrors
        reason = 'preamble_error_limit';

    elseif candidate.sequence_signed_margin <= ...
            minSequenceSignedMargin
        reason = 'nonpositive_sequence_margin';

    elseif candidate.estimated_leading_samples < 0
        reason = 'negative_leading_sample_estimate';

    elseif candidate.estimated_leading_samples > ...
            maxLeadingSamples
        reason = 'leading_sample_limit';

    else
        reason = 'candidate_rejected';
    end
end


function value = empty_acquisition(syncLen, preambleLen)
    value = struct();

    value.decoded_bits = [];
    value.decision_metrics = [];

    value.timing_offset = -1;
    value.sync_position = -1;

    value.sync_errors = syncLen;
    value.sync_score = -1.0;
    value.sync_margin_mean = 0.0;

    value.preamble_errors = preambleLen;
    value.preamble_score = -1.0;

    value.sequence_errors = syncLen + preambleLen;
    value.sequence_signed_margin = -Inf;
    value.sequence_min_signed_margin = -Inf;

    value.sync_start_sample = -1;
    value.preamble_start_sample = -1;
    value.estimated_leading_samples = -1;

    value.valid_frame_candidate = false;
    value.failure_reason = '';
    value.status = 'no_decoded_bits';
end


% ============================================================
% BER and frame metrics
% ============================================================

function result = calculate_payload_errors_after_acquisition( ...
    smoothedSignal, cfg)

    expectedBits = hex_to_bits(cfg.expectedPayloadHex);
    syncBits = hex_to_bits(cfg.syncHex);

    payloadTotalBits = length(expectedBits);

    acquisition = ...
        acquire_manchester_frame(smoothedSignal, cfg);

    decodedBits = acquisition.decoded_bits;

    if ~strcmp(acquisition.status, 'success')
        result = make_failed_result( ...
            payloadTotalBits, ...
            acquisition ...
        );

        return;
    end

    dataStart = ...
        acquisition.sync_position + length(syncBits);

    dataEnd = ...
        dataStart + payloadTotalBits - 1;

    if length(decodedBits) < dataEnd
        acquisition.status = 'insufficient_data';

        acquisition.failure_reason = ...
            'payload_after_sync_is_incomplete';

        result = make_failed_result( ...
            payloadTotalBits, ...
            acquisition ...
        );

        return;
    end

    receivedPayloadBits = ...
        decodedBits(dataStart:dataEnd);

    payloadErrors = ...
        sum(receivedPayloadBits ~= expectedBits);

    payloadBer = ...
        payloadErrors / payloadTotalBits;

    % A tolerated sync error still invalidates the complete frame.
    frameError = double( ...
        payloadErrors > 0 || ...
        acquisition.sync_errors > 0 ...
    );

    result = acquisition_to_result(acquisition);

    result.payload_errors = payloadErrors;
    result.payload_total_bits = payloadTotalBits;
    result.payload_ber = payloadBer;
    result.frame_error = frameError;

    result.status = 'success';
    result.decoded_bits_count = length(decodedBits);
end


function result = make_failed_result( ...
    payloadTotalBits, acquisition)

    result = acquisition_to_result(acquisition);

    result.payload_errors = payloadTotalBits;
    result.payload_total_bits = payloadTotalBits;
    result.payload_ber = 1.0;
    result.frame_error = 1;

    result.decoded_bits_count = ...
        length(acquisition.decoded_bits);
end


function result = acquisition_to_result(acquisition)
    result = struct();

    result.decoded_bits = acquisition.decoded_bits;
    result.decision_metrics = acquisition.decision_metrics;

    result.valid_frame_candidate = ...
        acquisition.valid_frame_candidate;

    result.status = acquisition.status;
    result.failure_reason = acquisition.failure_reason;

    result.timing_offset = acquisition.timing_offset;
    result.sync_position = acquisition.sync_position;

    result.sync_errors = acquisition.sync_errors;
    result.sync_score = acquisition.sync_score;
    result.sync_margin_mean = acquisition.sync_margin_mean;

    result.preamble_errors = acquisition.preamble_errors;
    result.preamble_score = acquisition.preamble_score;

    result.sequence_errors = acquisition.sequence_errors;

    result.sequence_signed_margin = ...
        acquisition.sequence_signed_margin;

    result.sequence_min_signed_margin = ...
        acquisition.sequence_min_signed_margin;

    result.sync_start_sample = ...
        acquisition.sync_start_sample;

    result.preamble_start_sample = ...
        acquisition.preamble_start_sample;

    result.estimated_leading_samples = ...
        acquisition.estimated_leading_samples;
end


% ============================================================
% Utilities
% ============================================================

function bits = hex_to_bits(hexStr)
    hexStr = regexprep(char(hexStr), '\s+', '');

    if mod(length(hexStr), 2) ~= 0
        error( ...
            'Hex string must contain an even number of characters.' ...
        );
    end

    numBytes = length(hexStr) / 2;
    bits = zeros(1, numBytes * 8);

    for byteIndex = 1:numBytes
        byteHex = ...
            hexStr(2 * byteIndex - 1:2 * byteIndex);

        byteValue = uint8(hex2dec(byteHex));

        bitRange = ...
            8 * (byteIndex - 1) + 1:8 * byteIndex;

        bits(bitRange) = ...
            double(bitget(byteValue, 8:-1:1));
    end
end


function value = valid_or_nan(value)
    if isempty(value) || ...
            ~isfinite(value) || ...
            value < 0

        value = NaN;
    end
end


function value = finite_mean(values)
    values = values(isfinite(values));

    if isempty(values)
        value = NaN;
    else
        value = mean(values);
    end
end


function value = finite_median(values)
    values = values(isfinite(values));

    if isempty(values)
        value = NaN;
    else
        value = median(values);
    end
end


function value = finite_min(values)
    values = values(isfinite(values));

    if isempty(values)
        value = NaN;
    else
        value = min(values);
    end
end


function value = finite_max(values)
    values = values(isfinite(values));

    if isempty(values)
        value = NaN;
    else
        value = max(values);
    end
end