function [dataDir,mEPSCDir,explicitStimulusDir,psthDir,placeCellDataDir] = getPaperDataDirs()
%GETPAPERDATADIRS Resolve local nSTAT paper data directories.
%   [dataDir,mEPSCDir,explicitStimulusDir,psthDir,placeCellDataDir] = ...
%       getPaperDataDirs()
%   returns absolute paths to the nSTAT data folders used by paper
%   examples, independent of the current working directory.
%
%   If the environment variable NSTAT_DATA_DIR is set, the data come from
%   the folder it names (see nSTAT_ExampleDataInfo). Otherwise the folders of
%   the toolbox and of the active editor file and the current folder are
%   searched, each with its parents, for the first complete `data` folder.
%
%   The data can be outside the toolbox. Do not derive the folder of the
%   code from dataDir; use fileparts(which('nSTAT_Install')).

candidateRoots = {};

thisFile = mfilename('fullpath');
if ~isempty(thisFile)
    candidateRoots = appendCandidateRoot(candidateRoots, fileparts(thisFile));
end

paperPath = which('nSTATPaperExamples');
if ~isempty(paperPath)
    candidateRoots = appendCandidateRoot(candidateRoots, fileparts(fileparts(paperPath)));
end

installPath = which('nSTAT_Install');
if ~isempty(installPath)
    candidateRoots = appendCandidateRoot(candidateRoots, fileparts(installPath));
end

try
    activeFile = matlab.desktop.editor.getActiveFilename;
catch ME %#ok<NASGU> % FIX: capture exception; editor API may be unavailable in non-desktop mode
    activeFile = '';
end
if ~isempty(activeFile)
    candidateRoots = appendCandidateRoot(candidateRoots, fileparts(fileparts(activeFile)));
end

candidateRoots = appendCandidateRoot(candidateRoots, pwd);

info = nSTAT_ExampleDataInfo(fileparts(thisFile));
for iRoot = 1:numel(candidateRoots)
    candidate = nSTAT_ExampleDataInfo(candidateRoots{iRoot});
    if candidate.isInstalled
        info = candidate;
        break;
    end
end

if ~info.isInstalled && info.isCustomDataDir
    error('getPaperDataDirs:MissingDataDir', ...
        ['The folder in NSTAT_DATA_DIR does not hold the complete nSTAT ', ...
         'example data: %s. Set the variable to the folder of a complete ', ...
         'copy, or clear it with setenv(''NSTAT_DATA_DIR'','''').'], ...
        info.dataDir);
elseif ~info.isInstalled
    error('getPaperDataDirs:MissingDataDir', ...
        ['Could not find the installed nSTAT example data package at %s. ', ...
         'Run nSTAT_Install(''DownloadExampleData'',true) to download and install it, ', ...
         'or set the environment variable NSTAT_DATA_DIR to the folder of a ', ...
         'copy that you already have.'], ...
        info.dataDir);
end

dataDir = info.dataDir;
mEPSCDir = fullfile(dataDir,'mEPSCs');
explicitStimulusDir = fullfile(dataDir,'Explicit Stimulus');
psthDir = fullfile(dataDir,'PSTH');
placeCellDataDir = fullfile(dataDir,'Place Cells');
end

function roots = appendCandidateRoot(roots, startDir)
if isempty(startDir)
    return;
end

thisDir = startDir;
while true
    if ~any(strcmp(roots, thisDir))
        roots{end+1} = thisDir; %#ok<AGROW>
    end
    parentDir = fileparts(thisDir);
    if strcmp(parentDir, thisDir)
        break;
    end
    thisDir = parentDir;
end
end
