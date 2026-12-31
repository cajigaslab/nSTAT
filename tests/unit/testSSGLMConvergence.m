classdef testSSGLMConvergence < matlab.unittest.TestCase
    %TESTSSGLMCONVERGENCE the state-space GLM against exact integration.
    %
    % With unit-pulse basis functions and no spike history, every pulse of
    % the state-space GLM (Czanner et al. 2008) is a scalar random walk over
    % trials with Poisson counts. Its likelihood can be computed to any
    % accuracy on a grid.
    %
    % Through v1.7.1
    %   - PPSS_EM ended when the expected complete-data log-likelihood fell.
    %     That value falls at once when the state variance has to grow from
    %     its start value, so EM returned the start value.
    %   - PPSS_EStep counted only the spikes of the last trial in logll, so
    %     AIC and BIC of every SSGLM fit were far too low. For a Poisson fit
    %     they also lacked a constant that AIC and BIC of a PSTH model have.
    %   - nstColl.ssglm read the outputs of PPSS_EM one position off: Qhat
    %     held the covariances, gammahat the variances, logll the history
    %     coefficients.
    %   - PPSS_EMFB stopped with an error when it built its FitResult.
    %   - estimateInfoMat had wrong powers of the state variance, and wrong
    %     second derivatives for binomial fits. The standard errors were 3 to
    %     30 times too small, and EM left the history coefficients of a
    %     binomial fit at their start value.
    %
    % nSTAT-python has tests of the same kind in
    % tests/test_ssglm_em_convergence.py.

    properties (Constant)
        K = 40          % trials
        R = 4           % pulses
        Width = 15      % bins per pulse
        Delta = 0.02    % bin width (s)
        Start = log(0.16) + [0; 0.4; -0.5; 0.2]
    end

    properties (TestParameter)
        walkSD = {0.03, 0.1, 0.15}
        seed = {1, 2, 3, 4}
        fitType = {'poisson', 'binomial'}
        withHistory = {false, true}
    end

    methods (Test)
        function testPosteriorLogDetMatchesTheJointCovariance(tc)
            [~, WK, Wku] = tc.eStep(tc.simulate(0.1, 1), 0.01*ones(tc.R,1));
            joint = reshape(permute(Wku, [1 3 2 4]), tc.R*tc.K, tc.R*tc.K);
            tc.verifyEqual(joint, joint', 'AbsTol', 1e-12);
            tc.verifyEqual(nstat.decoding.SSGLM.posteriorLogDet(WK, Wku), ...
                2*sum(log(diag(chol((joint+joint')/2)))), 'RelTol', 1e-8);
        end

        function testObservedLogLikelihoodIsCloseToTheExactValue(tc, walkSD)
            dN = tc.simulate(walkSD, 1);
            [~, WK, Wku, expectedLL] = tc.eStep(dN, walkSD^2*ones(tc.R,1));
            tc.verifyEqual( ...
                nstat.decoding.SSGLM.observedLogLikelihood(expectedLL, WK, Wku), ...
                tc.exactLogLikelihood(dN, walkSD*ones(tc.R,1)), 'AbsTol', 1);
        end

        function testEMLeavesAStartValueThatIsTooSmall(tc, seed)
            % The state SD is 0.3 per trial and EM starts at 0.1.
            dN = tc.simulate(0.3, seed);
            [xK, WK, Wku, Qhat, ~, logll, QhatAll, ~, nIter] = tc.em(dN, 0.01);
            tc.verifyGreaterThan(nIter, 10);
            tc.verifyGreaterThan(sqrt(mean(Qhat)), 0.18);
            tc.verifyLessThan(sqrt(mean(Qhat)), 0.5);
            gain = tc.exactLogLikelihood(dN, sqrt(Qhat)) - ...
                tc.exactLogLikelihood(dN, 0.1*ones(tc.R,1));
            tc.verifyGreaterThan(gain, 5);

            % States, variances and likelihood belong to the same step.
            tc.verifySize(QhatAll, [tc.R, nIter+1]);
            [x, W, cross, expectedLL] = tc.eStep(dN, Qhat);
            tc.verifyEqual(xK, x, 'AbsTol', 1e-10);
            tc.verifyEqual(WK, W, 'AbsTol', 1e-10);
            tc.verifyEqual(Wku, cross, 'AbsTol', 1e-10);
            tc.verifyEqual(logll, ...
                nstat.decoding.SSGLM.observedLogLikelihood(expectedLL, W, cross), ...
                'AbsTol', 1e-8);
        end

        function testStandardErrorOfTheStateVariance(tc, seed)
            % Against the curvature of the exact log-likelihood.
            dN = tc.simulate(0.3, seed);
            [xK, WK, Wku, Qhat] = tc.em(dN, 0.01);
            [~, ~, ~, ~, sumXkTerms] = tc.eStep(dN, Qhat);
            info = DecodingAlgorithms.estimateInfoMat('poisson', dN, ...
                repmat({0}, 1, tc.K), eye(tc.R), tc.Start, xK, WK, Wku, Qhat, ...
                0, [], sumXkTerms, tc.Delta);
            exact = zeros(tc.R,1);
            for r = 1:tc.R
                h = 0.1*Qhat(r)*((1:tc.R)' == r);
                exact(r) = (2*tc.exactLogLikelihood(dN, sqrt(Qhat)) ...
                    - tc.exactLogLikelihood(dN, sqrt(Qhat+h)) ...
                    - tc.exactLogLikelihood(dN, sqrt(Qhat-h)))/h(r)^2;
            end
            tc.verifyEqual(sqrt(diag(inv(info))), 1./sqrt(exact), 'RelTol', 0.3);
        end

        function testHistoryCoefficientsReachTheirMaximum(tc, fitType)
            % Against numerical derivatives of the log-likelihood of the
            % spikes, from a start value far from the maximum.
            [dN, windows] = tc.trialsWithHistory(true, 2);
            r = 5; delta = 0.001; h = 0.1;
            x0 = log(mean(dN(:)))*ones(r,1);
            Hk = tc.history(dN, windows, delta);
            [xK, WK, Wku, Qhat, gammahat] = nstat.decoding.SSGLM.PPSS_EM(eye(r), ...
                0.01*ones(r,1), x0, dN, fitType, delta, [-3 -3 -3], windows, r, Hk);
            [~, ~, ~, ~, sumXkTerms] = nstat.decoding.SSGLM.PPSS_EStep(eye(r), ...
                Qhat, x0, dN, Hk, fitType, delta, gammahat, r);
            info = DecodingAlgorithms.estimateInfoMat(fitType, dN, Hk, eye(r), x0, ...
                xK, WK, Wku, Qhat, gammahat, windows, sumXkTerms, delta, 100);
            for j = 1:3
                ll = zeros(1,3);
                for side = 1:3
                    g = gammahat; g(j) = g(j) + (side-2)*h;
                    [~, W, cross, expectedLL] = nstat.decoding.SSGLM.PPSS_EStep( ...
                        eye(r), Qhat, x0, dN, Hk, fitType, delta, g, r);
                    ll(side) = nstat.decoding.SSGLM.observedLogLikelihood(expectedLL, W, cross);
                end
                tc.verifyEqual(info(r+j,r+j), (2*ll(2)-ll(1)-ll(3))/h^2, 'RelTol', 0.15);
                % The E-step is approximate, so the slope is not exactly zero.
                tc.verifyLessThan(abs(ll(3)-ll(1))/(2*h)/sqrt(info(r+j,r+j)), 0.5);
            end
        end

        function testEStepCountsTheSpikesOfEveryTrial(tc, fitType)
            dN = min(tc.simulate(0.1, 1), 1);
            [~, ~, ~, ~, ~, spikeLL] = tc.eStep(dN, 0.01*ones(tc.R,1), fitType);
            % With a state variance near zero the states stay at their start,
            % and the expected value is the plain log-likelihood.
            [~, ~, ~, ~, ~, fixedLL] = tc.eStep(dN, 1e-12*ones(tc.R,1), fitType);
            eta = tc.pulses()*tc.Start;
            if strcmp(fitType, 'poisson')
                p = exp(eta);
            else
                p = 1./(1 + exp(-eta));
            end
            tc.verifyEqual(fixedLL, sum(dN*log(p)) - tc.K*sum(p), 'AbsTol', 1e-3);
            tc.verifyGreaterThan(spikeLL, fixedLL);
        end

        function testEStepLogLikelihoodIsFiniteForManyBasisFunctions(tc)
            % det(Q) underflows to zero for 80 variances of 1e-5.
            rng(1, 'twister');
            r = 80; k = 5;
            dN = double(rand(k, r+1) < 0.05);
            [~, ~, ~, logll] = nstat.decoding.SSGLM.PPSS_EStep(eye(r), ...
                1e-5*ones(r,1), -3*ones(r,1), dN, repmat({0}, 1, k), ...
                'poisson', 0.001, 0, r);
            tc.verifyTrue(isfinite(logll));
        end

        function testForwardBackwardReturnsAFitResult(tc, fitType, withHistory)
            [dN, windows, gamma0] = tc.trialsWithHistory(withHistory);
            r = 5; delta = 0.001;
            x0 = log(mean(dN(:)))*ones(r,1);
            [xK, ~, ~, Qhat, gammahat, fit, ~, ~, logll, QhatAll, gammahatAll] = ...
                nstat.decoding.SSGLM.PPSS_EMFB(eye(r), 0.01*ones(r,1), x0, dN, ...
                fitType, delta, gamma0, windows, r, 1);

            % States, variances and likelihood come from one pass.
            pass = find(all(QhatAll(:,2:end) == Qhat, 1), 1) + 1;
            tc.assertNotEmpty(pass);
            tc.verifyEqual(gammahat, gammahatAll(pass,:));
            tc.verifySize(gammahatAll, [size(QhatAll,2), max(numel(windows)-1, 1)]);
            tc.verifyTrue(isfinite(logll) && logll < 0);
            tc.verifyFit(fit, dN, xK, Qhat, gammahat, windows, fitType);
        end

        function testAICIsOnTheScaleOfThePSTHModel(tc, fitType, withHistory)
            % With a state variance near zero the state-space GLM is the
            % PSTH model. AIC and BIC of the two fits then differ by the
            % number of parameters only.
            [dN, windows] = tc.trialsWithHistory(withHistory);
            r = 5; delta = 0.001;
            coll = tc.collection(dN);
            [~, ~, psth] = coll.psthGLM((size(dN,2)-1)*delta/r, windows, fitType);
            gamma0 = 0;
            if withHistory
                gamma0 = psth.getHistCoeffs';
                gamma0(isnan(gamma0)) = -5; % window without a spike, as in ssglm
            end
            [~, ~, ~, ~, ~, fit] = nstat.decoding.SSGLM.PPSS_EMFB(eye(r), ...
                1e-12*ones(r,1), psth.getCoeffs, dN, fitType, delta, gamma0, ...
                windows, r, 1);
            tc.verifyEqual(fit.dev, psth.dev, 'AbsTol', 0.1);
            extra = numel(fit.b{1}) - numel(psth.b{1});
            tc.verifyEqual(fit.AIC - psth.AIC, 2*extra, 'AbsTol', 0.1);
            tc.verifyEqual(fit.BIC - psth.BIC, log(numel(dN))*extra, 'AbsTol', 0.1);
        end

        function testCollectionMethodReturnsItsOutputsInOrder(tc, fitType, withHistory)
            [dN, windows] = tc.trialsWithHistory(withHistory);
            coll = tc.collection(dN);
            r = 5;
            [xK, WK, Qhat, gammahat, logll, fit] = coll.ssglm(windows, r, 2, fitType);
            tc.verifySize(xK, [r, size(dN,1)]);
            tc.verifySize(WK, [r, r, size(dN,1)]);
            tc.verifySize(Qhat, [r, 1]);
            tc.verifyGreaterThan(Qhat, 0);
            tc.verifySize(gammahat, [1, max(numel(windows)-1, 1)]);
            tc.verifySize(logll, [1, 1]);
            tc.verifyLessThan(logll, 0);
            tc.verifyFit(fit, dN, xK, Qhat, gammahat, windows, fitType);
            if withHistory
                % The simulated cell seldom fires right after a spike.
                tc.verifyLessThan(gammahat(1), -1);
            end
        end
    end

    methods (Access = private)
        function basis = pulses(tc)
            basis = kron(eye(tc.R), ones(tc.Width,1));
        end

        function dN = simulate(tc, walkSD, seed)
            rng(seed, 'twister');
            theta = tc.Start + cumsum(walkSD*randn(tc.R, tc.K), 2);
            dN = poissrnd(exp(tc.pulses()*theta))';
        end

        function varargout = eStep(tc, dN, Q, fitType)
            if nargin < 4
                fitType = 'poisson';
            end
            [varargout{1:nargout}] = nstat.decoding.SSGLM.PPSS_EStep(eye(tc.R), ...
                Q, tc.Start, dN, repmat({0}, 1, tc.K), fitType, tc.Delta, 0, tc.R);
        end

        function varargout = em(tc, dN, q0)
            [varargout{1:nargout}] = nstat.decoding.SSGLM.PPSS_EM(eye(tc.R), ...
                q0*ones(tc.R,1), tc.Start, dN, 'poisson', tc.Delta, 0, [], tc.R, ...
                repmat({0}, 1, tc.K));
        end

        function total = exactLogLikelihood(tc, dN, sd)
            %EXACTLOGLIKELIHOOD by quadrature, without the factorials of the counts.
            counts = dN*tc.pulses();
            total = 0;
            for r = 1:tc.R
                walk = max(sd(r), 0.02);
                span = max(8*walk*sqrt(tc.K), 4);
                x = linspace(tc.Start(r)-span, tc.Start(r)+span, 1001)';
                dx = x(2) - x(1);
                step = normpdf(x - x', 0, walk)*dx;
                p = normpdf(x, tc.Start(r), walk);
                for k = 1:tc.K
                    s = counts(k,r);
                    peak = s*log(max(s,1)/tc.Width) - s; % keeps the numbers in range
                    if k > 1
                        p = step*p;
                    end
                    p = p.*exp(s*x - tc.Width*exp(x) - peak);
                    mass = sum(p)*dx;
                    total = total + log(mass) + peak;
                    p = p/mass;
                end
            end
        end

        function [dN, windows, gamma0] = trialsWithHistory(~, withHistory, drop)
            % 15 trials of 0.5 s at 1 kHz; the rate rises over the trials.
            % With history it is lower by the factor drop for 3 ms after a spike.
            if nargin < 3
                drop = 20;
            end
            rng(5, 'twister');
            numTrials = 15; numBins = 501;
            dN = zeros(numTrials, numBins);
            for k = 1:numTrials
                for n = 1:numBins
                    p = 0.02 + 0.003*k;
                    if withHistory && any(dN(k, max(n-3,1):n-1))
                        p = p/drop;
                    end
                    dN(k,n) = rand < p;
                end
            end
            if withHistory
                windows = [0 0.001 0.002 0.003];
                gamma0 = [-3 -3 -3];
            else
                windows = [];
                gamma0 = 0;
            end
        end

        function Hk = history(~, dN, windows, delta)
            maxTime = (size(dN,2)-1)*delta;
            hist = History(windows, 0, maxTime);
            Hk = cell(1, size(dN,1));
            for k = 1:size(dN,1)
                train = nspikeTrain((find(dN(k,:))-1)*delta);
                train.setMinTime(0);
                train.setMaxTime(maxTime);
                Hk{k} = hist.computeHistory(train).dataToMatrix;
            end
        end

        function coll = collection(~, dN)
            trains = cell(1, size(dN,1));
            for k = 1:size(dN,1)
                trains{k} = nspikeTrain((find(dN(k,:))-1)*0.001, '1', 0.001, ...
                    0, (size(dN,2)-1)*0.001);
            end
            coll = nstColl(trains);
        end

        function verifyFit(tc, fit, dN, xK, Qhat, gammahat, windows, fitType)
            [R, K] = size(xK); N = size(dN,2); %#ok<PROPLC>
            maxTime = (N-1)*0.001;
            basis = nstColl.generateUnitImpulseBasis(maxTime/R, 0, maxTime, 1000).data; %#ok<PROPLC>
            p = zeros(N, K); %#ok<PROPLC>
            for k = 1:K %#ok<PROPLC>
                eta = basis*xK(:,k);
                for j = 1:numel(windows)-1
                    eta = eta + gammahat(j)*[zeros(j,1); dN(k,1:N-j)'];
                end
                p(:,k) = exp(eta);
            end
            if strcmp(fitType, 'binomial')
                p = p./(1 + p);
            end
            y = dN';
            numParams = R*K + R + numel(windows) - ~isempty(windows); %#ok<PROPLC>

            tc.verifyClass(fit, 'FitResult');
            tc.verifyEqual(fit.lambda.data, p(:)/0.001, 'RelTol', 1e-8);
            tc.verifyNumElements(fit.b{1}, numParams);
            tc.verifyNumElements(fit.covLabels{1}, numParams);
            tc.verifyEqual(fit.b{1}(R*K+(1:R)), Qhat); %#ok<PROPLC>
            tc.verifyEqual(fit.logLL, sum(sum(y.*log(p) + (1-y).*log(1-p))), ...
                'RelTol', 1e-10);
            tc.verifyEqual(fit.AIC, 2*numParams + fit.dev, 'RelTol', 1e-10);
            tc.verifyEqual(fit.BIC, numParams*log(N*K) + fit.dev, 'RelTol', 1e-10); %#ok<PROPLC>
        end
    end
end
