function nfc_twin_control_panel
% NFC Digital Twin - interactive USB control panel
% MATLAB R2026b, Simulink + Stateflow; no Instrument Control Toolbox.
% DEMO: simulated USB frames / virtual authorization.
% LIVE: one serialport, send 'tap UID', receive '[twin] DLGR UID'.
% Observer V2 analysis runs AFTER data collection (not a real-time Simulink twin).
% Status icons: 8 PNG files in nfc_twin_images beside this .m file.
%
% Start with: nfc_twin_control_panel

model = 'NFC_USB_Observer_V2';
baudRate = 115200;
dt = 0.1;
commTimeout = 3.0;
knownDemoUID = "04A1B2C3"; % SIMULATED authorized UID ONLY.

portObj = [];
uiTimer = [];
connected = false;
closing = false; % Prevent callbacks while the window is being destroyed.
modeNow = "demo";
clockStart = [];
lastFrameTime = NaN;
lastShownAge = -1;
flags = [0 0 0 0];
demoUnlockAt = NaN;
demoRedUntil = NaN;
demoLastHeartbeat = -Inf;
demoCurrentUID = "";

rawLines = strings(0,1);
rawTimes = zeros(0,1);
receivedAt = NaT(0,1,'TimeZone','UTC');
elapsedTime = zeros(0,1);
states = zeros(0,4);
uids = strings(0,1);
sentCommands = strings(0,1);
sentTimes = zeros(0,1);
validCount = 0;
ignoredCount = 0;
latestCapture = "";

% Paveiksleliu katalogas yra SALIA sio .m failo (ne MATLAB pwd).
scriptDir = fileparts(mfilename('fullpath'));
imageDir = fullfile(scriptDir,'nfc_twin_images');
iconFiles = { ...
    'door_closed.png', 'door_open.png'; ...
    'lock_closed.png', 'lock_open.png'; ...
    'green_off.png', 'green_on.png'; ...
    'red_off.png', 'red_on.png'};
% Be paveiksleliu programa vis tiek pasileis su neutraliu fonu.
placeholderFile = fullfile(tempdir,'nfc_twin_image_placeholder.png');
if ~isfile(placeholderFile)
    placeholder = uint8(245*ones(64,64,3));
    placeholder(17:48,17:48,:) = 220;
    imwrite(placeholder,placeholderFile);
end
imageControls = cell(1,4);

fig = uifigure('Name','NFC Digital Twin - USB Control', ...
    'Position',[110 40 1060 850], 'Color',[0.975 0.98 0.99]);
fig.CloseRequestFcn = @onClose;

uilabel(fig,'Text','NFC skaitmeninio dvynio valdymas', ...
    'Position',[24 801 510 34],'FontSize',21,'FontWeight','bold');
uilabel(fig,'Text','DEMO: sintetine autorizacija | LIVE: tikras ESP32 USB', ...
    'Position',[25 777 620 23],'FontSize',12);

uilabel(fig,'Text','Režimas', 'Position',[26 728 85 22]);
modeDrop = uidropdown(fig,'Items',{'demo','live'}, ...
    'Value','demo','Position',[92 726 98 27]);
uilabel(fig,'Text','COM', 'Position',[210 728 38 22]);
portField = uieditfield(fig,'text','Value','COM5', ...
    'Position',[248 726 90 27]);
connectButton = uibutton(fig,'push','Text','Prijungti / pradėti', ...
    'Position',[356 724 160 32],'ButtonPushedFcn',@onConnect);
disconnectButton = uibutton(fig,'push','Text','Stabdyti', ...
    'Position',[527 724 100 32],'Enable','off', ...
    'ButtonPushedFcn',@onDisconnect);
connectionLabel = uilabel(fig,'Text','Neprijungta', ...
    'Position',[647 727 390 26],'FontWeight','bold');

uilabel(fig,'Text','Kortelės UID (8 arba 14 HEX simbolių)', ...
    'Position',[26 670 400 23]);
uidField = uieditfield(fig,'text','Value',char(knownDemoUID), ...
    'Position',[26 633 260 34],'FontSize',15);
sendButton = uibutton(fig,'push','Text','Imituoti NFC prilietimą', ...
    'Position',[304 632 220 35],'Enable','off', ...
    'ButtonPushedFcn',@onTap);
doorButton = uibutton(fig,'push','Text','DEMO: atidaryti / uždaryti duris', ...
    'Position',[542 632 255 35],'Enable','off', ...
    'ButtonPushedFcn',@onToggleDoor);

panel = uipanel(fig,'Title','Naujausia ESP32 būsena', ...
    'Position',[24 496 1010 107]);
stateLabel = uilabel(panel,'Text','D=?    L=?    G=?    R=?', ...
    'Position',[20 40 540 36],'FontSize',24,'FontWeight','bold');
freshLabel = uilabel(panel,'Text','Dar negauta duomenų', ...
    'Position',[568 40 420 30],'FontSize',14);
countLabel = uilabel(panel,'Text','Pranešimų: 0 | Ignoruota: 0 | Komandų: 0', ...
    'Position',[20 12 780 24],'FontSize',12);

% Paveiksleliai isdestyti PO skaiciu D/L/G/R.
imagePanel = uipanel(fig,'Title','Vizualios busenos', ...
    'Position',[24 337 1010 151]);
iconPositions = [65 15 136 110; ...
                 310 15 136 110; ...
                 555 15 136 110; ...
                 800 15 136 110];
for k = 1:4
    imageControls{k} = uiimage(imagePanel, ...
        'ImageSource',placeholderFile, ...
        'ScaleMethod','fit', ...
        'Position',iconPositions(k,:));
end

uilabel(fig,'Text','Gautų / siunčiamų pranešimų žurnalas', ...
    'Position',[26 307 520 25],'FontWeight','bold');
logArea = uitextarea(fig,'Editable','off', ...
    'Position',[24 92 1010 211], 'Value',{'Atidarykite DEMO arba LIVE ryšį.'});

saveButton = uibutton(fig,'push','Text','Išsaugoti bandymą', ...
    'Position',[24 37 190 39],'ButtonPushedFcn',@onSave);
analyzeButton = uibutton(fig,'push','Text','Analizuoti su Observer V2', ...
    'Position',[233 37 245 39],'ButtonPushedFcn',@onAnalyze);
uilabel(fig,'Text','LIVE: kiekvienas tap siunčiamas tik į laboratorinį ESP32.', ...
    'Position',[492 42 540 25],'FontSize',11);

appendLog('Langas parengtas. Pasirinkite DEMO ir spauskite Prijungti / pradėti.');
missingIcons = strings(0,1);
for fileIdx = 1:numel(iconFiles)
    if ~isfile(fullfile(imageDir,iconFiles{fileIdx}))
        missingIcons(end+1,1) = string(iconFiles{fileIdx});
    end
end
if ~isempty(missingIcons)
    appendLog(sprintf('Paveiksleliu truksta: %d/8. Ideskit PNG i %s', ...
        numel(missingIcons),imageDir));
end

    function onConnect(~,~)
        if closing || connected, return; end
        modeNow = string(modeDrop.Value);
        if modeNow == "live"
            portName = strtrim(string(portField.Value));
            ports = string(serialportlist('available'));
            if ~any(strcmpi(ports,portName))
                uialert(fig,"COM prievadas nerastas ar uzimtas. Laisvi: " + ...
                    strjoin(ports,', '),'USB neprieinamas');
                return
            end
            try
                portObj = serialport(portName,baudRate,'Timeout',0.5);
                configureTerminator(portObj,'LF');
                flush(portObj,'input');
                configureCallback(portObj,'terminator',@onSerialLine);
            catch ME
                portObj = [];
                uialert(fig,ME.message,'Nepavyko prijungti');
                return
            end
        end
        resetCapture();
        clockStart = tic;
        connected = true;
        modeDrop.Enable = 'off';
        portField.Enable = 'off';
        connectButton.Enable = 'off';
        disconnectButton.Enable = 'on';
        sendButton.Enable = 'on';
        if modeNow == "demo", doorButton.Enable = 'on'; end
        connectionLabel.Text = upper(char(modeNow)) + " | prijungta";
        if modeNow == "demo"
            demoLastHeartbeat = -Inf;
            demoCurrentUID = "";
            flags = [0 0 0 0];
            demoUnlockAt = NaN;
            demoRedUntil = NaN;
            acceptLine(makeTwinLine(flags,demoCurrentUID),0);
        end
        try
            uiTimer = timer('ExecutionMode','fixedSpacing', ...
                'Period',0.2,'BusyMode','drop', ...
                'TimerFcn',@onTimer, ...
                'ErrorFcn',@onTimerError);
            start(uiTimer);
        catch ME
            appendLog("Laikmacio klaida: " + string(ME.message));
            onDisconnect([],[]);
            return
        end
        appendLog("Pradetas " + upper(modeNow) + " bandymas.");
    end

    function onTap(~,~)
        if closing, return; end
        uid = upper(strtrim(string(uidField.Value)));
        if isempty(regexp(char(uid),'^(?:[0-9A-F]{8}|[0-9A-F]{14})$', 'once'))
            uialert(fig,'UID turi sudaryti 8 arba 14 HEX simboliu.','Neteisingas UID');
            return
        end
        if ~connected
            uialert(fig,'Pirmiausia prijunkite DEMO ar LIVE.','Neprijungta');
            return
        end
        command = "tap " + uid;
        if modeNow == "live"
            choice = uiconfirm(fig, ...
                "Issiusti " + command + " i ESP32?", ...
                'Patvirtinkite NFC bandyma', ...
                'Options',{'Siųsti','Atšaukti'}, ...
                'DefaultOption',2,'CancelOption',2);
            if ~strcmp(choice,'Siųsti'), return; end
            try
                writeline(portObj,command);
            catch ME
                appendLog("TX KLAIDA: " + string(ME.message));
                uialert(fig,ME.message,'Komanda neissiusta');
                return
            end
        end
        t = toc(clockStart);
        sentCommands(end+1,1) = command;
        sentTimes(end+1,1) = t;
        appendLog(sprintf('TX %7.2f s  %s',t,char(command)));
        if modeNow == "demo"
            demoCurrentUID = uid;
            flags(3:4) = [0 0];
            if uid == knownDemoUID
                flags(2) = 1;
                flags(3) = 1;
                demoUnlockAt = t;
                demoRedUntil = NaN;
                appendLog('DEMO: UID laikomas autorizuotu (tik imitacija).');
            else
                flags(4) = 1;
                demoRedUntil = t + 1;
                appendLog('DEMO: UID laikomas neautorizuotu (tik imitacija).');
            end
            acceptLine(makeTwinLine(flags,demoCurrentUID),t);
        end
        refreshCounters();
    end

    function onToggleDoor(~,~)
        if closing || ~connected || modeNow ~= "demo", return; end
        flags(1) = 1 - flags(1);
        acceptLine(makeTwinLine(flags,demoCurrentUID),toc(clockStart));
    end

    function onSerialLine(src,~)
        if closing || ~connected, return; end
        try
            line = string(readline(src));
            acceptLine(line,toc(clockStart));
        catch ME
            if connected
                appendLog("RX KLAIDA: " + string(ME.message));
            end
        end
    end

    function onTimer(~,~)
        if closing || ~connected || ~isvalid(fig), return; end
        try
            t = toc(clockStart);
            if modeNow == "demo"
                changed = false;
                if ~isnan(demoRedUntil) && t >= demoRedUntil
                    flags(4) = 0;
                    demoRedUntil = NaN;
                    changed = true;
                end
                % Demo auto-relock: only if door is closed.
                if ~isnan(demoUnlockAt) && t >= demoUnlockAt+5 && flags(1)==0
                    flags(2:3) = [0 0];
                    demoUnlockAt = NaN;
                    changed = true;
                end
                if changed || (t-demoLastHeartbeat >= 1)
                    acceptLine(makeTwinLine(flags,demoCurrentUID),t);
                    demoLastHeartbeat = t;
                end
            end
            updateFreshness(t);
        catch ME
            appendLog("UI TIMER: " + string(ME.message));
        end
    end

    function onTimerError(~,event)
        if closing, return; end
        try
            appendLog("Laikmacio klaida: " + string(event.Data.Message));
        catch
            appendLog('Nezinoma laikmacio klaida.');
        end
    end

    function acceptLine(line,t)
        if closing, return; end
        line = string(regexprep(char(line),'[\r\n]+$',''));
        rawLines(end+1,1) = line;
        rawTimes(end+1,1) = t;
        [ok,newFlags,uid] = decodeLine(line);
        if ~ok
            ignoredCount = ignoredCount + 1;
            appendLog(sprintf('IGN %7.2f s  %s',t,char(line)));
            refreshCounters();
            return
        end
        flags = newFlags;
        validCount = validCount + 1;
        elapsedTime(end+1,1) = t;
        receivedAt(end+1,1) = datetime('now','TimeZone','UTC');
        states(end+1,:) = flags;
        uids(end+1,1) = uid;
        lastFrameTime = t;
        appendLog(sprintf('RX  %7.2f s  D=%d L=%d G=%d R=%d  UID=%s', ...
            t,flags(1),flags(2),flags(3),flags(4),char(uid)));
        stateLabel.Text = sprintf('D=%d    L=%d    G=%d    R=%d',flags);
        updateStateImages(flags);
        refreshCounters();
        updateFreshness(t);
    end

    function updateStateImages(currentFlags)
        % Kiekvienam D/L/G/R parenkamas vienas is dvieju PNG.
        % Jokiu papildomu busenos aprasymu nerodome.
        if closing, return; end
        for iconNo = 1:4
            col = 1 + double(currentFlags(iconNo) > 0.5);
            filename = fullfile(imageDir,iconFiles{iconNo,col});
            if ~isfile(filename)
                filename = placeholderFile;
            end
            imageControls{iconNo}.ImageSource = filename;
        end
    end

    function updateFreshness(t)
        if closing, return; end
        if isnan(lastFrameTime)
            freshLabel.Text = 'Laukiama pirmo [twin] pranesimo';
            freshLabel.FontColor = [0.65 0.4 0.1];
            return
        end
        age = max(0,t-lastFrameTime);
        if age > commTimeout
            freshLabel.Text = sprintf('PASENE duomenys (%.1f s)',age);
            freshLabel.FontColor = [0.75 0.15 0.12];
        else
            freshLabel.Text = sprintf('Duomenys sviezi (%.1f s)',age);
            freshLabel.FontColor = [0.12 0.52 0.27];
        end
        lastShownAge = age;
    end

    function refreshCounters()
        if closing, return; end
        countLabel.Text = sprintf('Pranesimu: %d | Ignoruota: %d | Komandu: %d', ...
            validCount,ignoredCount,numel(sentCommands));
    end

    function onDisconnect(~,~)
        if closing || ~connected, return; end
        connected = false;
        if ~isempty(uiTimer)
            try
                stop(uiTimer); delete(uiTimer);
            catch
            end
            uiTimer = [];
        end
        if ~isempty(portObj)
            try
                configureCallback(portObj,'off');
            catch
            end
            portObj = [];
        end
        modeDrop.Enable = 'on';
        portField.Enable = 'on';
        connectButton.Enable = 'on';
        disconnectButton.Enable = 'off';
        sendButton.Enable = 'off';
        doorButton.Enable = 'off';
        connectionLabel.Text = 'Neprijungta';
        appendLog('Bandymas sustabdytas. USB prievadas atlaisvintas.');
    end

    function onSave(~,~)
        if closing, return; end
        if isempty(clockStart)
            uialert(fig,'Dar nepradetas bandymas.','Nera duomenu'); return
        end
        if connected, observationEnd = toc(clockStart);
        elseif isempty(rawTimes), observationEnd = 0;
        else, observationEnd = max(rawTimes); end
        serialData = table(receivedAt,states(:,1),states(:,2), ...
            states(:,3),states(:,4),uids, ...
            'VariableNames',{'ReceivedAt','DoorOpen','UnlockCommand', ...
            'GreenLED','RedLED','UID'});
        stamp = datestr(now,'yyyymmdd_HHMMSS_FFF');
        captureFile = fullfile(pwd,['NFC_UI_Capture_' stamp '.mat']);
        captureMode = modeNow;
        try
            save(captureFile,'serialData','elapsedTime','rawLines', ...
                'rawTimes','sentCommands','sentTimes','validCount', ...
                'ignoredCount','captureMode','observationEnd','commTimeout');
            latestCapture = string(captureFile);
            appendLog("ISS AUGOTA: " + latestCapture);
            uialert(fig,"Failas: " + latestCapture,'Issaugota','Icon','success');
        catch ME
            uialert(fig,ME.message,'Saugojimo klaida');
        end
    end

    function onAnalyze(~,~)
        if closing, return; end
        if connected
            uialert(fig,'Pirmiausia sustabdykite surinkima, kad analize butu nuosekli.', ...
                'Vyksta surinkimas');
            return
        end
        if numel(elapsedTime)<2
            uialert(fig,'Reikia bent dvieju galiojanciu [twin] pranesimu.', ...
                'Per mazai duomenu'); return
        end
        if ~bdIsLoaded(model)
            try, load_system(model);
            catch ME
                uialert(fig,ME.message,'Simulink modelis nerastas'); return
            end
        end
        try
            t0 = elapsedTime(1);
            rawTime = elapsedTime-t0;
            ticks = round(rawTime/dt);
            [uniqueTicks,idx] = unique(ticks,'last');
            sampleTimes = double(uniqueTicks(:))*dt;
            sampleValues = states(idx,:);
            if numel(sampleTimes)<2
                error('Po laiko apvalinimo liko per mazai irasu.');
            end
            sig = timeseries(double(sampleValues),sampleTimes);
            sig = setinterpmethod(sig,'zoh');
            endTime = max(rawTimes(end),elapsedTime(end));
            stopTime = ceil(max(sampleTimes(end)+dt,endTime-t0)/dt)*dt;
            simInput = Simulink.SimulationInput(model);
            simInput = simInput.setVariable('usbSignal',sig);
            simInput = simInput.setModelParameter('StartTime','0', ...
                'StopTime',num2str(stopTime), ...
                'SolverType','Fixed-step', ...
                'Solver','FixedStepDiscrete','FixedStep',num2str(dt));
            result = sim(simInput);
            v2Output = result.get('v2Output');
            tt = double(v2Output.Time(:));
            r = squeeze(double(v2Output.Data));
            if size(r,1)==numel(tt) && size(r,2)==11
                d = r;
            elseif size(r,2)==numel(tt) && size(r,1)==11
                d = r.';
            else
                error('Netiketi Observer V2 kanalu matmenys.');
            end
            lastMessage = NaN(size(tt));
            for j=1:numel(tt)
                z = find(rawTime<=tt(j)+1e-9,1,'last');
                if ~isempty(z),lastMessage(j)=rawTime(z);end
            end
            messageAge = tt-lastMessage;
            communicationLost = isnan(lastMessage) | messageAge>commTimeout;
            dataFresh = ~communicationLost;
            diagnosticNames = ["Open While Locked";"Door Open Too Long";"Relock Overdue"];
            episodes = zeros(3,1);
            for j=1:3
                on = (d(:,j+5)>0.5) & dataFresh;
                episodes(j)=sum(diff([false;on])==1);
            end
            diagnosticTable = table(diagnosticNames,episodes, ...
                'VariableNames',{'Diagnostic','EpisodeCount'});
            stamp = datestr(now,'yyyymmdd_HHMMSS_FFF');
            resultFile = fullfile(pwd,['NFC_UI_V2_Result_' stamp '.mat']);
            save(resultFile,'v2Output','diagnosticTable', ...
                'communicationLost','dataFresh','messageAge', ...
                'sentCommands','sentTimes','sampleTimes','sampleValues');
            appendLog("OBSERVER V2 analize issaugota: " + string(resultFile));
            disp(diagnosticTable);
            figure('Name','NFC Observer V2 - capture replay');
            tiledlayout(3,1);
            nexttile; stairs(tt,d(:,1));hold on;stairs(tt,d(:,2));grid on;
            legend('Door','Unlock');title('Fizines busenos (arba DEMO)');
            nexttile;stairs(tt,d(:,6));hold on;stairs(tt,d(:,7)); ...
                stairs(tt,d(:,8));grid on;
            legend('Open Locked','Open Too Long','Relock Overdue');
            title('Diagnostika');
            nexttile; stairs(tt,double(communicationLost));grid on;
            title('USB pranesimu pasenimas');xlabel('Laikas (s)');
            uialert(fig,"Analize baigta. Failas: " + string(resultFile), ...
                'Observer V2','Icon','success');
        catch ME
            appendLog("ANALIZES KLAIDA: " + string(ME.message));
            uialert(fig,ME.message,'Analizes klaida');
        end
    end

    function resetCapture()
        rawLines = strings(0,1);rawTimes = zeros(0,1);
        receivedAt = NaT(0,1,'TimeZone','UTC');
        elapsedTime = zeros(0,1);states = zeros(0,4);uids = strings(0,1);
        sentCommands = strings(0,1);sentTimes = zeros(0,1);
        validCount = 0;ignoredCount = 0;
        lastFrameTime = NaN;lastShownAge = -1;
        latestCapture = "";
        stateLabel.Text = 'D=?    L=?    G=?    R=?';
        for iconNo=1:4
            imageControls{iconNo}.ImageSource = placeholderFile;
        end
        freshLabel.Text = 'Laukiama pranesimu';
        logArea.Value = {'Naujas bandymas'};
        refreshCounters();
    end

    function appendLog(msg)
        if closing || ~isvalid(fig),return;end
        old = string(logArea.Value);
        if numel(old)==1 && (old=="Atidarykite DEMO arba LIVE rysi." || old=="Naujas bandymas")
            old = strings(0,1);
        end
        allLines = [old(:);string(msg)];
        if numel(allLines)>160, allLines = allLines(end-159:end);end
        logArea.Value = cellstr(allLines);
        % Do not call drawnow from a GUI callback: it can re-enter onClose.
    end

    function onClose(~,~)
        % Close without UI updates or drawnow; block callback re-entry.
        if closing, return; end
        closing = true;
        connected = false;

        % Stop the MATLAB timer first, so it cannot update deleted controls.
        if ~isempty(uiTimer)
            try
                stop(uiTimer);
            catch
            end
            try
                delete(uiTimer);
            catch
            end
            uiTimer = [];
        end

        % Release the serialport (if LIVE is in use).
        if ~isempty(portObj)
            try
                configureCallback(portObj,'off');
            catch
            end
            portObj = [];
        end

        % Delete the figure directly, bypassing CloseRequestFcn recursion.
        try
            fig.CloseRequestFcn = '';
        catch
        end
        if isvalid(fig)
            delete(fig);
        end
    end
end

function line = makeTwinLine(flags,uid)
uid = upper(string(uid));
if strlength(uid)==0, uid = "";end
field = sprintf('%-14s',char(uid));
line = "[twin] " + string(sprintf('%d%d%d%d',flags)) + " " + string(field);
end

function [ok,flags,uid] = decodeLine(line)
ok = false;flags = zeros(1,4);uid = "";
s = regexprep(char(line),'[\r\n]+$','');
tokens = regexp(s,'^\[twin\] ([01]{4}) ([0-9A-Fa-f ]{14})$', ...
    'tokens','once');
if isempty(tokens),return;end
field = tokens{2};
uid = upper(string(strtrim(field)));
if ~(strlength(uid)==0 || ~isempty(regexp(char(uid), ...
        '^(?:[0-9A-F]{8}|[0-9A-F]{14})$','once')))
    return
end
if ~strcmp(field,sprintf('%-14s',char(uid))),return;end
flags = double(tokens{1})-48;
ok = true;
end
