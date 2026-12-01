classdef testPsthGLMDefaultSampleRate < matlab.unittest.TestCase
    %TESTPSTHGLMDEFAULTSAMPLERATE regression test for the psthGLM
    % basis sample-rate default.
    %
    % psthGLM defaulted its basis sampleRate to 1/basisWidth (one sample
    % per pulse). That default had no effect while
    % generateUnitImpulseBasis always used 1000 Hz. After #143 fixed that
    % guard, the 1/basisWidth basis reached the GLM and the GLM PSTH
    % diverged (paper example 3, fig02: values near 1e268). The default
    % is now the collection's sample rate.

    methods (Static)
        function coll = buildCollection()
            % 10 trials of one neuron over [0,1] s at 1000 Hz. Every
            % 0.1 s bin holds spikes in every trial, so no bin has a zero
            % count (a zero count has no finite Poisson MLE).
            nTrials = 10;
            T = 1.0;
            sampleRate = 1000;
            cells = cell(nTrials, 1);
            for k = 1:nTrials
                base = (0.0:0.1:0.9) + 0.02 + 0.005 * k;
                extra = 0.06 + 0.1 * (0:mod(k, 4));
                spikeTimes = sort([base, extra]);
                cells{k} = nspikeTrain(spikeTimes, 'n1', 1/sampleRate, 0, T);
            end
            coll = nstColl(cells);
            coll.resample(sampleRate);
            coll.setMaxTime(T);
        end
    end

    methods (Test)
        function testDefaultGivesFiniteRate(tc)
            coll = testPsthGLMDefaultSampleRate.buildCollection();
            p = coll.psthGLM(0.1);
            tc.verifyTrue(all(isfinite(p.data(:))), ...
                'GLM PSTH must be finite with the default basis rate');
            nSpikes = 0;
            for k = 1:coll.numSpikeTrains
                nSpikes = nSpikes + numel(coll.getNST(k).spikeTimes);
            end
            meanRate = nSpikes / (coll.numSpikeTrains * 1.0);
            tc.verifyLessThan(max(p.data(:)), 10 * meanRate, ...
                'GLM PSTH must stay near the empirical rate');
            tc.verifyEqual(mean(p.data(:)), meanRate, 'RelTol', 0.15, ...
                'Mean GLM PSTH must match the empirical mean rate');
        end

        function testDefaultMatchesBinCounts(tc)
            % With square unit pulses, the Poisson GLM MLE in each bin is
            % the bin count over (nTrials * binWidth): the histogram PSTH.
            % A basis coarser than the collection grid makes the pulses
            % overlap after resampling, and the per-bin rates move.
            coll = testPsthGLMDefaultSampleRate.buildCollection();
            w = 0.1;
            p = coll.psthGLM(w);
            edges = 0:w:1;
            counts = zeros(1, numel(edges) - 1);
            for k = 1:coll.numSpikeTrains
                st = coll.getNST(k).spikeTimes(:)';
                for i = 1:numel(edges) - 1
                    counts(i) = counts(i) + sum(st >= edges(i) & st < edges(i+1));
                end
            end
            expected = counts / (coll.numSpikeTrains * w);
            centers = edges(1:end-1) + w/2;
            got = zeros(size(expected));
            for i = 1:numel(centers)
                [~, idx] = min(abs(p.time - centers(i)));
                got(i) = p.data(idx, 1);
            end
            tc.verifyEqual(got, expected, 'RelTol', 0.02, ...
                'Each bin of the GLM PSTH must equal the histogram rate');
        end

        function testDefaultEqualsCollectionRate(tc)
            coll = testPsthGLMDefaultSampleRate.buildCollection();
            pDefault = coll.psthGLM(0.1);
            pExplicit = coll.psthGLM(0.1, [], [], [], [], [], coll.sampleRate);
            pEmpty = coll.psthGLM(0.1, [], [], [], [], [], []);
            tc.verifyEqual(pDefault.data, pExplicit.data, 'AbsTol', 1e-9);
            tc.verifyEqual(pDefault.data, pEmpty.data, 'AbsTol', 1e-9);
        end
    end
end
