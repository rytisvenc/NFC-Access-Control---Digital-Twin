
%% NFC DIGITAL TWIN - OBSERVER V2 TESTAI
% MATLAB R2026b
%
% Tikrina jau sukurta NFC_USB_Observer_V2.slx.
% Modelio nekeicia ir neperkuria.
% ESP32 ir papildomu toolbox nereikia.

clc;

model = 'NFC_USB_Observer_V2';
dt = 0.1;

load_system(model);

%% 1. TESTU APRAŠYMAI
%
% Probe stulpeliai:
% [laikas, OpenLocked, OpenTooLong, RelockLate, TimerExpired]
%
% Tarpiniai laikai parinkti toliau nuo
% tiksliai pasikeicianciu signalu ribu.

tests = struct([]);

% TESTAS 1: normalus duru atidarymas ir uzrakinimas
tests(1).Name = "Normalus veikimas";
tests(1).T = [0;1;2;4;5;7];
tests(1).D = [0;0;1;0;0;0];
tests(1).L = [0;1;1;1;0;0];
tests(1).G = [0;1;0;0;0;0];
tests(1).R = zeros(6,1);
tests(1).Probe = [
    3.0  0 0 0 0
    6.5  0 0 0 0
];

% TESTAS 2: durys ilgai atidarytos,
% po ju uzdarymo uzrakinimas veluoja
tests(2).Name = "Ilgai atidarytos ir veluojantis uzrakinimas";
tests(2).T = [0;1;2;8;9;10];
tests(2).D = [0;0;1;0;0;0];
tests(2).L = [0;1;1;1;1;0];
tests(2).G = zeros(6,1);
tests(2).R = zeros(6,1);
tests(2).Probe = [
    4.0   0 0 0 0
    7.5   0 1 0 1
    8.5   0 0 1 1
    10.5  0 0 0 0
];

% TESTAS 3: durys atidaromos be atrakinimo
tests(3).Name = "Open While Locked";
tests(3).T = [0;1;2;4];
tests(3).D = [0;1;0;0];
tests(3).L = [0;0;0;0];
tests(3).G = zeros(4,1);
tests(3).R = zeros(4,1);
tests(3).Probe = [
    1.5  1 0 0 0
    2.5  0 0 0 0
];

% TESTAS 4: atrakinimo komanda lieka aktyvi
% ilgiau nei 5 s, nors durys uzdarytos
tests(4).Name = "Uzrakinimo velavimas";
tests(4).T = [0;1;7;8];
tests(4).D = zeros(4,1);
tests(4).L = [0;1;0;0];
tests(4).G = zeros(4,1);
tests(4).R = zeros(4,1);
tests(4).Probe = [
    5.5  0 0 0 0
    6.5  0 0 1 1
    7.5  0 0 0 0
];

% TESTAS 5: durys uzdaromos tik po
% 5 s, bet spyna uzrakinama laiku
tests(5).Name = "Uzdarymas po laikmacio ir laiku uzrakinama";
tests(5).T = [0;1;2;8;8.1;9];
tests(5).D = [0;0;1;0;0;0];
tests(5).L = [0;1;1;1;0;0];
tests(5).G = zeros(6,1);
tests(5).R = zeros(6,1);
tests(5).Probe = [
    7.5  0 1 0 1
    8.0  0 0 0 1
    8.2  0 0 0 0
];

% TESTAS 6: trumpas KY-032 impulsas
tests(6).Name = "Trumpas KY032 impulsas";
tests(6).T = [0;1;1.2;2];
tests(6).D = [0;1;0;0];
tests(6).L = zeros(4,1);
tests(6).G = zeros(4,1);
tests(6).R = zeros(4,1);
tests(6).Probe = [
    1.1  1 0 0 0
    1.4  0 0 0 0
];

% TESTAS 7: LED pasikeitimai be duru anomaliju
tests(7).Name = "LED indikaciju pasikeitimai";
tests(7).T = [0;1;2;3;4];
tests(7).D = zeros(5,1);
tests(7).L = [0;1;1;0;0];
tests(7).G = [0;1;0;0;0];
tests(7).R = [0;0;0;1;0];
tests(7).Probe = [
    1.5  0 0 0 0
    3.5  0 0 0 0
];

%% 2. PALEIDZIAME TESTUS

N = numel(tests);

testNames = strings(N,1);
diagnosticPass = false(N,1);
stateflowPass = false(N,1);
signalPass = false(N,1);
overallPass = false(N,1);

testResults = struct([]);

fprintf('\n===== AUTOMATINIAI OBSERVER V2 TESTAI =====\n');

for k = 1:N

    tc = tests(k);
    testNames(k) = tc.Name;

    fprintf('\nTESTAS %d: %s\n',k,tc.Name);

    %% Ivesties signalai

    values = double([tc.D tc.L tc.G tc.R]);

    assert(all(ismember(values(:),[0 1])), ...
        'Ivesties signalai turi buti dvejetainiai.');

    assert(all(diff(tc.T) > 0), ...
        'Netinkami bandymo laiko intervalai.');

    usbSignal = timeseries(values,tc.T);
    usbSignal = setinterpmethod(usbSignal,'zoh');

    stopTime = max(tc.T(end),max(tc.Probe(:,1))) + 1;

    %% Simulink simuliacija

    simInput = Simulink.SimulationInput(model);

    simInput = simInput.setVariable( ...
        'usbSignal',usbSignal);

    simInput = simInput.setModelParameter( ...
        'StartTime','0', ...
        'StopTime',num2str(stopTime), ...
        'SolverType','Fixed-step', ...
        'Solver','FixedStepDiscrete', ...
        'FixedStep',num2str(dt));

    simResult = sim(simInput);

    outputTS = simResult.get('v2Output');

    tt = double(outputTS.Time(:));
    raw = squeeze(double(outputTS.Data));

    if size(raw,1) == numel(tt) && size(raw,2) == 11
        data = raw;
    elseif size(raw,2) == numel(tt) && size(raw,1) == 11
        data = raw.';
    else
        error('Netiketi V2 isvesties matmenys.');
    end

    %% Tikriname signalu reiksmes

    binaryChannels = [1 2 3 4 6 7 8 11];

    signalPass(k) = ...
        all(ismember(data(:,binaryChannels),[0 1]),'all') && ...
        all(ismember(data(:,5),[0 1 2])) && ...
        all(data(:,9) >= 0) && ...
        all(data(:,10) >= 0);

    % OpenWhileLocked turi atitikti D=1, L=0.
    ruleMatches = all( ...
        (data(:,6)>0.5) == ...
        ((data(:,1)>0.5) & (data(:,2)<0.5)));

    signalPass(k) = signalPass(k) && ruleMatches;

    %% Tikriname numatytus momentus

    diagnosticMatches = true;
    stateMatches = true;

    for j = 1:size(tc.Probe,1)

        probeTime = tc.Probe(j,1);

        [distance,idx] = min(abs(tt-probeTime));

        if distance > dt/2 + 1e-6
            error('Nerastas tikrinimo laikas %.3f s.', ...
                probeTime);
        end

        actual = data(idx,[6 7 8 11]);
        expected = tc.Probe(j,2:5);

        match = all(actual == expected);

        if ~match

            diagnosticMatches = false;

            fprintf('  Neatitikimas ties %.2f s\n', ...
                probeTime);

            fprintf('  Tiketina: [%s]\n', ...
                num2str(expected));

            fprintf('  Gauta:    [%s]\n', ...
                num2str(actual));
        end

        % Patikriname Stateflow duru busena
        % pagal tuo metu galiojancia D reiksme.

        inputIndex = find(tc.T <= probeTime+1e-8, ...
            1,'last');

        expectedDoor = tc.D(inputIndex);
        expectedState = expectedDoor + 1;

        if data(idx,5) ~= expectedState

            stateMatches = false;

            fprintf( ...
                '  Stateflow neatitikimas ties %.2f s\n', ...
                probeTime);
        end

    end

    diagnosticPass(k) = diagnosticMatches;
    stateflowPass(k) = stateMatches;

    overallPass(k) = ...
        signalPass(k) && ...
        diagnosticPass(k) && ...
        stateflowPass(k);

    %% Rodome rezultata

    fprintf('Diagnostikos patikra: %d\n', ...
        diagnosticPass(k));

    fprintf('Stateflow patikra: %d\n', ...
        stateflowPass(k));

    fprintf('Signalu patikra: %d\n', ...
        signalPass(k));

    if overallPass(k)
        disp('REZULTATAS: PASS');
    else
        disp('REZULTATAS: FAIL');
    end

    %% Issaugome bandymo duomenis

    testResults(k).Name = tc.Name;
    testResults(k).Time = tt;
    testResults(k).Data = data;
    testResults(k).Passed = overallPass(k);
    testResults(k).Probes = tc.Probe;

end

%% 3. GALUTINE SUVESTINE

summaryTable = table( ...
    testNames, ...
    diagnosticPass, ...
    stateflowPass, ...
    signalPass, ...
    overallPass, ...
    'VariableNames', { ...
        'Scenario', ...
        'DiagnosticPass', ...
        'StateflowPass', ...
        'SignalPass', ...
        'OverallPass'});

fprintf('\n===== V2 TESTU SUVESTINE =====\n');

disp(summaryTable);

passed = sum(overallPass);

fprintf('Sekmingi testai: %d / %d\n',passed,N);

%% 4. ISSAUGOME REZULTATUS

% Kiekvienam paleidimui atskiras failas.
timestamp = char(datetime('now', ...
    'Format','yyyyMMdd_HHmmss_SSS'));

resultFile = fullfile( ...
    pwd,['NFC_USB_Observer_V2_Tests_' ...
    timestamp '.mat']);

save(resultFile, ...
    'summaryTable', ...
    'testResults', ...
    'tests', ...
    'dt');

fprintf('\nRezultatai issaugoti:\n%s\n',resultFile);

if passed == N

    disp(' ');
    disp('VISI V2 TESTAI PRAEJO!');

else

    warning('Kai kurie V2 testai nepraejo.');
end
