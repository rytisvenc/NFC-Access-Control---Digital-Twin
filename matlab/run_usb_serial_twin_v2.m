
%% NFC DIGITAL TWIN - USB SERIAL V2
% MATLAB R2026b / Windows 10
%
% DEMO: testas be ESP32.
% LIVE: USB duomenu surinkimas per serialport.
%
% Po surinkimo paleidziamas:
% NFC_USB_Observer_V2.slx
%
% Reikia tik MATLAB, Simulink ir Stateflow.
% ESP32 komandu nesiuncia.

clc;

%% 1. NUSTATYMAI

mode = "demo";            % "demo" arba "live"
model = 'NFC_USB_Observer_V2';

comPort = "COM5";
baudRate = 115200;

captureDuration = 30;    % sekundes
dt = 0.1;

% Eksperimentine ryšio diagnostikos riba.
% ESP32 paprastai siuncia mazdaug kas 1 s.
communicationTimeout = 3.0;

%% 2. PATIKRINAME MODELI

if ~bdIsLoaded(model)
    load_system(model);
end

%% 3. DUOMENU KAUPIKLIAI

states = zeros(0,4);
elapsedTime = zeros(0,1);
receivedAt = NaT(0,1,'TimeZone','UTC');

rawLines = strings(0,1);
rawLineTimes = zeros(0,1);

validCount = 0;
ignoredCount = 0;

%% 4. DEMO ARBA LIVE

if mode == "demo"

    disp('===== USB SERIAL V2 DEMO =====');

    demoLines = [
        "[door] started"
        "[twin] 0000 04A1B2C3      "
        "[twin] 0110 04A1B2C3      "
        "[twin] 1110 04A1B2C3      "
        "[twin] 1000 04A1B2C3      "
        "[twin] 0000 04A1B2C3      "
    ];

    % Vienas galiojantis pranesimas kas sekunde.
    nextTime = 0;

    startDate = datetime('now','TimeZone','UTC');

    for i = 1:numel(demoLines)

        line = demoLines(i);

        rawLines(end+1,1) = line;
        rawLineTimes(end+1,1) = nextTime;

        [ok,flags] = decodeTwinV2(line);

        if ~ok
            ignoredCount = ignoredCount + 1;
            continue;
        end

        validCount = validCount + 1;

        states(end+1,:) = flags;
        elapsedTime(end+1,1) = nextTime;
        receivedAt(end+1,1) = ...
            startDate + seconds(nextTime);

        nextTime = nextTime + 1;
    end

    observationEnd = elapsedTime(end) + 1;

elseif mode == "live"

    disp('===== USB SERIAL V2 LIVE =====');

    ports = serialportlist("available");
    disp(ports);

    if ~any(strcmpi(string(ports),comPort))
        error('COM prievadas %s neprieinamas.',comPort);
    end

    s = serialport(comPort,baudRate,'Timeout',1);
    configureTerminator(s,"LF");

    % Kai kurios ESP32 plokstes persikrauna
    % atidarius nuosekluji prievada.
    pause(2);
    flush(s,"input");

    clockStart = tic;

    try

        while toc(clockStart) < captureDuration

            if s.NumBytesAvailable == 0
                pause(0.02);
                continue;
            end

            try
                line = string(readline(s));
            catch ME
                warning('Serial skaitymas: %s',ME.message);
                continue;
            end

            arrival = toc(clockStart);

            rawLines(end+1,1) = line;
            rawLineTimes(end+1,1) = arrival;

            [ok,flags] = decodeTwinV2(line);

            if ~ok
                ignoredCount = ignoredCount + 1;
                continue;
            end

            validCount = validCount + 1;

            states(end+1,:) = flags;
            elapsedTime(end+1,1) = arrival;
            receivedAt(end+1,1) = ...
                datetime('now','TimeZone','UTC');

            fprintf( ...
                't=%7.3f D=%d L=%d G=%d R=%d\n', ...
                arrival,flags);

        end

    catch ME
        clear s;
        rethrow(ME);
    end

    clear s;

    % Vertiname ir laika po paskutinio pranesimo.
    observationEnd = captureDuration;

else
    error('Netinkamas mode.');
end

%% 5. PIRMINIAI REZULTATAI

fprintf('\n===== USB DUOMENU SURINKIMAS =====\n');
fprintf('Teisingu pranesimu: %d\n',validCount);
fprintf('Ignoruotu eiluciu: %d\n',ignoredCount);

% Issaugome net ir jei tolesne analize nepavyktu.

serialData = table( ...
    receivedAt, ...
    states(:,1),states(:,2), ...
    states(:,3),states(:,4), ...
    'VariableNames', { ...
        'ReceivedAt','DoorOpen', ...
        'UnlockCommand','GreenLED','RedLED'});

timestamp = datestr(now,'yyyymmdd_HHMMSS_FFF');

captureFile = fullfile(pwd, ...
    ['NFC_USB_Capture_V2_' timestamp '.mat']);

save(captureFile, ...
    'serialData','elapsedTime', ...
    'rawLines','rawLineTimes', ...
    'validCount','ignoredCount', ...
    'mode','communicationTimeout', ...
    'observationEnd');

fprintf('Irasu archyvas: %s\n',captureFile);

if validCount < 2
    warning('Nepakanka galiojanciu USB pranesimu.');
    return;
end

%% 6. LAIKO IR RYSIO KOKYBES ANALIZE

% Laikas nuo pirmojo tinkamo pranesimo.
sampleTimesRaw = elapsedTime - elapsedTime(1);

% Is visu pranesimu apskaiciuojame tarpus.
messageGaps = diff(sampleTimesRaw);

% Tai rodo ilgus tarpus, bet savaime
% neirodo fizinio USB kabelio nutrukimo.
gapWarnings = messageGaps > communicationTimeout;

fprintf('\n===== RYSIO KOKYBE =====\n');
fprintf('Didziausias tarpas: %.3f s\n', ...
    max(messageGaps));

fprintf('Tarpu virs %.1f s: %d\n', ...
    communicationTimeout,sum(gapWarnings));

% Vertinimo pabaiga nuo pirmojo valid pranesimo.
if mode == "live"
    relativeEnd = max( ...
        observationEnd-elapsedTime(1), ...
        sampleTimesRaw(end));
else
    relativeEnd = observationEnd;
end

% Simulink laiko tinklelis.
ticks = round(sampleTimesRaw/dt);

[uniqueTicks,keepIdx] = unique(ticks,'last');

collisions = numel(ticks)-numel(uniqueTicks);

if collisions > 0
    warning('%d irasu sutapo viename simuliacijos zingsnyje.', ...
        collisions);
end

sampleTimes = double(uniqueTicks(:))*dt;
sampleValues = states(keepIdx,:);

if numel(sampleTimes)<2
    warning('Po laiko kvantavimo liko per mazai duomenu.');
    return;
end

%% 7. SIMULINK IVESTIS

usbSignal = timeseries( ...
    double(sampleValues),sampleTimes);

usbSignal = setinterpmethod(usbSignal,'zoh');

stopTime = max( ...
    sampleTimes(end)+dt, ...
    ceil(relativeEnd/dt)*dt);

simInput = Simulink.SimulationInput(model);

simInput = simInput.setVariable( ...
    'usbSignal',usbSignal);

simInput = simInput.setModelParameter( ...
    'StartTime','0', ...
    'StopTime',num2str(stopTime), ...
    'SolverType','Fixed-step', ...
    'Solver','FixedStepDiscrete', ...
    'FixedStep',num2str(dt));

disp(' ');
disp('Paleidziamas NFC USB Observer V2...');

simResult = sim(simInput);

v2Output = simResult.get('v2Output');

%% 8. ISVESTIES DUOMENYS

simTime = double(v2Output.Time(:));
raw = squeeze(double(v2Output.Data));

if size(raw,1)==numel(simTime) && size(raw,2)==11
    data = raw;
elseif size(raw,2)==numel(simTime) && size(raw,1)==11
    data = raw.';
else
    error('Netiketi V2 isvesties matmenys.');
end

% V2 kanalu numeriai:
% 1 D, 2 L, 3 G, 4 R, 5 Door State
% 6 OpenLocked, 7 DoorTooLong
% 8 RelockOverdue, 9 DoorAge
% 10 UnlockAge, 11 TimerExpired

%% 9. RYSIO BUSENOS SKAICIAVIMAS

% Kiekvienam simuliacijos taskui randame
% paskutinio tikrai gauto pranesimo laika.
%
% Naudojame pradines, nekvantuotas
% gavimo laiko zymas.

lastMessageTime = NaN(size(simTime));

for i = 1:numel(simTime)

    index = find( ...
        sampleTimesRaw <= simTime(i)+1e-9, ...
        1,'last');

    if ~isempty(index)
        lastMessageTime(i) = sampleTimesRaw(index);
    end

end

messageAge = simTime-lastMessageTime;

communicationLost = ...
    isnan(lastMessageTime) | ...
    (messageAge > communicationTimeout);

% Kai pranesimai pasene, paskutine
% duru / spynos busena nera naujas
% fizines sistemos matavimas.
%
% Todel diagnostikos rezultatus tokiuose
% intervaluose atskirai pazymime
% kaip nepatikimus.

dataFresh = ~communicationLost;

%% 10. DIAGNOSTIKOS SUVESTINE

warningChannels = [6 7 8];

warningNames = [ ...
    "Open While Locked"
    "Door Open Too Long"
    "Relock Overdue"
];

warningCounts = zeros(3,1);

for k = 1:3

    active = data(:,warningChannels(k))>0.5;

    % Skaiciuojame tik intervaluose,
    % kur turejome pakankamai naujus duomenis.
    active = active & dataFresh;

    warningCounts(k) = sum( ...
        diff([false;active])==1);
end

diagnosticTable = table( ...
    warningNames,warningCounts, ...
    'VariableNames', ...
    {'Diagnostic','EpisodeCount'});

fprintf('\n===== USB SERIAL DIGITAL TWIN V2 =====\n');

fprintf('Rezimas: %s\n',mode);
fprintf('Priimta galiojanciu pranesimu: %d\n',validCount);
fprintf('Simulink panaudota irasu: %d\n', ...
    numel(sampleTimes));
fprintf('Simuliacijos trukme: %.2f s\n',stopTime);

fprintf('Rysio sutrikimo intervalas aptiktas: %d\n', ...
    any(communicationLost));

disp(diagnosticTable);

%% 11. GRAFIKAI

figure('Name','USB Serial Digital Twin V2');

tiledlayout(4,1);

nexttile;
stairs(simTime,data(:,1),'LineWidth',1.2);
hold on;
stairs(simTime,data(:,2),'LineWidth',1.2);
ylabel('0 / 1');
title('Durys ir atrakinimo komanda');
legend('Door','Unlock');
ylim([-0.2 1.2]);
grid on;

nexttile;
stairs(simTime,data(:,7),'LineWidth',1.3);
hold on;
stairs(simTime,data(:,8),'LineWidth',1.3);
ylabel('0 / 1');
title('Laikmaciu diagnostika');
legend('Door Too Long','Relock Overdue');
ylim([-0.2 1.2]);
grid on;

nexttile;
stairs(simTime,data(:,6),'LineWidth',1.3);
ylabel('0 / 1');
title('Open While Locked');
ylim([-0.2 1.2]);
grid on;

nexttile;
stairs(simTime,double(communicationLost), ...
    'LineWidth',1.3);
ylabel('0 / 1');
xlabel('Laikas nuo pirmo pranesimo (s)');
title('USB pranesimu pasenimas');
ylim([-0.2 1.2]);
grid on;

%% 12. ISSAUGOME ANALIZE

resultFile = fullfile(pwd, ...
    ['NFC_USB_Twin_V2_Result_' timestamp '.mat']);

save(resultFile, ...
    'v2Output','diagnosticTable', ...
    'communicationLost','messageAge', ...
    'dataFresh','messageGaps', ...
    'sampleTimes','sampleValues', ...
    'sampleTimesRaw','collisions', ...
    'captureFile','mode', ...
    'communicationTimeout');

fprintf('\nAnalizes rezultatai: %s\n',resultFile);

disp('USB SERIAL TWIN V2 BAIGTAS.');

%% 13. USB EILUTES DEKODERIS

function [ok,flags] = decodeTwinV2(line)

    ok = false;
    flags = zeros(1,4);

    line = char(line);

    % Saliname tik eilutes pabaigos CR/LF.
    % UID lauko tarpu negalima istrinti.
    line = regexprep(line,'[\r\n]+$','');

    tokens = regexp(line, ...
        '^\[twin\] ([01]{4}) ([0-9A-Fa-f ]{14})$', ...
        'tokens','once');

    if isempty(tokens)
        return;
    end

    flagsText = tokens{1};
    uidField = tokens{2};

    uid = strtrim(uidField);

    % Priimame tuscia, 8 arba 14 simboliu UID.
    if ~isempty(uid) && ...
            isempty(regexp(uid, ...
            '^(?:[0-9A-Fa-f]{8}|[0-9A-Fa-f]{14})$', ...
            'once'))
        return;
    end

    % Tarpai leidziami tik UID lauko gale.
    expectedField = [uid repmat(' ',1,14-numel(uid))];

    if ~strcmp(uidField,expectedField)
        return;
    end

    flags = double(flagsText)-48;
    ok = true;

end
