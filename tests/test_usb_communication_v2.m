
%% NFC DIGITAL TWIN - USB COMMUNICATION TESTS V2
% MATLAB R2026b
%
% Tikrina 3 sekundziu pranesimu pasenimo taisykle.
%
% 1. Normalus USB srautas
% 2. USB pranesimai nutruksta
% 3. USB pranesimai atsikuria
%
% ESP32 nereikalingas.
% Simulink modeliai nekeičiami.
%
% SVARBU:
% Tai savarankiskas komunikacijos diagnostikos
% algoritminis testas, ne fizinio USB bandymas.

clc;

%% 1. PARAMETRAI

dt = 0.1;
communicationTimeout = 3.0;

tolerance = 1e-8;

%% 2. TESTU SCENARIJAI

tests = struct([]);

% TESTAS 1:
% Viskas veikia, pranesimai kas 1 sekunde.

tests(1).Name = "Normalus USB rysys";
tests(1).Messages = (0:7)';
tests(1).EndTime = 8;
tests(1).ExpectedIntervals = zeros(0,2);
tests(1).ExpectedRecovered = false;

% TESTAS 2:
% Paskutinis pranesimas t = 2 s.
% Tada daugiau nieko negauname.
%
% t = 5.0 s: amzius lygus 3 s, dar ne timeout
% t = 5.1 s: amzius > 3 s, timeout aktyvus

tests(2).Name = "USB pranesimai nutruksta";
tests(2).Messages = [0;1;2];
tests(2).EndTime = 8;
tests(2).ExpectedIntervals = [5.1 8.0];
tests(2).ExpectedRecovered = false;

% TESTAS 3:
% Pranesimai ties 0, 1, 2 s.
% Ilga pauze.
% Naujas pranesimas ties 7 s.
%
% Timeout turi dingti ties 7 s.

tests(3).Name = "USB rysys atsikuria";
tests(3).Messages = [0;1;2;7;8];
tests(3).EndTime = 9;
tests(3).ExpectedIntervals = [5.1 7.0];
tests(3).ExpectedRecovered = true;

%% 3. REZULTATU KAUPIKLIAI

N = numel(tests);

testNames = strings(N,1);

expectedEpisodes = zeros(N,1);
actualEpisodes = zeros(N,1);

intervalPass = false(N,1);
freshnessPass = false(N,1);
recoveryPass = false(N,1);
overallPass = false(N,1);

testResults = struct([]);

fprintf('\n');
fprintf('===== USB KOMUNIKACIJOS TESTAI V2 =====\n');

%% 4. VYKDOMI TESTAI

for k = 1:N

    tc = tests(k);

    testNames(k) = tc.Name;

    fprintf('\nTESTAS %d: %s\n',k,tc.Name);

    messageTimes = double(tc.Messages(:));

    assert(~isempty(messageTimes), ...
        'Scenarijuje nera pranesimu.');

    assert(all(diff(messageTimes)>0), ...
        'Pranesimu laikas turi dideti.');

    assert(tc.EndTime > messageTimes(end), ...
        'Bandymo pabaiga turi buti po pranesimu.');

    %% 4.1. Laiko tinklelis

    nSteps = round(tc.EndTime/dt);

    simTime = (0:nSteps)'*dt;

    %% 4.2. Paskutinio pranesimo laikas

    % Tas pats principas kaip run_usb_serial_twin_v2:
    %
    % Kiekvienam simuliacijos taskui
    % randame paskutinio gauto tinkamo
    % USB pranesimo laika.

    lastMessageTime = NaN(size(simTime));

    for i = 1:numel(simTime)

        idx = find( ...
            messageTimes <= simTime(i)+1e-9, ...
            1,'last');

        if ~isempty(idx)

            lastMessageTime(i) = ...
                messageTimes(idx);

        end
    end

    %% 4.3. Pranesimo amzius

    messageAge = simTime-lastMessageTime;

    %% 4.4. Rysio diagnostika

    communicationLost = ...
        isnan(lastMessageTime) | ...
        (messageAge > communicationTimeout);

    dataFresh = ~communicationLost;

    %% 4.5. Nustatome timeout intervalus

    active = communicationLost;

    startIdx = find( ...
        diff([false;active]) == 1);

    endIdx = find( ...
        diff([active;false]) == -1);

    startTimes = simTime(startIdx);

    endTimes = zeros(numel(endIdx),1);

    for j = 1:numel(endIdx)

        if endIdx(j) < numel(simTime)

            endTimes(j) = ...
                simTime(endIdx(j)+1);

        else

            % Sutrikimas tesiasi iki stebejimo
            % pabaigos; tikroji jo pabaiga
            % nezinoma.

            endTimes(j) = simTime(end);

        end
    end

    actualIntervals = [startTimes endTimes];

    %% 4.6. Palyginame su tiketinais intervalais

    expected = tc.ExpectedIntervals;

    expectedEpisodes(k) = size(expected,1);
    actualEpisodes(k) = size(actualIntervals,1);

    if size(expected,1) == size(actualIntervals,1)

        if isempty(expected)

            intervalPass(k) = true;

        else

            errorValues = abs( ...
                actualIntervals-expected);

            intervalPass(k) = ...
                all(errorValues(:)<=dt/2+tolerance);

        end

    end

    %% 4.7. Tikriname, ar duomenys sviezus

    freshnessPass(k) = ...
        all(dataFresh == ~communicationLost) && ...
        all(messageAge(~isnan(messageAge)) >= ...
            -tolerance);

    % Tikriname tikslias ribines reiksmes.
    % Pagal taisykle timeout yra aktyvus
    % tik tada, kai messageAge > 3 sekundes.

    for j = 1:numel(messageTimes)

        [dist,idx] = min( ...
            abs(simTime-messageTimes(j)));

        if dist <= tolerance

            % Gavus nauja pranesima,
            % rysys turi buti aktyvus.

            freshnessPass(k) = ...
                freshnessPass(k) && ...
                ~communicationLost(idx);

        end
    end

    %% 4.8. Tikriname rysio atsikurima

    recovered = false;

    for i = 2:numel(communicationLost)

        if communicationLost(i-1) && ...
                ~communicationLost(i)

            recovered = true;
            break;

        end
    end

    recoveryPass(k) = ...
        recovered == tc.ExpectedRecovered;

    %% 4.9. Papildoma ribos patikra

    if k == 2 || k == 3

        idx5 = find(abs(simTime-5.0)<tolerance, ...
            1,'first');

        idx51 = find(abs(simTime-5.1)<tolerance, ...
            1,'first');

        boundaryOK = ...
            ~communicationLost(idx5) && ...
            communicationLost(idx51);

        freshnessPass(k) = ...
            freshnessPass(k) && boundaryOK;

    end

    %% 4.10. Galutinis rezultatas

    overallPass(k) = ...
        intervalPass(k) && ...
        freshnessPass(k) && ...
        recoveryPass(k);

    fprintf('Tiketina timeout epizodu: %d\n', ...
        expectedEpisodes(k));

    fprintf('Aptikta timeout epizodu: %d\n', ...
        actualEpisodes(k));

    fprintf('Intervalu patikra: %d\n', ...
        intervalPass(k));

    fprintf('Duomenu sviezumo patikra: %d\n', ...
        freshnessPass(k));

    fprintf('Atsikurimo patikra: %d\n', ...
        recoveryPass(k));

    if overallPass(k)

        disp('REZULTATAS: PASS');

    else

        disp('REZULTATAS: FAIL');

    end

    if ~isempty(actualIntervals)

        intervalTable = array2table( ...
            actualIntervals, ...
            'VariableNames', ...
            {'StartSeconds','EndSeconds'});

        disp(intervalTable);

    end

    %% 4.11. Issaugome duomenis

    testResults(k).Name = tc.Name;
    testResults(k).Time = simTime;
    testResults(k).MessageTimes = messageTimes;

    testResults(k).MessageAge = messageAge;
    testResults(k).CommunicationLost = ...
        communicationLost;

    testResults(k).DataFresh = dataFresh;

    testResults(k).ExpectedIntervals = expected;
    testResults(k).ActualIntervals = ...
        actualIntervals;

    testResults(k).Recovered = recovered;
    testResults(k).Passed = overallPass(k);

end

%% 5. GALUTINE SUVESTINE

summaryTable = table( ...
    testNames, ...
    expectedEpisodes, ...
    actualEpisodes, ...
    intervalPass, ...
    freshnessPass, ...
    recoveryPass, ...
    overallPass, ...
    'VariableNames', { ...
        'Scenario', ...
        'ExpectedTimeouts', ...
        'ActualTimeouts', ...
        'IntervalPass', ...
        'FreshnessPass', ...
        'RecoveryPass', ...
        'OverallPass'});

fprintf('\n===== USB RYSIO TESTU SUVESTINE =====\n');

disp(summaryTable);

passed = sum(overallPass);

fprintf('Sekmingi testai: %d / %d\n', ...
    passed,N);

%% 6. GRAFIKAI

figure('Name','USB Communication Tests V2');

tiledlayout(N,1);

for k = 1:N

    nexttile;

    tt = testResults(k).Time;
    lost = testResults(k).CommunicationLost;

    stairs(tt,double(lost), ...
        'LineWidth',1.5);

    hold on;

    % Gautu pranesimu momentai
    messageTimes = testResults(k).MessageTimes;

    plot(messageTimes, ...
        zeros(size(messageTimes)), ...
        'o','MarkerSize',5);

    title(testResults(k).Name);

    ylabel('Timeout');

    ylim([-0.2 1.2]);

    xlim([0 tt(end)]);

    grid on;
end

xlabel('Laikas (s)');

%% 7. ISSAUGOME TESTU REZULTATUS

timestamp = datestr(now, ...
    'yyyymmdd_HHMMSS_FFF');

resultFile = fullfile( ...
    pwd, ...
    ['NFC_USB_Communication_Tests_' ...
    timestamp '.mat']);

save(resultFile, ...
    'summaryTable', ...
    'testResults', ...
    'tests', ...
    'dt', ...
    'communicationTimeout');

fprintf('\nRezultatai issaugoti:\n%s\n', ...
    resultFile);

if passed == N

    disp(' ');
    disp('VISI USB KOMUNIKACIJOS TESTAI PRAEJO!');

else

    warning('Kai kurie USB komunikacijos testai nepraejo.');

end
