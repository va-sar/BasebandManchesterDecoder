function generate_synthetic_dataset()
%GENERATE_SYNTHETIC_DATASET Create noisy baseband FeliCa frames with Q15 quantization.
% Simulates fixed-point 16-bit signed ADC outputs with random timing delay.

projectRoot = fileparts(fileparts(mfilename('fullpath')));
outDir = fullfile(projectRoot, 'data', 'generated');
if ~exist(outDir, 'dir')
    mkdir(outDir);
end

% --- Configuration Block ---
cfg.sampleRateHz = 13.56e6;   % 13.56 MHz Sampling clock
cfg.bitRateHz = 211875;        % 212 kbps Bitrate
cfg.samplesPerBit = round(cfg.sampleRateHz / cfg.bitRateHz);
cfg.frameCount = 200;
cfg.maxRandomDelaySamples = 500; 

cfg.syncBytes = uint8([hex2dec('B2'), hex2dec('4D')]);
cfg.preambleBits = repmat([0 0], 1, 24); % 6 bytes of 00h = 48 continuous zeros

% Channel / Noise Parameters 
cfg.snrDb = 12;               % Signal-to-Noise Ratio (dB) for AWGN
cfg.amplitudeLow = 0.40;      % 10% Modulation Depth equivalent
cfg.amplitudeHigh = 1.00;     
cfg.dcOffset = 0.2 + 0.1j;  % Complex DC Offset leakage from IQ mixers
cfg.freqOffsetHz = 0;      % Small residual carrier frequency error (Hz)

assert(mod(cfg.samplesPerBit, 2) == 0, 'samplesPerBit must be even.');

metadata = repmat(struct( ...
    'frameId', 0, ...
    'commandType', '', ...
    'delaySamples', 0, ... 
    'payloadHex', '', ...
    'frameHex', '', ...
    'phaseRad', 0), cfg.frameCount, 1);

% Exact payload array definitions from documentation table
lengthByte = uint8(hex2dec('03'));
payloadBytes = uint8([hex2dec('AB'), hex2dec('CD')]);
crcBytes = uint8([hex2dec('90'), hex2dec('35')]);

frameBytes = [cfg.syncBytes lengthByte payloadBytes crcBytes];
frameHexStr = bytesToHex(frameBytes);

for frameId = 1:cfg.frameCount
    rng(frameId, 'twister');

    % --- Step 1: Injected Random Delay Initialization ---
    delaySamples = randi([0, cfg.maxRandomDelaySamples]);
    delayEnvelope = ones(1, delaySamples) * cfg.amplitudeHigh;

    % --- Step 2: Signal Synthesis ---
    frameBits = [cfg.preambleBits bytesToBits(frameBytes)];
    activeEnvelope = manchesterEnvelope(frameBits, cfg.samplesPerBit, ...
        cfg.amplitudeLow, cfg.amplitudeHigh);
    totalEnvelope = [delayEnvelope, activeEnvelope];

    n = 0:(numel(totalEnvelope) - 1);
    t = n / cfg.sampleRateHz;
    
    phaseRad = 2 * pi * rand(); 
    phaseDrift = 2 * pi * cfg.freqOffsetHz * t;
    complexSignal = totalEnvelope .* exp(1j * (phaseRad + phaseDrift)) + cfg.dcOffset;
    
    % --- Step 3: Noise Injection ---
    sigPower = mean(abs(complexSignal).^2);
    noisePower = sigPower / (10^(cfg.snrDb / 10));
    noise = sqrt(noisePower/2) * (randn(size(complexSignal)) + 1j * randn(size(complexSignal)));
    noisySignal = complexSignal + noise;

    % --- Step 4: Q15 Fixed-Point Quantization ---
    iFloat = real(noisySignal(:));
    qFloat = imag(noisySignal(:));
    
    % Real-world scaling: Ensure signal fits within full-scale ADC range [-1.0, 1.0)
    % We scale slightly down (e.g., 0.7) to prevent heavy clipping from noise peaks
    scaleFactor = 0.7 / max(max(abs(iFloat)), max(abs(qFloat)));
    iScaled = iFloat * scaleFactor;
    qScaled = qFloat * scaleFactor;
    
    % Quantize to 16-bit integers (Q15 mapping: Multiply by 2^15)
    iQ15 = round(iScaled * 32768);
    qQ15 = round(qScaled * 32768);
    
    % Saturated clamping to emulate hard hardware ADC limits [-32768, 32767]
    iQ15(iQ15 > 32767)   = 32767;
    iQ15(iQ15 < -32768)  = -32768;
    qQ15(qQ15 > 32767)   = 32767;
    qQ15(qQ15 < -32768)  = -32768;

    % --- Step 5: Save Results ---
    frameFolder = fullfile(outDir, sprintf('%04d', frameId));
    if ~exist(frameFolder, 'dir')
        mkdir(frameFolder);
    end

    % input_data.txt now contains integer representations of Q15 values
    iqMatrix = [iQ15, qQ15];
    writematrix(iqMatrix, fullfile(frameFolder, 'input_data.txt'), 'Delimiter', ' ');

    % Write the reference.txt
    txtFileID = fopen(fullfile(frameFolder, 'reference.txt'), 'w');
    if txtFileID ~= -1
        fprintf(txtFileID, '%s\n', frameHexStr);
        fclose(txtFileID);
    end

    metadata(frameId).frameId = frameId;
    metadata(frameId).commandType = 'Q15 Fixed Point Frame';
    metadata(frameId).delaySamples = delaySamples;
    metadata(frameId).payloadHex = bytesToHex(payloadBytes);
    metadata(frameId).frameHex = frameHexStr;
    metadata(frameId).phaseRad = phaseRad;
end

save(fullfile(outDir, 'generator_metadata.mat'), 'cfg', 'metadata');
writetable(struct2table(metadata), fullfile(outDir, 'generator_metadata.csv'));

fprintf('Generated %d noisy Q15 fixed-point frames in %s\n', cfg.frameCount, outDir);
end


function envelope = manchesterEnvelope(bits, samplesPerBit, lowLevel, highLevel)
half = samplesPerBit / 2;
envelope = zeros(1, numel(bits) * samplesPerBit);
writeIndex = 1;
for bit = bits
    if bit == 0
        levels = [highLevel lowLevel];
    else
        levels = [lowLevel highLevel];
    end
    envelope(writeIndex:(writeIndex + half - 1)) = levels(1);
    envelope((writeIndex + half):(writeIndex + samplesPerBit - 1)) = levels(2);
    writeIndex = writeIndex + samplesPerBit;
end
end

function bits = bytesToBits(bytes)
bits = zeros(1, numel(bytes) * 8);
index = 1;
for value = bytes
    for shift = 7:-1:0
        bits(index) = bitget(value, shift + 1);
        index = index + 1;
    end
end
end

function text = bytesToHex(bytes)
parts = arrayfun(@(x) sprintf('%02X', x), bytes, 'UniformOutput', false);
text = strjoin(parts, ' ');
end
