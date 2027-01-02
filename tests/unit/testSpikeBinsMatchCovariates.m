classdef testSpikeBinsMatchCovariates < matlab.unittest.TestCase
    %TESTSPIKEBINSMATCHCOVARIATES bin k of the spikes is sample k of the covariates.
    %
    % Through v1.8.0
    %   - nspikeTrain.getSigRep rounded the bin width before it counted the
    %     bins (30 Hz: 0.0333 s), and since v1.4.0 it made at most a million
    %     bins (1000 s at 1 kHz). Analysis.GLMFit then cut the spikes and
    %     the design matrix to the same length, so it fitted the spikes to
    %     covariates from another moment.
    %   - getSigRep returned the bins it had stored when another bin width
    %     was asked for. The residual was therefore computed over single
    %     bins, not over windows of 10 ms.
    %
    % nSTAT-python has tests of the same kind in
    % tests/test_sigrep_alignment.py.

    properties (TestParameter)
        % sample rate (Hz), number of samples
        grid = struct('at30Hz', [30 43799], 'at60Hz', [60 84001], ...
            'at300Hz', [300 300001], 'at512Hz', [512 512001], ...
            'at1kHz', [1000 1200001])
        % sample rate (Hz), seconds
        recording = struct('at30Hz', [30 1400], 'at1kHz', [1000 1100])
    end

    methods (Test)
        function testEverySpikeIsInTheBinOfItsSample(tc, grid)
            time = (0:grid(2)-1)/grid(1);
            rng(3, 'twister');
            expected = sort(randperm(grid(2), 400))';
            signal = tc.train(time(expected), grid(1), time(end)).getSigRep;
            tc.verifyEqual(length(signal.time), grid(2));
            tc.verifyEqual(find(signal.data), expected);
        end

        function testTimeStampsWithSixDecimalsKeepTheLastBin(tc)
            % Video frames at 30 Hz, as in the place cell data of the paper.
            time = round((0:41347)/30, 6);
            signal = tc.train(time([8 end]), 30, time(end)).getSigRep;
            tc.verifyEqual(find(signal.data), [8; 41348]);
        end

        function testBinsAreAsWideAsAskedFor(tc)
            nst = tc.train([0.1 0.2 0.2004 0.7], 1000, 1);
            tc.verifyEqual(length(nst.getSigRep.time), 1001);
            tc.verifyEqual(length(nst.getSigRep(0.01).time), 101);
            tc.verifyEqual(length(nst.getSigRep(0.1).time), 11);
            tc.verifyEqual(length(nst.getSigRep.time), 1001);
            tc.verifyEqual(sum(nst.getSigRep(0.1).data), 4);
        end

        function testLStatisticDoesNotDependOnStoredBins(tc)
            rng(5, 'twister');
            nst = nspikeTrain(sort(10*rand(1, 200)), 'n1', 0.001, 0, 10);
            expected = nst.Lstatistic;
            nst.getSigRep;
            nst.setMinTime(0);
            tc.verifyGreaterThan(expected, 3);
            tc.verifyEqual(nst.Lstatistic, expected);
        end

        function testLStatisticOfTwoCloseSpikesNeedsFewBins(tc)
            % Bins as wide as their interval would be two thousand million.
            nst = tc.train([10 10+1e-6], 1000, 2000);
            tc.verifyEqual(nst.getLStatistic, 2);
        end

        function testResidualIsOverWindowsOf10ms(tc)
            time = (0:10000)'/1000;
            rng(3, 'twister');
            nst = tc.train(time(rand(size(time)) < 0.02)', 1000, 10);
            lambda = Covariate(time, 20*ones(size(time)), '\lambda', ...
                'time', 's', 'Hz', {'\lambda_{1}'});
            residual = Analysis.computeFitResidual(nst, lambda);
            tc.verifyEqual(length(residual.time), 1001);
            edges = (-0.5:1000.5)/100 - 1e-6; % no spike on an edge
            counts = histcounts(nst.spikeTimes, edges)';
            tc.verifyEqual(residual.data(2:end), counts(2:end) - 0.2, 'AbsTol', 1e-9);
        end

        function testKSTestWithTwoSpikesInABinKeepsTheSpikeTimes(tc)
            % It doubles the sample rate, so 600 s need 1.2 million bins.
            time = (0:600000)'/1000;
            lambda = Covariate(time, 2*ones(size(time)), '\lambda', ...
                'time', 's', 'Hz', {'\lambda_{1}'});
            nst = tc.train([10 10.0004 200.0035 599.9995], 1000, 600);
            rescaled = Analysis.computeKSStats(nst, lambda);
            binned = [10 10.0005 200.0035 599.9995]; % bins of 0.5 ms
            tc.verifyEqual(rescaled, 2*diff([0 binned])', 'AbsTol', 1e-6);
        end

        function testGLMFindsTheEffectOfACovariate(tc, recording)
            % Through v1.8.0: 0.06 at 30 Hz and 0.01 at 1 kHz. It is 1.
            [~, b] = Analysis.GLMFit(tc.trial(recording(1), recording(2), 1), 1, 1, 'GLM');
            tc.verifyEqual(recording(1)*exp(b(1)), 5, 'RelTol', 0.05);
            tc.verifyEqual(b(2), 1, 'AbsTol', 0.06);
        end

        function testOneSampleMoreDoesNotShiftTheNextTrial(tc)
            trial = tc.trial(1000, 3, 20);
            [lambda, b] = Analysis.GLMFit(trial, 'n1', 1, 'GLM');
            trial.nspikeColl.setMaxTime(3.001);
            [lambda2, b2] = Analysis.GLMFit(trial, 'n1', 1, 'GLM');
            tc.verifyEqual(b2, b);
            tc.verifyEqual(lambda2.time, lambda.time);
            tc.verifyEqual(length(lambda.time), 20*3001);
        end

        function testTwoTimeGridsStopTheFit(tc)
            trial = tc.trial(1000, 3, 1);
            trial.nspikeColl.setMaxTime(2.9);
            tc.verifyError(@() Analysis.GLMFit(trial, 1, 1, 'GLM'), ...
                'nSTAT:TimeGridMismatch');
        end
    end

    methods (Static)
        function nst = train(spikeTimes, rate, maxTime)
            nst = nspikeTrain(spikeTimes, 'n1', 1/rate, 0, maxTime, ...
                'time', 's', '', '', -1);
        end

        function trial = trial(rate, seconds, numTrials)
            % A neuron that fires with 5*exp(stimulus) spikes/s.
            time = (0:round(rate*seconds))'/rate;
            stimulus = sin(2*pi*time/3);
            rng(1, 'twister');
            trains = cell(1, numTrials);
            for k = 1:numTrials
                spikes = time(rand(size(time)) < 5*exp(stimulus)/rate)';
                trains{k} = testSpikeBinsMatchCovariates.train(spikes, rate, time(end));
            end
            covariate = Covariate(time, [ones(size(time)) stimulus], ...
                'Stimulus', 'time', 's', '', {'mu', 'x'});
            trial = Trial(nstColl(trains), CovColl({covariate}));
        end
    end
end
