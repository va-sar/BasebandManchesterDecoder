clear;
clc;
close all;

thisScriptFolder = fileparts(mfilename('fullpath'));
addpath(thisScriptFolder);

cfg = dsp_config('batch');

if ~exist(cfg.outputFolder, 'dir')
    mkdir(cfg.outputFolder);
end

rng(cfg.randomSeed, 'twister');

perFileSnrRows = [];
perFileSummaryRows = [];
skippedRows = [];

fprintf('Starting MATLAB batch BER vs SNR validation...\n');
fprintf('Base folder: %s\n', cfg.baseFolder);
fprintf('Signal range: %04d to %04d\n', cfg.startSignal, cfg.endSignal);
fprintf('SNR values: ');
fprintf('%.1f ', cfg.snrDbValues);
fprintf('\n');
fprintf('Trials per SNR per file: %d\n', cfg.berTrials);
fprintf('Timing search step: %d sample(s)\n', cfg.timingSearchStep);
fprintf('Max sync bit errors: %d\n', cfg.maxSyncBitErrors);
fprintf('Manchester guard fraction: %.3f\n', cfg.manchesterGuardFraction);
fprintf('DC removal mode: %s\n', cfg.dcRemovalMode);
fprintf('DC average window: %d bits\n\n', cfg.dcAverageWindowBits);

for signalNumber = cfg.startSignal:cfg.endSignal
    signalId = sprintf('%04d', signalNumber);

    inputFile = fullfile( ...
        cfg.baseFolder, ...
        signalId, ...
        cfg.inputFilename ...
    );

    if mod(signalNumber, 10) == 0 || signalNumber == cfg.startSignal
        fprintf('Processing signal %s...\n', signalId);
    end

    if ~exist(inputFile, 'file')
        fprintf('Skipping %s: file not found\n', signalId);

        skipped = struct();
        skipped.signal_id = string(signalId);
        skipped.input_file = string(inputFile);
        skipped.reason = "file_not_found";

        skippedRows = append_row(skippedRows, skipped);
        continue;
    end

    try
        [cleanResult, rowsBySnr] = process_single_file(inputFile, cfg);

        filePayloadBerValues = [];
        fileAggregateBerValues = [];

        totalSuccess = 0;
        totalTrials = 0;
        totalPayloadErrorsAllSnr = 0;
        totalPayloadBitsAllSnr = 0;
        totalFrameErrors = 0;

        for rowIndex = 1:length(rowsBySnr)
            row = rowsBySnr(rowIndex);

            fullRow = struct();

            fullRow.signal_id = string(signalId);
            fullRow.input_file = string(inputFile);
            fullRow.snr_db = row.snr_db;

            fullRow.payload_ber_mean = row.payload_ber_mean;
            fullRow.payload_ber_std = row.payload_ber_std;
            fullRow.payload_ber_min = row.payload_ber_min;
            fullRow.payload_ber_max = row.payload_ber_max;

            fullRow.aggregate_payload_ber = row.aggregate_payload_ber;
            fullRow.total_payload_errors = row.total_payload_errors;
            fullRow.total_payload_bits = row.total_payload_bits;

            fullRow.frame_error_count = row.frame_error_count;
            fullRow.frame_error_rate = row.frame_error_rate;

            fullRow.success_count = row.success_count;
            fullRow.sync_not_found_count = row.sync_not_found_count;
            fullRow.insufficient_data_count = row.insufficient_data_count;
            fullRow.no_decoded_bits_count = row.no_decoded_bits_count;
            fullRow.trials = row.trials;

            fullRow.timing_offset_mean = row.timing_offset_mean;
            fullRow.timing_offset_median = row.timing_offset_median;
            fullRow.timing_offset_min = row.timing_offset_min;
            fullRow.timing_offset_max = row.timing_offset_max;

            fullRow.sync_errors_mean = row.sync_errors_mean;
            fullRow.sync_errors_max = row.sync_errors_max;
            fullRow.sync_score_mean = row.sync_score_mean;
            fullRow.sync_margin_mean = row.sync_margin_mean;

            fullRow.clean_payload_errors = cleanResult.payload_errors;
            fullRow.clean_payload_total_bits = cleanResult.payload_total_bits;
            fullRow.clean_payload_ber = cleanResult.payload_ber;
            fullRow.clean_frame_error = cleanResult.frame_error;
            fullRow.clean_status = string(cleanResult.status);
            fullRow.clean_timing_offset = cleanResult.timing_offset;
            fullRow.clean_sync_position = cleanResult.sync_position;
            fullRow.clean_sync_errors = cleanResult.sync_errors;
            fullRow.clean_sync_score = cleanResult.sync_score;
            fullRow.clean_sync_margin_mean = cleanResult.sync_margin_mean;
            fullRow.num_samples = cleanResult.num_samples;

            perFileSnrRows = append_row(perFileSnrRows, fullRow);

            filePayloadBerValues(end + 1) = row.payload_ber_mean; %#ok<SAGROW>
            fileAggregateBerValues(end + 1) = row.aggregate_payload_ber; %#ok<SAGROW>

            totalSuccess = totalSuccess + row.success_count;
            totalTrials = totalTrials + row.trials;
            totalPayloadErrorsAllSnr = totalPayloadErrorsAllSnr + row.total_payload_errors;
            totalPayloadBitsAllSnr = totalPayloadBitsAllSnr + row.total_payload_bits;
            totalFrameErrors = totalFrameErrors + row.frame_error_count;
        end

        if totalPayloadBitsAllSnr > 0
            fileTotalAggregateBer = totalPayloadErrorsAllSnr / totalPayloadBitsAllSnr;
        else
            fileTotalAggregateBer = 1.0;
        end

        if totalTrials > 0
            successRateAllTrials = totalSuccess / totalTrials;
            frameErrorRateAllTrials = totalFrameErrors / totalTrials;
        else
            successRateAllTrials = 0.0;
            frameErrorRateAllTrials = 1.0;
        end

        summary = struct();

        summary.signal_id = string(signalId);
        summary.input_file = string(inputFile);

        summary.clean_payload_errors = cleanResult.payload_errors;
        summary.clean_payload_total_bits = cleanResult.payload_total_bits;
        summary.clean_payload_ber = cleanResult.payload_ber;
        summary.clean_frame_error = cleanResult.frame_error;
        summary.clean_status = string(cleanResult.status);
        summary.clean_timing_offset = cleanResult.timing_offset;
        summary.clean_sync_position = cleanResult.sync_position;
        summary.clean_sync_errors = cleanResult.sync_errors;
        summary.clean_sync_score = cleanResult.sync_score;
        summary.clean_sync_margin_mean = cleanResult.sync_margin_mean;

        summary.mean_payload_ber_across_snr = mean(filePayloadBerValues);
        summary.median_payload_ber_across_snr = median(filePayloadBerValues);
        summary.min_payload_ber_across_snr = min(filePayloadBerValues);
        summary.max_payload_ber_across_snr = max(filePayloadBerValues);

        summary.mean_aggregate_payload_ber_across_snr = mean(fileAggregateBerValues);
        summary.total_payload_errors_all_snr = totalPayloadErrorsAllSnr;
        summary.total_payload_bits_all_snr = totalPayloadBitsAllSnr;
        summary.aggregate_payload_ber_all_snr = fileTotalAggregateBer;

        summary.success_rate_all_trials = successRateAllTrials;
        summary.frame_error_rate_all_trials = frameErrorRateAllTrials;
        summary.num_samples = cleanResult.num_samples;

        perFileSummaryRows = append_row(perFileSummaryRows, summary);

    catch ME
        fprintf('Skipping %s: %s\n', signalId, ME.message);

        skipped = struct();
        skipped.signal_id = string(signalId);
        skipped.input_file = string(inputFile);
        skipped.reason = string(ME.message);

        skippedRows = append_row(skippedRows, skipped);
    end
end

if isempty(perFileSnrRows)
    fprintf('No files were successfully processed. No plot generated.\n');
    return;
end

summaryBySnrRows = [];
allSnrValues = [perFileSnrRows.snr_db];

for snrIndex = 1:length(cfg.snrDbValues)
    snrDb = cfg.snrDbValues(snrIndex);
    matchingRows = perFileSnrRows(allSnrValues == snrDb);

    payloadBerMeanValues = [matchingRows.payload_ber_mean];
    aggregateBerValues = [matchingRows.aggregate_payload_ber];

    totalPayloadErrorsAllFiles = sum([matchingRows.total_payload_errors]);
    totalPayloadBitsAllFiles = sum([matchingRows.total_payload_bits]);

    if totalPayloadBitsAllFiles > 0
        aggregatePayloadBerAllFiles = totalPayloadErrorsAllFiles / totalPayloadBitsAllFiles;
        observationLimit = 1.0 / totalPayloadBitsAllFiles;
        zeroErrorUpper95 = 3.0 / totalPayloadBitsAllFiles;
    else
        aggregatePayloadBerAllFiles = 1.0;
        observationLimit = 1.0;
        zeroErrorUpper95 = 1.0;
    end

    successCount = sum([matchingRows.success_count]);
    syncNotFoundCount = sum([matchingRows.sync_not_found_count]);
    insufficientDataCount = sum([matchingRows.insufficient_data_count]);
    noDecodedBitsCount = sum([matchingRows.no_decoded_bits_count]);

    totalTrials = sum([matchingRows.trials]);
    frameErrorCount = sum([matchingRows.frame_error_count]);

    if totalTrials > 0
        frameErrorRate = frameErrorCount / totalTrials;
        successRateAllTrials = successCount / totalTrials;
    else
        frameErrorRate = 1.0;
        successRateAllTrials = 0.0;
    end

    summary = struct();

    summary.snr_db = double(snrDb);
    summary.file_count = length(matchingRows);

    summary.mean_payload_ber_all_files = mean(payloadBerMeanValues);
    summary.median_payload_ber_all_files = median(payloadBerMeanValues);
    summary.std_payload_ber_all_files = std(payloadBerMeanValues);
    summary.min_payload_ber_all_files = min(payloadBerMeanValues);
    summary.max_payload_ber_all_files = max(payloadBerMeanValues);
    summary.p25_payload_ber_all_files = prctile(payloadBerMeanValues, 25);
    summary.p75_payload_ber_all_files = prctile(payloadBerMeanValues, 75);

    summary.mean_aggregate_payload_ber_all_files = mean(aggregateBerValues);
    summary.aggregate_payload_ber_all_files = aggregatePayloadBerAllFiles;
    summary.total_payload_errors_all_files = totalPayloadErrorsAllFiles;
    summary.total_payload_bits_all_files = totalPayloadBitsAllFiles;

    summary.observation_limit_1_error = observationLimit;
    summary.zero_error_upper_bound_95_rule_of_three = zeroErrorUpper95;

    summary.frame_error_count = frameErrorCount;
    summary.frame_error_rate = frameErrorRate;

    summary.success_count = successCount;
    summary.sync_not_found_count = syncNotFoundCount;
    summary.insufficient_data_count = insufficientDataCount;
    summary.no_decoded_bits_count = noDecodedBitsCount;
    summary.total_trials = totalTrials;
    summary.success_rate_all_trials = successRateAllTrials;

    summary.timing_offset_mean_all_files = mean([matchingRows.timing_offset_mean]);
    summary.sync_errors_mean_all_files = mean([matchingRows.sync_errors_mean]);
    summary.sync_score_mean_all_files = mean([matchingRows.sync_score_mean]);
    summary.sync_margin_mean_all_files = mean([matchingRows.sync_margin_mean]);

    summaryBySnrRows = append_row(summaryBySnrRows, summary);
end

perFileSnrCsv = fullfile(cfg.outputFolder, 'ber_by_file_and_snr.csv');
perFileSummaryCsv = fullfile(cfg.outputFolder, 'ber_summary_by_file.csv');
summaryBySnrCsv = fullfile(cfg.outputFolder, 'ber_summary_by_snr_all_files.csv');
skippedCsv = fullfile(cfg.outputFolder, 'skipped_files.csv');

write_struct_csv(perFileSnrRows, perFileSnrCsv);
write_struct_csv(perFileSummaryRows, perFileSummaryCsv);
write_struct_csv(summaryBySnrRows, summaryBySnrCsv);
write_struct_csv(skippedRows, skippedCsv);

plotSnr = [summaryBySnrRows.snr_db];
measuredAggregateBer = [summaryBySnrRows.aggregate_payload_ber_all_files];
observationLimit = [summaryBySnrRows.observation_limit_1_error];
zeroErrorUpper95 = [summaryBySnrRows.zero_error_upper_bound_95_rule_of_three];
frameErrorRate = [summaryBySnrRows.frame_error_rate];

plotBerDisplay = measuredAggregateBer;
zeroErrorMask = measuredAggregateBer == 0;
plotBerDisplay(zeroErrorMask) = observationLimit(zeroErrorMask);

frameErrorDisplay = frameErrorRate;
frameZeroMask = frameErrorDisplay == 0;
frameErrorDisplay(frameZeroMask) = observationLimit(frameZeroMask);

figure('Color', 'w', 'Position', cfg.figureBerPosition);
hold on;

semilogy(plotSnr, plotBerDisplay, '-o', 'LineWidth', 1.4, 'DisplayName', 'Payload BER');
semilogy(plotSnr, zeroErrorUpper95, '--', 'LineWidth', 1.4, 'DisplayName', '95% zero-error upper bound, approx. 3/N');
semilogy(plotSnr, frameErrorDisplay, ':s', 'LineWidth', 1.4, 'DisplayName', 'Frame error rate');

if any(zeroErrorMask)
    scatter(plotSnr(zeroErrorMask), plotBerDisplay(zeroErrorMask), 70, 'x', ...
        'LineWidth', 1.6, 'DisplayName', 'Observed zero payload errors');
end

grid on;
xlabel('SNR [dB]');
ylabel('BER / Frame Error Rate');
title({ ...
    'BER vs SNR Averaged Over All Signals', ...
    'Timing phase search + sync correlation acquisition' ...
});
legend('Location', 'best');
set(gca, 'YScale', 'log');

plotFilename = fullfile(cfg.outputFolder, 'ber_vs_snr_all_files_matlab.png');
saveas(gcf, plotFilename);

processedCount = length(perFileSummaryRows);
skippedCount = length(skippedRows);

fprintf('\nBatch analysis complete.\n');
fprintf('Processed files: %d\n', processedCount);
fprintf('Skipped files: %d\n\n', skippedCount);

fprintf('Main plot saved to: %s\n', plotFilename);
fprintf('BER by file and SNR saved to: %s\n', perFileSnrCsv);
fprintf('BER summary by file saved to: %s\n', perFileSummaryCsv);
fprintf('BER summary by SNR saved to: %s\n', summaryBySnrCsv);
fprintf('Skipped files saved to: %s\n', skippedCsv);

fprintf('\nBER summary over all files:\n');

for rowIndex = 1:length(summaryBySnrRows)
    row = summaryBySnrRows(rowIndex);

    if row.total_payload_errors_all_files == 0
        berText = sprintf( ...
            '0 observed payload errors / %d bits, plotted at %.6e, 95%% upper bound %.6e', ...
            row.total_payload_bits_all_files, ...
            row.observation_limit_1_error, ...
            row.zero_error_upper_bound_95_rule_of_three ...
        );
    else
        berText = sprintf( ...
            '%.6e, %d errors / %d bits', ...
            row.aggregate_payload_ber_all_files, ...
            row.total_payload_errors_all_files, ...
            row.total_payload_bits_all_files ...
        );
    end

    fprintf( ...
        'SNR = %6.1f dB | Payload BER = %s | FER = %.6f | Sync success = %.6f | Mean timing offset = %.2f samples | Mean sync errors = %.3f\n', ...
        row.snr_db, ...
        berText, ...
        row.frame_error_rate, ...
        row.success_rate_all_trials, ...
        row.timing_offset_mean_all_files, ...
        row.sync_errors_mean_all_files ...
    );
end

function rows = append_row(rows, row)
    if isempty(rows)
        rows = row;
    else
        rows(end + 1) = row;
    end
end

function write_struct_csv(rows, filename)
    if isempty(rows)
        T = table();
    else
        T = struct2table(rows);
    end

    writetable(T, filename);
end
