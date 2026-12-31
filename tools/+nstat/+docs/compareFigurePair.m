function [verdict, meanAbsDelta, note] = compareFigurePair(treePath, sandboxPath, tinyThreshold)
%COMPAREFIGUREPAIR Compare a committed PNG with a newly drawn one.
%
% Syntax:
%   [verdict, meanAbsDelta, note] = nstat.docs.compareFigurePair( ...
%       treePath, sandboxPath, tinyThreshold)
%
% Description:
%   IDENTICAL   : byte-equal images.
%   TINY        : mean |Delta| in [0,255] space is below tinyThreshold.
%   SUBSTANTIVE : mean |Delta| is tinyThreshold or more.
%   SHAPE_DIFFER: the images differ by more than two pixels in height or
%                 width, or in the number of color channels.
%   MISSING_IN_SANDBOX, MISSING_IN_TREE, READ_ERROR: nothing to compare.
%
%   Some paper figures come out one pixel larger or smaller on the same
%   machine, with the same code and the same MATLAB release. Such images are
%   cut to their common size, at the offset where they agree best, and then
%   get the same limit as all others.
%
% See also: check_readme_figures

maxSizeDiff = 2;
meanAbsDelta = NaN;
note = '';
if exist(sandboxPath, 'file') ~= 2
    verdict = 'MISSING_IN_SANDBOX';
    note = sprintf('sandbox file not produced: %s', sandboxPath);
    return;
end
if exist(treePath, 'file') ~= 2
    verdict = 'MISSING_IN_TREE';
    note = sprintf('tree file does not exist: %s', treePath);
    return;
end
try
    a = imread(treePath);
    b = imread(sandboxPath);
catch ME
    verdict = 'READ_ERROR';
    note = ME.message;
    return;
end

extra = abs([size(a,1) size(a,2)] - [size(b,1) size(b,2)]);
if any(extra)
    note = sprintf('tree=%s sandbox=%s', mat2str(size(a)), mat2str(size(b)));
end
if size(a,3) ~= size(b,3) || any(extra > maxSizeDiff)
    verdict = 'SHAPE_DIFFER';
    return;
end

rows = 1:min(size(a,1), size(b,1));
cols = 1:min(size(a,2), size(b,2));
meanAbsDelta = Inf;
for dr = 0:extra(1)
    for dc = 0:extra(2)
        % Only the larger image is shifted.
        aCut = a(rows + dr*(size(a,1) > numel(rows)), cols + dc*(size(a,2) > numel(cols)), :);
        bCut = b(rows + dr*(size(b,1) > numel(rows)), cols + dc*(size(b,2) > numel(cols)), :);
        meanAbsDelta = min(meanAbsDelta, mean(abs(double(aCut(:)) - double(bCut(:)))));
    end
end

if meanAbsDelta == 0 && ~any(extra)
    verdict = 'IDENTICAL';
elseif meanAbsDelta < tinyThreshold
    verdict = 'TINY';
else
    verdict = 'SUBSTANTIVE';
end
end
