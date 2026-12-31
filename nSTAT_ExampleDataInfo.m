function info = nSTAT_ExampleDataInfo(rootDir)
%NSTAT_EXAMPLEDATAINFO Describe the external nSTAT example data package.
%
% Syntax:
%   info = nSTAT_ExampleDataInfo()
%   info = nSTAT_ExampleDataInfo(rootDir)
%
% Input:
%   rootDir - Absolute path to the nSTAT repository root. If omitted, the
%             function resolves the root from `nSTAT_Install.m`.
%
% Output:
%   info - Struct describing the external figshare dataset and the local
%          files that indicate a complete installation.
%
% The data are expected in the `data` folder of rootDir. To use a copy that
% is stored elsewhere, for example one that a lab shares, name its folder in
% the environment variable NSTAT_DATA_DIR:
%
%   setenv('NSTAT_DATA_DIR', '/path/to/nstat-example-data')
%
% The folder can be the one that holds `mEPSCs`, `PSTH` and `Place Cells`,
% or one that contains it as `data`. While the variable is set, info.dataDir
% is that folder for every rootDir, and info.isCustomDataDir is true.
% nSTAT-python reads the same variable.

if nargin < 1 || isempty(rootDir)
    installPath = which('nSTAT_Install');
    if isempty(installPath)
        error('nSTAT:ExampleData:MissingInstallPath', ...
            'Could not locate nSTAT_Install.m on the MATLAB path.');
    end
    rootDir = fileparts(installPath);
end

info = struct();
info.rootDir = rootDir;
[info.dataDir, info.isCustomDataDir] = resolveDataDir(rootDir);
info.figshareApiUrl = 'https://api.figshare.com/v2/articles/4834640';
info.figshareDoi = 'https://doi.org/10.6084/m9.figshare.4834640.v3';
info.paperDoi = 'https://doi.org/10.1016/j.jneumeth.2012.08.009';
info.requiredFiles = { ...
    fullfile(info.dataDir, 'mEPSCs', 'epsc2.txt')
    fullfile(info.dataDir, 'Explicit Stimulus', 'Dir3', 'Neuron1', 'Stim2', 'trngdataBis.mat')
    fullfile(info.dataDir, 'PSTH', 'Results.mat')
    fullfile(info.dataDir, 'Place Cells', 'PlaceCellDataAnimal1.mat')
    fullfile(info.dataDir, 'PlaceCellAnimal1Results.mat')
    fullfile(info.dataDir, 'SSGLMExampleData.mat')};
% Not exist(name, 'file'): it also searches the MATLAB path. If the path holds
% the data folders of an nSTAT, exist finds its data/PSTH/Results.mat for the
% name /data/PSTH/Results.mat.
info.isInstalled = all(isfile(info.requiredFiles));
end

function [dataDir, isCustom] = resolveDataDir(rootDir)
customDir = getenv('NSTAT_DATA_DIR');
isCustom = ~isempty(customDir);
if ~isCustom
    dataDir = fullfile(rootDir, 'data');
    return;
end

% Make a relative name or `~` absolute: the examples change the current
% folder after they ask for the data.
listing = dir(customDir);
if isfolder(customDir) && ~isempty(listing)
    customDir = listing(1).folder;
end

dataDir = customDir;
nestedDir = fullfile(customDir, 'data');
if ~isfolder(fullfile(customDir, 'mEPSCs')) && isfolder(nestedDir)
    dataDir = nestedDir;
end
end
