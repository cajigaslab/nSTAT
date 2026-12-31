classdef testFigureComparison < matlab.unittest.TestCase
    %TESTFIGURECOMPARISON The comparison behind tools/check_readme_figures.sh.

    properties
        Dir
        Image
    end

    methods (TestMethodSetup)
        function saveTreeImage(tc)
            % A white page with a blue bar.
            tc.Dir = tempname();
            mkdir(tc.Dir);
            tc.addTeardown(@() rmdir(tc.Dir, 's'));
            tc.Image = 255*ones(200, 300, 3, 'uint8');
            tc.Image(90:99, 50:250, 1:2) = 40;
            imwrite(tc.Image, fullfile(tc.Dir, 'tree.png'));
        end
    end

    methods
        function verdict = verdictFor(tc, newImage)
            newPath = fullfile(tc.Dir, 'new.png');
            imwrite(newImage, newPath);
            verdict = nstat.docs.compareFigurePair(fullfile(tc.Dir, 'tree.png'), newPath, 0.5);
        end
    end

    methods (Test)
        function testOnePixelMoreAtAnyEdge(tc)
            % MATLAB draws some figures one pixel larger on another day.
            row = 255*ones(1, 300, 3, 'uint8');
            column = 255*ones(200, 1, 3, 'uint8');
            tc.verifyEqual(tc.verdictFor(tc.Image), 'IDENTICAL');
            tc.verifyEqual(tc.verdictFor([row; tc.Image]), 'TINY');
            tc.verifyEqual(tc.verdictFor([tc.Image; row]), 'TINY');
            tc.verifyEqual(tc.verdictFor([column, tc.Image]), 'TINY');
            tc.verifyEqual(tc.verdictFor([tc.Image, column]), 'TINY');
            tc.verifyEqual(tc.verdictFor(tc.Image(2:end, 1:end-2, :)), 'TINY');
        end

        function testChangedContentIsFoundAtAnySize(tc)
            moved = circshift(tc.Image, 5);
            tc.verifyEqual(tc.verdictFor(moved), 'SUBSTANTIVE');
            tc.verifyEqual(tc.verdictFor(moved(2:end, :, :)), 'SUBSTANTIVE');
            tc.verifyEqual(tc.verdictFor(tc.Image(4:end, :, :)), 'SHAPE_DIFFER');
        end

        function testFailedReportFailsTheScript(tc)
            % MATLAB can return 0 after a failed check, so the script has to
            % read the report. A stand-in for MATLAB prints each report here.
            tc.assumeTrue(isunix, 'The script needs bash.');
            script = fullfile(fileparts(which('nSTAT_Install')), 'tools', 'check_readme_figures.sh');
            standIn = fullfile(tc.Dir, 'matlab');
            reports = {'  PASSED            : true', '  PASSED            : false', 'License error'};
            for k = 1:3
                fid = fopen(standIn, 'w');
                fprintf(fid, '#!/bin/sh\necho "%s"\n', reports{k});
                fclose(fid);
                system(sprintf('chmod +x "%s"', standIn));
                [status, output] = system(sprintf('MATLAB_BIN="%s" bash "%s"', standIn, script));
                tc.verifyEqual(status == 0, k == 1, output);
            end
        end
    end
end
