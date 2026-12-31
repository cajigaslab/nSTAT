function report = check_readme_figures(varargin)
%CHECK_README_FIGURES Verify docs/figures/ matches current code output.
%
% Syntax:
%   report = check_readme_figures
%   report = check_readme_figures('FailOnDrift', false, ...
%                                 'TinyThreshold', 0.5, ...
%                                 'Seed', 0)
%
% Description:
%   Regenerates the README paper-example gallery via build_paper_examples
%   into a temp directory, then pixel-diffs every produced PNG against the
%   corresponding committed file under docs/figures/. Classifies each
%   figure as IDENTICAL / TINY / SUBSTANTIVE / SHAPE_DIFFER / MISSING.
%
%   IDENTICAL   : byte-equal images.
%   TINY        : mean(|Delta|) < TinyThreshold (in [0,255] space).
%                 Captures anti-aliasing / font-rasterizer rounding.
%   SUBSTANTIVE : mean(|Delta|) >= TinyThreshold. Figure actually moved.
%   SHAPE_DIFFER: more than two pixels higher or wider. Images that differ
%                 by one or two pixels are cut to the same size first and
%                 counted in .numResized (see nstat.docs.compareFigurePair).
%
%   Errors with identifier nstat:readmeFigures:drift on SUBSTANTIVE drift
%   when FailOnDrift=true (default).
%
% Name-Value Options:
%   FailOnDrift          - Throw error on SUBSTANTIVE drift (default: true).
%                          NONDETERMINISTIC verdicts are always ignored by
%                          the gate even when FailOnDrift=true.
%   TinyThreshold        - mean |Delta| cutoff between TINY and SUBSTANTIVE
%                          (default: 0.5, matching the V3.1 MVP harness).
%   Seed                 - RNG seed passed to build_paper_examples
%                          (default: 0).
%   SandboxDir           - Use a pre-existing regen directory instead of
%                          running build_paper_examples again
%                          (default: '', i.e. regen).
%   NondeterministicFiles - Cellstr of <example>/<filename.png> entries
%                          whose SUBSTANTIVE drift is reclassified as
%                          NONDETERMINISTIC (informational, not a gate
%                          failure). Default is the empirically-determined
%                          set for Example 03 (multi-threaded BLAS in
%                          SSGLM EM iterations produces non-deterministic
%                          floating-point accumulation order).
%
% Output:
%   report - struct with fields:
%     .rows                  Nx1 struct array (example, filename, verdict,
%                            meanAbsDelta, note).
%     .numIdentical,         Per-verdict counts.
%     .numTiny,
%     .numSubstantive,
%     .numShapeDiffer,
%     .numResized,           TINY although one or two pixels larger/smaller
%     .numMissingInSandbox,
%     .numMissingInTree
%     .sandboxDir            Where the regen lives (caller may inspect).
%     .badRows               SUBSTANTIVE, SHAPE_DIFFER, MISSING_IN_SANDBOX
%                            and READ_ERROR rows.
%     .passed                true iff there are no bad rows.
%
% See also: build_paper_examples
%
% Introduced for the 2026-05-20 README figure-parity work.

opts = parseOpts(varargin{:});
nondetSet = normalizeAllowlist(opts.NondeterministicFiles);

repoRoot = nstat.docs.getRepoRoot();
treeRoot = fullfile(repoRoot, 'docs', 'figures');
assertDirExists(treeRoot);

% FIX: the README figure gate once failed because the committed gallery
% was generated under an older MATLAB release (a rendering-environment
% change, not a code change -- see RELEASE_NOTES.md v1.6.0). The recorded
% matlab_version in manifest.json (written by build_paper_examples) is
% read here, BEFORE any regeneration, so this reports the version the
% COMMITTED tree was generated under, not whatever a sandbox regen run
% would overwrite it with. Purely informational: never fails the gate on
% its own. versionDrift is kept and re-printed below if the gate ends up
% failing (FIX: review -- repeat it beside the failure, not just at the
% top, since the regen in between can take 5-10 minutes of scrolled-past
% output).
versionDrift = computeMatlabVersionDrift(treeRoot);
printMatlabVersionDriftNote(versionDrift);

if isempty(opts.SandboxDir)
    sandboxDir = fullfile(tempdir, ...
        sprintf('nstat_readme_regen_%s', char(java.util.UUID.randomUUID)));
    if exist(sandboxDir, 'dir') == 7
        rmdir(sandboxDir, 's');
    end
    cleanup = onCleanup(@() rmdirIfExists(sandboxDir)); %#ok<NASGU>
    addpath(genpath(repoRoot));
    fprintf('check_readme_figures: regenerating gallery into %s\n', sandboxDir);
    build_paper_examples('FigureRoot', sandboxDir, 'Seed', opts.Seed, 'Visible', 'off');
else
    sandboxDir = opts.SandboxDir;
    assertDirExists(sandboxDir);
    fprintf('check_readme_figures: comparing against existing sandbox %s\n', sandboxDir);
end

examples = {'example01', 'example02', 'example03', 'example04', 'example05'};
rows = struct('example', {}, 'filename', {}, 'verdict', {}, ...
              'meanAbsDelta', {}, 'note', {});

for iExample = 1:numel(examples)
    example = examples{iExample};
    treeDir = fullfile(treeRoot, example);
    sandboxExDir = fullfile(sandboxDir, example);

    treePngs = listPngs(treeDir);
    sandboxPngs = listPngs(sandboxExDir);

    for iFile = 1:numel(treePngs)
        treeName = treePngs(iFile).name;
        treeAbs = fullfile(treeDir, treeName);
        sandboxAbs = fullfile(sandboxExDir, treeName);
        [verdict, meanAbsDelta, note] = nstat.docs.compareFigurePair(treeAbs, sandboxAbs, opts.TinyThreshold);
        key = [example '/' treeName];
        if strcmp(verdict, 'SUBSTANTIVE') && isKey(nondetSet, key)
            verdict = 'NONDETERMINISTIC';
            if isempty(note)
                note = 'allowlisted as non-deterministic (multi-threaded BLAS)';
            else
                note = [note '; nondet-allowlisted'];
            end
        end
        rows(end+1,1) = struct('example', example, 'filename', treeName, ...
            'verdict', verdict, 'meanAbsDelta', meanAbsDelta, 'note', note); %#ok<AGROW>
    end

    treeNames = {treePngs.name};
    sandboxNames = {sandboxPngs.name};
    orphans = setdiff(sandboxNames, treeNames);
    for iOrphan = 1:numel(orphans)
        rows(end+1,1) = struct('example', example, 'filename', orphans{iOrphan}, ...
            'verdict', 'NEW_IN_SANDBOX', 'meanAbsDelta', NaN, ...
            'note', 'figure produced by current code but not in tree'); %#ok<AGROW>
    end
end

report = struct();
report.rows = rows;
report.numIdentical          = sum(strcmp({rows.verdict}, 'IDENTICAL'));
report.numTiny               = sum(strcmp({rows.verdict}, 'TINY'));
report.numSubstantive        = sum(strcmp({rows.verdict}, 'SUBSTANTIVE'));
report.numNondeterministic   = sum(strcmp({rows.verdict}, 'NONDETERMINISTIC'));
report.numShapeDiffer        = sum(strcmp({rows.verdict}, 'SHAPE_DIFFER'));
report.numResized            = sum(strcmp({rows.verdict}, 'TINY') & ~cellfun(@isempty, {rows.note}));
report.numMissingInSandbox   = sum(strcmp({rows.verdict}, 'MISSING_IN_SANDBOX'));
report.numMissingInTree      = sum(strcmp({rows.verdict}, 'MISSING_IN_TREE'));
report.numNewInSandbox       = sum(strcmp({rows.verdict}, 'NEW_IN_SANDBOX'));
report.sandboxDir            = sandboxDir;
badVerdicts = {'SUBSTANTIVE', 'SHAPE_DIFFER', 'MISSING_IN_SANDBOX', 'READ_ERROR'};
report.badRows = rows(ismember({rows.verdict}, badVerdicts));
report.passed = isempty(report.badRows);

printReport(report);

if ~report.passed
    % FIX (review): repeat the drift note next to the failure, not just
    % once at the top before a 5-10 minute regen scrolls it out of view.
    printMatlabVersionDriftNote(versionDrift);
end

if opts.FailOnDrift && ~report.passed
    error('nstat:readmeFigures:drift', ...
        'check_readme_figures: %d figures differ or are missing (see report).', numel(report.badRows));
end
end

% =========================================================================
function opts = parseOpts(varargin)
parser = inputParser;
parser.FunctionName = 'check_readme_figures';
addParameter(parser, 'FailOnDrift',   true,  @(x) islogical(x) || (isnumeric(x) && isscalar(x)));
addParameter(parser, 'TinyThreshold', 0.5,   @(x) isnumeric(x) && isscalar(x) && x >= 0);
addParameter(parser, 'Seed',          0,     @(x) isnumeric(x) && isscalar(x));
addParameter(parser, 'SandboxDir',    '',    @(x) ischar(x) || (isstring(x) && isscalar(x)));
addParameter(parser, 'NondeterministicFiles', defaultNondetFiles(), @iscellstr);
parse(parser, varargin{:});
opts = parser.Results;
opts.FailOnDrift = logical(opts.FailOnDrift);
opts.SandboxDir = char(string(opts.SandboxDir));
end

function files = defaultNondetFiles()
% Empirically determined 2026-05-20: Example 03 SSGLM EM iterations produce
% non-deterministic floating-point accumulation order under multi-threaded
% BLAS, so these three figures drift between same-code same-seed runs by
% mean |Δ| ~2-7.
files = { ...
    'example03/fig03_ssglm_simulation_summary.png', ...
    'example03/fig05_stimulus_effect_surfaces.png', ...
    'example03/fig06_learning_trial_comparison.png' ...
};
end

function set = normalizeAllowlist(files)
% Build a fast-lookup set keyed by 'exampleNN/fig*.png'.
set = containers.Map('KeyType', 'char', 'ValueType', 'logical');
for k = 1:numel(files)
    key = strrep(char(files{k}), '\', '/');
    set(key) = true;
end
end

function entries = listPngs(dirPath)
if exist(dirPath, 'dir') == 7
    entries = dir(fullfile(dirPath, '*.png'));
else
    entries = struct('name', {}, 'folder', {});
end
end

function printReport(report)
fprintf('\n=== check_readme_figures report ===\n');
fprintf('  IDENTICAL         : %d\n', report.numIdentical);
fprintf('  TINY              : %d  (%d of them one or two pixels larger or smaller)\n', ...
    report.numTiny, report.numResized);
fprintf('  NONDETERMINISTIC  : %d  (allowlisted, informational only)\n', report.numNondeterministic);
fprintf('  SUBSTANTIVE       : %d\n', report.numSubstantive);
fprintf('  SHAPE_DIFFER      : %d\n', report.numShapeDiffer);
fprintf('  MISSING_IN_SANDBOX: %d\n', report.numMissingInSandbox);
fprintf('  MISSING_IN_TREE   : %d\n', report.numMissingInTree);
fprintf('  NEW_IN_SANDBOX    : %d\n', report.numNewInSandbox);
fprintf('  PASSED            : %s\n', mat2str(report.passed));
if ~report.passed
    fprintf('\nBad rows:\n');
    for k = 1:numel(report.badRows)
        fprintf('  [%s] %s/%s  meanAbsDelta=%.4f  %s\n', ...
            report.badRows(k).verdict, report.badRows(k).example, ...
            report.badRows(k).filename, report.badRows(k).meanAbsDelta, ...
            report.badRows(k).note);
    end
end
end

function drift = computeMatlabVersionDrift(treeRoot)
% Returns a struct: .hasDrift (logical), .recordedVersion, .currentVersion.
% .hasDrift is false if there's nothing to compare (no manifest, no
% recorded field) as well as when the versions simply match.
drift = struct('hasDrift', false, 'recordedVersion', '', 'currentVersion', version);

manifestPath = fullfile(treeRoot, 'manifest.json');
if exist(manifestPath, 'file') ~= 2
    return;
end
try
    manifestText = fileread(manifestPath);
    m = regexp(manifestText, '"matlab_version"\s*:\s*"([^"]*)"', 'tokens', 'once');
catch
    m = {};
end
if isempty(m) || isempty(m{1})
    return;
end
drift.recordedVersion = m{1};
drift.hasDrift = ~strcmp(drift.recordedVersion, drift.currentVersion);
end

function printMatlabVersionDriftNote(drift)
if ~drift.hasDrift
    return;
end
fprintf('\n');
fprintf('################################################################\n');
fprintf('# NOTE: MATLAB version drift detected (informational only)\n');
fprintf('#   docs/figures/manifest.json was generated under: %s\n', drift.recordedVersion);
fprintf('#   this run is executing under                   : %s\n', drift.currentVersion);
fprintf('#   A different MATLAB release can re-render fonts/anti-aliasing\n');
fprintf('#   slightly differently, producing figure drift that is an\n');
fprintf('#   environment change, not a code change (see RELEASE_NOTES.md\n');
fprintf('#   v1.6.0 for a prior instance of exactly this).\n');
fprintf('################################################################\n\n');
end

function assertDirExists(dirPath)
if exist(dirPath, 'dir') ~= 7
    error('nstat:readmeFigures:missingDir', 'Directory does not exist: %s', dirPath);
end
end

function rmdirIfExists(dirPath)
if exist(dirPath, 'dir') == 7
    try
        rmdir(dirPath, 's');
    catch
        % best-effort cleanup
    end
end
end
