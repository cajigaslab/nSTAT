classdef testExampleDataLocation < matlab.unittest.TestCase
    %TESTEXAMPLEDATALOCATION NSTAT_DATA_DIR and the search for the example data.
    %
    % The tests use small stand-in files in temporary folders. They never
    % download, and they never read or change the data folder of this copy.

    properties
        WorkDir
    end

    methods (TestMethodSetup)
        function setup(tc)
            tc.WorkDir = tempname();
            mkdir(tc.WorkDir);
            tc.addTeardown(@rmdir, tc.WorkDir, 's');
            entries = dir(tc.WorkDir);
            tc.WorkDir = entries(1).folder;

            % Teardown runs in reverse order: the folder goes last.
            tc.addTeardown(@path, path());
            tc.addTeardown(@cd, pwd());
            tc.addTeardown(@setenv, 'NSTAT_DATA_DIR', getenv('NSTAT_DATA_DIR'));
            setenv('NSTAT_DATA_DIR', '');
        end
    end

    methods (Test)
        function testDefaultIsTheToolboxFolder(tc)
            info = nSTAT_ExampleDataInfo(tc.WorkDir);
            tc.verifyEqual(info.dataDir, fullfile(tc.WorkDir, 'data'));
            tc.verifyFalse(info.isCustomDataDir);
            tc.verifyFalse(info.isInstalled);
        end

        function testVariableNamesTheDataFolder(tc)
            dataDir = fullfile(tc.WorkDir, 'a copy of the data');
            writeStandInData(dataDir);
            setenv('NSTAT_DATA_DIR', dataDir);

            info = nSTAT_ExampleDataInfo(fullfile(tc.WorkDir, 'toolbox'));
            tc.verifyEqual(info.dataDir, dataDir);
            tc.verifyEqual(info.rootDir, fullfile(tc.WorkDir, 'toolbox'), ...
                'The variable moves the data, not the toolbox.');
            tc.verifyTrue(info.isCustomDataDir);
            tc.verifyTrue(info.isInstalled);

            [found, mEPSCDir, stimulusDir, psthDir, placeCellDir] = getPaperDataDirs();
            tc.verifyEqual({found, mEPSCDir, stimulusDir, psthDir, placeCellDir}, ...
                [{dataDir}, fullfile(dataDir, ...
                {'mEPSCs', 'Explicit Stimulus', 'PSTH', 'Place Cells'})]);
        end

        function testVariableNamesTheParentFolder(tc)
            writeStandInData(fullfile(tc.WorkDir, 'data'));
            setenv('NSTAT_DATA_DIR', tc.WorkDir);
            tc.verifyEqual(getPaperDataDirs(), fullfile(tc.WorkDir, 'data'));
        end

        function testRelativeNameBecomesAbsolute(tc)
            % The examples change the current folder after this call.
            writeStandInData(fullfile(tc.WorkDir, 'data'));
            cd(tc.WorkDir);
            setenv('NSTAT_DATA_DIR', 'data');
            tc.verifyEqual(getPaperDataDirs(), fullfile(pwd, 'data'));
        end

        function testIncompleteFolderIsAnErrorNotAFallback(tc)
            % The current folder has a complete copy. Using it would hide
            % that the variable is wrong.
            writeStandInData(fullfile(tc.WorkDir, 'data'));
            cd(tc.WorkDir);
            emptyDir = fullfile(tc.WorkDir, 'empty');
            mkdir(emptyDir);

            for name = {emptyDir, fullfile(tc.WorkDir, 'does not exist')}
                setenv('NSTAT_DATA_DIR', name{1});
                message = errorMessage(tc, @getPaperDataDirs, ...
                    'getPaperDataDirs:MissingDataDir');
                tc.verifySubstring(message, 'NSTAT_DATA_DIR');
                tc.verifySubstring(message, name{1});
            end
        end

        function testIncompleteToolboxFolderIsPassedOver(tc)
            % A clone or release has data/README.md but not the data.
            toolboxDir = copyToolboxFunctions(tc, 'toolbox');
            writeStandInData(fullfile(tc.WorkDir, 'work', 'data'));
            cd(fullfile(tc.WorkDir, 'work'));

            dataDir = getPaperDataDirs();
            tc.verifyNotEqual(dataDir, fullfile(toolboxDir, 'data'));
            tc.verifyTrue(isfile(fullfile(dataDir, 'mEPSCs', 'epsc2.txt')));
        end

        function testCopyOnThePathIsNotTakenForAnotherFolder(tc)
            % The search ends at the root of the file system. There,
            % exist('/data/PSTH/Results.mat', 'file') is 2 if the MATLAB
            % path holds a folder that ends in data/PSTH and has the file.
            otherCopy = fullfile(tc.WorkDir, 'other');
            writeStandInData(fullfile(otherCopy, 'data'));
            addpath(genpath(otherCopy));
            root = tc.WorkDir;
            while ~strcmp(fileparts(root), root)
                root = fileparts(root);
            end
            info = nSTAT_ExampleDataInfo(root);
            tc.verifyEqual(info.isInstalled, all(isfile(info.requiredFiles)));
        end

        function testMissingDataNamesTheToolboxFolderAndBothRemedies(tc)
            tc.assumeEmpty(activeEditorFile(), ...
                'A file that is open in the editor can lead to a complete copy.');
            toolboxDir = copyToolboxFunctions(tc, 'toolbox');
            cd(tc.WorkDir);
            message = errorMessage(tc, @getPaperDataDirs, ...
                'getPaperDataDirs:MissingDataDir');
            tc.verifySubstring(message, fullfile(toolboxDir, 'data'));
            tc.verifySubstring(message, 'nSTAT_Install(''DownloadExampleData'',true)');
            tc.verifySubstring(message, 'NSTAT_DATA_DIR');
        end

        function testInstallerUsesTheNamedCopy(tc)
            toolboxDir = copyToolboxFunctions(tc, 'toolbox');
            dataDir = fullfile(tc.WorkDir, 'shared');
            writeStandInData(dataDir);
            setenv('NSTAT_DATA_DIR', dataDir);
            cd(toolboxDir);
            info = nSTAT_ExampleDataInfo(toolboxDir);
            tc.assertTrue(info.isInstalled, 'Stop here: ''always'' would download.');
            tc.verifyWarningFree(@() install('prompt'));
            tc.verifyWarningFree(@() install('always'));
            tc.verifyEqual(listFiles(fullfile(toolboxDir, 'data')), {'README.md'});
        end

        function testInstallerNeverDownloadsIntoTheNamedFolder(tc)
            toolboxDir = copyToolboxFunctions(tc, 'toolbox');
            sharedDir = fullfile(tc.WorkDir, 'shared');
            mkdir(sharedDir);
            setenv('NSTAT_DATA_DIR', sharedDir);
            cd(toolboxDir);
            % Stop if the first call does not refuse: 'always' would download.
            tc.assertWarning(@() install('never'), 'nSTAT:ExampleDataDirIncomplete');
            tc.verifyWarning(@() install('prompt'), 'nSTAT:ExampleDataDirIncomplete');
            tc.verifyError(@() install('always'), 'nSTAT:ExampleDataDirIncomplete');
            tc.verifyEmpty(listFiles(sharedDir));
            tc.verifyEqual(listFiles(fullfile(toolboxDir, 'data')), {'README.md'});
        end

        function testInstallerWorksFromAnotherFolder(tc)
            % It takes its own folders off the path before it looks for the
            % data. Only the copy under test may provide the functions.
            repoRoot = fileparts(which('nSTAT_Install'));
            toolboxDir = copyToolboxFunctions(tc, 'toolbox');
            cd(tc.WorkDir);
            if any(strcmp(strsplit(path(), pathsep), repoRoot))
                rmpath(repoRoot);
            end
            infoFile = fullfile(toolboxDir, 'nSTAT_ExampleDataInfo.m');
            tc.assertEqual(which('nSTAT_ExampleDataInfo', '-all'), {infoFile});
            tc.verifyWarning(@() install('never'), 'nSTAT:ExampleDataMissing');
            tc.verifyEqual(which('nSTAT_ExampleDataInfo'), infoFile);
        end

        function testDataFilesInHelpfilesAreNotLfsPointers(tc)
            % A copy made without Git LFS has a short text file in place of
            % each file that is stored there (see .gitattributes).
            helpDir = fullfile(fileparts(which('nSTAT_Install')), 'helpfiles');
            files = dir(fullfile(helpDir, '*.mat'));
            tc.assertNotEmpty(files);
            for iFile = 1:numel(files)
                content = fileread(fullfile(helpDir, files(iFile).name));
                tc.verifyTrue(startsWith(content, 'MATLAB'), files(iFile).name);
            end
        end

        function testExamplesDoNotTakeTheCodeFolderFromTheData(tc)
            % The examples change to the toolbox folder. If the data are
            % inside another copy of nSTAT, a folder taken from the data
            % would make that copy the current folder, and MATLAB would run
            % its classes in place of the ones on the path.
            repoRoot = fileparts(which('nSTAT_Install'));
            scripts = [dir(fullfile(repoRoot, 'examples', 'paper', 'example*.m')); ...
                dir(fullfile(repoRoot, 'helpfiles', 'nSTATPaperExamples.m'))];
            tc.assertNumElements(scripts, 6);
            for iScript = 1:numel(scripts)
                source = fileread(fullfile(scripts(iScript).folder, scripts(iScript).name));
                tc.verifyFalse(contains(source, 'fileparts(dataDir)'), scripts(iScript).name);
            end
        end
    end
end

function writeStandInData(dataDir)
% One small file for each one that a complete copy must have.
info = nSTAT_ExampleDataInfo(fileparts(dataDir));
for iFile = 1:numel(info.requiredFiles)
    target = fullfile(dataDir, extractAfter(info.requiredFiles{iFile}, [info.dataDir filesep]));
    if ~isfolder(fileparts(target))
        mkdir(fileparts(target));
    end
    writeText(target, 'stand-in');
end
end

function toolboxDir = copyToolboxFunctions(tc, name)
% A toolbox without the data, first on the path.
toolboxDir = fullfile(tc.WorkDir, name);
mkdir(fullfile(toolboxDir, 'helpfiles'));
mkdir(fullfile(toolboxDir, 'data'));
writeText(fullfile(toolboxDir, 'data', 'README.md'), 'No data here.');
for file = {'getPaperDataDirs.m', 'nSTAT_ExampleDataInfo.m', 'nSTAT_Install.m'}
    copyfile(which(file{1}), toolboxDir);
end
writeText(fullfile(toolboxDir, 'helpfiles', 'nSTATPaperExamples.m'), '% stand-in');
addpath(toolboxDir, fullfile(toolboxDir, 'helpfiles'), '-begin');
tc.assertEqual(which('nSTAT_Install'), fullfile(toolboxDir, 'nSTAT_Install.m'));
tc.assertEqual(which('getPaperDataDirs'), fullfile(toolboxDir, 'getPaperDataDirs.m'));
end

function install(mode)
nSTAT_Install('DownloadExampleData', mode, 'RebuildDocSearch', false, 'SavePath', false);
end

function message = errorMessage(tc, fcn, identifier)
message = '';
try
    fcn();
catch ME
    tc.verifyEqual(ME.identifier, identifier);
    message = ME.message;
end
tc.verifyNotEmpty(message, 'Expected an error.');
end

function names = listFiles(folder)
entries = dir(folder);
names = {entries(~[entries.isdir]).name};
end

function writeText(filePath, text)
fid = fopen(filePath, 'w');
assert(fid > 0, 'Could not write %s', filePath);
fprintf(fid, '%s\n', text);
fclose(fid);
end

function file = activeEditorFile()
file = '';
try
    file = matlab.desktop.editor.getActiveFilename;
catch
    % No editor, as in a batch run.
end
end
