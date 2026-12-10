
%% NFC DIGITAL TWIN - DVIKRYPTIS USB RYSYS
% MATLAB R2026b / Windows 10
%
% MATLAB -> ESP32: tap <UID>
% ESP32 -> MATLAB: [twin] DLGR UID
%
% Po surinkimo paleidziamas:
% NFC_USB_Observer_V2.slx
%
% DEMO: be aparaturos, nieko nesiuncia.
% LIVE: vienas COM rysys siuntimui ir gavimui.

clc;

%% 1. NUSTATYMAI

mode = "demo";              % "demo" arba "live"

model = 'NFC_USB_Observer_V2';

comPort = "COM5";           % Pakeisti fizinio testo metu
baudRate = 115200;

captureDuration = 25;      % s
sendAt = 5;                % s nuo surinkimo pradzios

% Tik testavimui skirtos korteles UID.
% LIVE rezime naudoti tikra registruota UID.
testUID = "04A1B2C3";

dt = 0.1;
communicationTimeout = 3.0;

%% 2. PATIKROS

load_system(model);

testUID = upper(strtrim(testUID));

assert(~isempty(regexp(char(testUID), ...
    '^(?:[0-9A-F]{8}|[0-9A-F]{14})$', ...
    'once')), ...
    'UID turi buti 8 arba 14 HEX simboliu.');

command = "tap " + testUID;

%% 3. DUOMENU KAUPIKLIAI

states = zeros(0,4);
elapsedTime = zeros(0,1);
receivedAt = NaT(0,1,'TimeZone','UTC');

rawLines = strings(0,1);
rawTimes = zeros(0,1);

sentCommands = strings(0,1);
sentTimes = zeros(0,1);

validCount = 0;
ignoredCount = 0;
commandSent = false;

%% 4. DEMO REZIMAS

if mode == "demo"

    disp('===== DVIKRYPTIS USB DEMO =====');

    % Demonstracinis scenarijus:
    %
    % t=1: virtualus autorizuotos korteles tap
    % t=2: atrakinimo komanda
    % t=3: durys atidaromos
    % t=5: durys uzdaromos
    % t=7: spyna uzrakinama
    % t=8: virtualus neautorizuotos korteles tap
    % t=9: raudona indikacija
    %
    % Tai sintetine eiga, ne serverio atsakymai.

    demoTime = (0:12)';

    demoD = [0;0;0;1;1;0;0;0;0;0;0;0;0];
    demoL = [0;0;1;1;1;1;1;0;0;0;0;0;0];
    demoG = [0;0;1;0;0;0;0;0;0;0;0;0;0];
    demoR = [0;0;0;0;0;0;0;0;0;1;0;0;0];

    demoStates = [demoD demoL demoG demoR];

    demoStart = datetime('now','TimeZone','UTC');

    for i = 1:numel(demoTime)

        t = demoTime(i);

        if t == 1 || t == 8

            sentCommands(end+1,1) = command;
            sentTimes(end+1,1) = t;

            fprintf('DEMO t=%.1f SEND %s\n', ...
                t,command);

        end

        bits = sprintf('%d%d%d%d',demoStates(i,:));

        % UID uzpildomas iki 14 simboliu.
        uidField = sprintf('%-14s',char(testUID));

        line = "[twin] " + bits + " " + uidField;

        rawLines(end+1,1) = line;
        rawTimes(end+1,1) = t;

        [ok,flags] = decodeTwinFrame(line);

        if ~ok
            ignoredCount = ignoredCount + 1;
            continue;
        end

        validCount = validCount + 1;
        states(end+1,:) = flags;
        elapsedTime(end+1,1) = t;

        receivedAt(end+1,1) = ...
            demoStart + seconds(t);

    end

    % Atskira ignoruojama diagnostine eilute.
    rawLines(end+1,1) = "[door] demo";
    rawTimes(end+1,1) = 12.5;
    ignoredCount = ignoredCount + 1;

    observationEnd = 13;

elseif mode == "live"

    %% 5. LIVE REZIMAS

    disp('===== DVIKRYPTIS USB LIVE =====');

    fprintf('Komanda: %s\n',command);
    fprintf('Siuntimas po: %.1f s\n',sendAt);

    % Fiziniam maketui patvirtiname
    % komandos siuntima pries atidarant COM.

    confirmation = input( ...
        'Irasyk SEND, kad leistum siusti tap: ','s');

    if ~strcmp(confirmation,'SEND')
        disp('Bandymas atsauktas. Nieko nesiusta.');
        return;
    end

    ports = string(serialportlist("available"));

    if ~any(strcmpi(ports,comPort))
        error('COM prievadas %s neprieinamas.',comPort);
    end

    % Vienintelis COM prievado atidarymas.
    s = serialport(comPort,baudRate,'Timeout',0.5);
    configureTerminator(s,"LF");

    % Kai kurie ESP32 persikrauna atidarius COM.
    pause(2);
    flush(s,"input");

    fprintf('Pradetas USB surinkimas: %s\n',comPort);

    clockStart = tic;

    try

        while toc(clockStart) < captureDuration

            t = toc(clockStart);

            %% SIUNCIAME VIENA VIRTUALU TAP

            if ~commandSent && t >= sendAt

                writeline(s,command);

                commandSent = true;

                sentCommands(end+1,1) = command;
                sentTimes(end+1,1) = toc(clockStart);

                fprintf('SEND t=%.3f %s\n', ...
                    sentTimes(end),command);
            end

            %% SKAITOME ESP32 PRANESIMUS

            if s.NumBytesAvailable == 0
                pause(0.02);
                continue;
            end

            try
                line = string(readline(s));
            catch ME
                warning('USB skaitymas: %s',ME.message);
                continue;
            end

            arrival = toc(clockStart);

            rawLines(end+1,1) = line;
            rawTimes(end+1,1) = arrival;

            [ok,flags] = decodeTwinFrame(line);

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
                'RX t=%7.3f D=%d L=%d G=%d R=%d\n', ...
                arrival,flags(1),flags(2), ...
                flags(3),flags(4));

        end

    catch ME
        clear s;
        rethrow(ME);
    end

    clear s;

    observationEnd = captureDuration;

else

    error('Netinkamas mode.');

end

%% 6. ISSAUGOME PIRMINIUS DUOMENIS

serialData = table( ...
    receivedAt, ...
    states(:,1), ...
    states(:,2), ...
    states(:,3), ...
    states(:,4), ...
    'VariableNames', { ...
        'ReceivedAt','DoorOpen', ...
        'UnlockCommand','GreenLED','RedLED'});

timestamp = datestr(now,'yyyymmdd_HHMMSS_FFF');

captureFile = fullfile(pwd, ...
    ['NFC_USB_Bidirectional_Capture_' ...
    timestamp '.mat']);

save(captureFile, ...
    'serialData','elapsedTime', ...
    'rawLines','rawTimes', ...
    'sentCommands','sentTimes', ...
    'validCount','ignoredCount', ...
    'commandSent','mode','observationEnd');

fprintf('\n===== USB SURINKIMO SUVESTINE =====\n');

fprintf('Tinkamu pranesimu: %d\n',validCount);
fprintf('Ignoruotu eiluciu: %d\n',ignoredCount);
fprintf('Komandu zurnale: %d\n',numel(sentCommands));

fprintf('Archyvas: %s\n',captureFile);

if validCount < 2
    warning('Nepakanka duomenu Stateflow analizei.');
    return;
end

%% 7. SIMULINK LAIKO PARUOSIMAS

% Laikas nuo pirmojo tinkamo pranesimo.
t0 = elapsedTime(1);
sampleTimesRaw = elapsedTime-t0;

ticks = round(sampleTimesRaw/dt);

[uniqueTicks,keepIdx] = unique(ticks,'last');

collisions = numel(ticks)-numel(uniqueTicks);

if collisions > 0
    warning('%d irasu sutapo viename dt zingsnyje.', ...
        collisions);
end

sampleTimes = double(uniqueTicks(:))*dt;
sampleValues = states(keepIdx,:);

assert(numel(sampleTimes)>=2, ...
    'Po laiko apvalinimo nepakanka irasu.');

usbSignal = timeseries( ...
    double(sampleValues),sampleTimes);

usbSignal = setinterpmethod(usbSignal,'zoh');

relativeEnd = max( ...
    observationEnd-t0,sampleTimes(end)+dt);

stopTime = ceil(relativeEnd/dt)*dt;

%% 8. STATEFLOW SIMULIACIJA

simInput = Simulink.SimulationInput(model);

simInput = simInput.setVariable( ...
    'usbSignal',usbSignal);

simInput = simInput.setModelParameter( ...
    'StartTime','0', ...
    'StopTime',num2str(stopTime), ...
    'SolverType','Fixed-step', ...
    'Solver','FixedStepDiscrete', ...
    'FixedStep',num2str(dt));

disp('Paleidziamas Stateflow Observer V2...');

simResult = sim(simInput);
v2Output = simResult.get('v2Output');

simTime = double(v2Output.Time(:));
raw = squeeze(double(v2Output.Data));

if size(raw,1)==numel(simTime) && size(raw,2)==11

    data = raw;

elseif size(raw,2)==numel(simTime) && size(raw,1)==11

    data = raw.';

else
    error('Netiketi V2 duomenu matmenys.');
end

%% 9. USB PRANESIMU PASENIMAS

lastMessage = NaN(size(simTime));

for i = 1:numel(simTime)

    idx = find( ...
        sampleTimesRaw <= simTime(i)+1e-9, ...
        1,'last');

    if ~isempty(idx)
        lastMessage(i) = sampleTimesRaw(idx);
    end
end

messageAge = simTime-lastMessage;

communicationLost = ...
    isnan(lastMessage) | ...
    (messageAge > communicationTimeout);

dataFresh = ~communicationLost;

%% 10. DIAGNOSTIKOS SUVESTINE

diagnosticNames = [ ...
    "Open While Locked"
    "Door Open Too Long"
    "Relock Overdue"
];

diagnosticChannels = [6 7 8];

episodeCounts = zeros(3,1);

for k = 1:3

    active = ...
        (data(:,diagnosticChannels(k))>0.5) & ...
        dataFresh;

    episodeCounts(k) = sum( ...
        diff([false;active])==1);

end

diagnosticTable = table( ...
    diagnosticNames,episodeCounts, ...
    'VariableNames', ...
    {'Diagnostic','EpisodeCount'});

fprintf('\n===== DVIKRYPTIS USB DIGITAL TWIN =====\n');

fprintf('Rezimas: %s\n',mode);
fprintf('Tinkami pranesimai: %d\n',validCount);
fprintf('Siustu komandu: %d\n',numel(sentCommands));

fprintf('Rysio pasenimas aptiktas: %d\n', ...
    any(communicationLost));

disp(diagnosticTable);

%% 11. GRAFIKAI

figure('Name','NFC Bidirectional Digital Twin');

tiledlayout(4,1);

nexttile;
stairs(simTime,data(:,1),'LineWidth',1.3);
hold on;
stairs(simTime,data(:,2),'LineWidth',1.3);
ylabel('0 / 1');
title('Durys ir spynos komanda');
legend('Door','Unlock');
ylim([-0.2 1.2]);
grid on;

nexttile;
stairs(simTime,data(:,3),'LineWidth',1.2);
hold on;
stairs(simTime,data(:,4),'LineWidth',1.2);
ylabel('0 / 1');
title('LED indikatoriai');
legend('Green','Red');
ylim([-0.2 1.2]);
grid on;

nexttile;
stairs(simTime,data(:,6),'LineWidth',1.2);
hold on;
stairs(simTime,data(:,7),'LineWidth',1.2);
stairs(simTime,data(:,8),'LineWidth',1.2);
ylabel('0 / 1');
title('Stateflow diagnostika');
legend('Open Locked','Door Too Long','Relock Overdue');
ylim([-0.2 1.2]);
grid on;

nexttile;
stairs(simTime,double(communicationLost), ...
    'LineWidth',1.3);
ylabel('0 / 1');
xlabel('Laikas nuo pirmo tinkamo pranesimo (s)');
title('USB pranesimu pasenimas');
ylim([-0.2 1.2]);
grid on;

%% 12. GALUTINIS ARCHYVAS

resultFile = fullfile(pwd, ...
    ['NFC_USB_Bidirectional_Result_' ...
    timestamp '.mat']);

save(resultFile, ...
    'v2Output','diagnosticTable', ...
    'communicationLost','dataFresh', ...
    'messageAge','sampleTimes', ...
    'sampleValues','sentCommands', ...
    'sentTimes','captureFile','mode');

fprintf('\nAnalizes failas:\n%s\n',resultFile);

disp('DVIKRYPTIS USB BANDYMAS BAIGTAS.');

%% 13. USB [twin] DEKODERIS

function [ok,flags] = decodeTwinFrame(line)

    ok = false;
    flags = zeros(1,4);

    line = char(line);

    % Saliname CR/LF, bet ne UID tarpus.
    line = regexprep(line,'[\r\n]+$','');

    tokens = regexp(line, ...
        '^\[twin\] ([01]{4}) ([0-9A-Fa-f ]{14})$', ...
        'tokens','once');

    if isempty(tokens)
        return;
    end

    uidField = tokens{2};
    uid = strtrim(uidField);

    if ~isempty(uid) && ...
            isempty(regexp(uid, ...
            '^(?:[0-9A-Fa-f]{8}|[0-9A-Fa-f]{14})$', ...
            'once'))
        return;
    end

    expectedField = [uid repmat(' ',1,14-numel(uid))];

    if ~strcmp(uidField,expectedField)
        return;
    end

    flags = double(tokens{1})-48;
    ok = true;

end
