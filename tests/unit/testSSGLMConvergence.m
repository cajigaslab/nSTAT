classdef testSSGLMConvergence < matlab.unittest.TestCase
    %TESTSSGLMCONVERGENCE PPSS_EM must run until it has converged, judged
    % against exact integration.
    %
    % With unit-pulse basis functions and no spike history, every pulse of
    % the state-space GLM (Czanner et al. 2008) is a scalar random walk over
    % trials with Poisson counts. Its likelihood can be computed to any
    % accuracy on a grid.
    %
    % Up to v1.7.0 the loop ended when the expected complete-data
    % log-likelihood fell. That value leaves out the second term of Eq. A6,
    % and it falls at once when the state variance has to grow from its start
    % value, so EM returned the start value after two or three steps. The
    % E-step also counted the spikes of the last trial only.

    properties (Constant)
        K = 40; R = 4; N = 60; Delta = 0.02;
        Start = log(0.16) + [0; 0.4; -0.5; 0.2];
    end

    properties (TestParameter)
        walkSD = struct('sd03', 0.03, 'sd10', 0.10, 'sd15', 0.15);
        seed = struct('s1', 1, 's2', 2, 's3', 3, 's4', 4);
    end

    methods (Test)

        function testPosteriorLogDetMatchesTheJointCovariance(tc)
            [~, W, Wku] = tc.eStep(tc.spikes(0.1, 1), 0.01*ones(tc.R, 1));
            joint = reshape(permute(Wku, [1 3 2 4]), tc.R*tc.K, tc.R*tc.K);
            [L, notPD] = chol((joint + joint')/2);
            tc.assertEqual(notPD, 0);
            tc.verifyEqual(nstat.decoding.SSGLM.posteriorLogDet(W, Wku), ...
                2*sum(log(diag(L))), 'RelTol', 1e-8);
        end

        function testObservedLogllIsCloseToTheExactValue(tc, walkSD)
            dN = tc.spikes(walkSD, 2);
            [~, W, Wku, expected] = tc.eStep(dN, walkSD^2*ones(tc.R, 1));
            tc.verifyEqual(nstat.decoding.SSGLM.observedLogll(expected, W, Wku), ...
                tc.exactLogll(dN, walkSD*ones(tc.R, 1)), 'AbsTol', 1.0);
        end

        function testEStepCountsTheSpikesOfEveryTrial(tc)
            for fitType = {'poisson', 'binomial'}
                dN = min(tc.spikes(0.1, 3), 1);
                [x, W, ~, ~, ~, sumPPll] = tc.eStep(dN, 0.01*ones(tc.R, 1), fitType{1});
                B = tc.pulses(); total = 0;
                for k = 1:tc.K
                    eta = B*x(:, k); v = B*diag(W(:, :, k));
                    if strcmp(fitType{1}, 'poisson')
                        total = total + sum(dN(k, :)'.*eta - exp(eta).*(1 + v/2));
                    else
                        p = 1./(1 + exp(-eta));
                        total = total + sum(dN(k, :)'.*(eta - log(1 + exp(eta)) - v.*p.*(1-p)/2) ...
                            - (p + v.*p.*(1-p).*(1-2*p)/2));
                    end
                end
                tc.verifyEqual(sumPPll, total, 'RelTol', 1e-10, fitType{1});
            end
        end

        function testEMLeavesAStartValueThatIsTooSmall(tc, seed)
            % The state SD is 0.3 per trial and EM starts at 0.1.
            dN = tc.spikes(0.3, seed);
            [xK, WK, Wku, Qhat, ~, logll, QhatAll, ~, nIter] = tc.em(dN, 0.01);
            tc.verifyGreaterThan(nIter, 10);
            tc.verifyGreaterThan(sqrt(mean(Qhat)), 0.18);
            tc.verifyLessThan(sqrt(mean(Qhat)), 0.5);
            gain = tc.exactLogll(dN, sqrt(Qhat)) - tc.exactLogll(dN, 0.1*ones(tc.R, 1));
            tc.verifyGreaterThan(gain, 5.0);

            % States, variance and likelihood belong to the same step.
            tc.verifySize(QhatAll, [tc.R, nIter + 1]);
            [x, W, cross, expected] = tc.eStep(dN, Qhat);
            tc.verifyEqual(xK, x, 'AbsTol', 1e-10);
            tc.verifyEqual(WK, W, 'AbsTol', 1e-10);
            tc.verifyEqual(Wku, cross, 'AbsTol', 1e-10);
            tc.verifyEqual(logll, nstat.decoding.SSGLM.observedLogll(expected, W, cross), 'AbsTol', 1e-8);
        end

        function testEStepLogllIsFiniteForManyBasisFunctions(tc)
            % prod(Q) underflows to zero for 80 variances of 1e-5.
            r = 80; rng(0, 'twister');
            dN = double(rand(5, 2*r) < 0.05);
            [~, ~, ~, logll] = nstat.decoding.SSGLM.PPSS_EStep(eye(r), 1e-5*ones(r, 1), ...
                -3*ones(r, 1), dN, repmat({0}, 1, 5), 'poisson', 0.001, 0, r);
            tc.verifyTrue(isfinite(logll));
        end

        function testForwardBackwardReturnsStatesAndVariancesOfOnePass(tc)
            % The smoother ties the variance to the smoothed covariances:
            % with D = Wku(k,k+1)/WK(k+1), the filtered covariance is
            % (I-D)\(D*Q), and it must give back WK(k).
            dN = min(tc.spikes(0.3, 1), 1);
            [~, xK, WK, Wku, Qhat, ~, fit] = evalc(['nstat.decoding.SSGLM.PPSS_EMFB(eye(tc.R), ' ...
                '0.01*ones(tc.R, 1), tc.Start, dN, ''poisson'', tc.Delta, 0, [], tc.R, 1)']);
            tc.assertSize(xK, [tc.R, tc.K]);
            tc.verifyClass(fit, 'FitResult');
            tc.verifyTrue(isfinite(fit.AIC));
            Q = diag(Qhat); I = eye(tc.R);
            for k = 1:tc.K-1
                D = Wku(:, :, k, k+1)/WK(:, :, k+1);
                filtered = (I - D)\(D*Q);
                tc.verifyEqual(filtered + D*(WK(:, :, k+1) - filtered - Q)*D', ...
                    WK(:, :, k), 'AbsTol', 1e-8);
            end
        end

        function testSsglmReturnsTheVarianceAndTheLikelihood(tc)
            rng(5, 'twister'); K = 12; T = 0.5; fs = 1000;
            trains = cell(1, K);
            for k = 1:K
                trains{k} = nspikeTrain(find(rand(1, T*fs) < 0.03)/fs, 'n1', 1/fs, 0, T);
            end
            coll = nstColl(trains); coll.resample(fs); coll.setMaxTime(T);
            [~, xK, WK, Qhat, gammahat, logll, fit] = evalc('coll.ssglm([0 0.002 0.005], 4, 2, ''poisson'')');
            tc.verifySize(xK, [4, K]);
            tc.verifySize(WK, [4, 4, K]);
            tc.verifySize(Qhat, [4, 1]);
            tc.verifyGreaterThan(Qhat, 0);
            tc.verifySize(gammahat, [1, 2]);
            tc.verifySize(logll, [1, 1]);
            tc.verifyLessThan(logll, -100);
            tc.verifyEqual(fit.logLL, logll, 'RelTol', 1e-12);
        end

    end

    methods (Access = private)

        function B = pulses(tc)
            T = (tc.N - 1)*tc.Delta;
            basis = nstColl.generateUnitImpulseBasis(T/tc.R, 0, T, 1/tc.Delta);
            B = basis.data;
        end

        function dN = spikes(tc, sd, seed)
            rng(seed, 'twister');
            theta = tc.Start + cumsum(sd*randn(tc.R, tc.K), 2);
            dN = poissrnd(exp(tc.pulses()*theta))';
        end

        function varargout = eStep(tc, dN, Q, fitType)
            if nargin < 4, fitType = 'poisson'; end
            [varargout{1:nargout}] = nstat.decoding.SSGLM.PPSS_EStep(eye(tc.R), Q, tc.Start, dN, ...
                repmat({0}, 1, tc.K), fitType, tc.Delta, 0, tc.R);
        end

        function varargout = em(tc, dN, q0) %#ok<INUSD>
            [~, varargout{1:nargout}] = evalc(['nstat.decoding.SSGLM.PPSS_EM(eye(tc.R), ' ...
                'q0*ones(tc.R, 1), tc.Start, dN, ''poisson'', tc.Delta, 0, [], tc.R, repmat({0}, 1, tc.K))']);
        end

        function total = exactLogll(tc, dN, sd)
            % Log-likelihood by quadrature, without the factorials of the counts.
            B = tc.pulses(); counts = dN*B; width = sum(B); total = 0;
            for r = 1:tc.R
                walk = max(sd(r), 0.02); s = counts(:, r);
                span = max(8*walk*sqrt(tc.K), 4);
                x = linspace(tc.Start(r) - span, tc.Start(r) + span, 1001)'; dx = x(2) - x(1);
                normal = @(e) exp(-0.5*(e/walk).^2)/(walk*sqrt(2*pi));
                step = normal(x - x')*dx;
                peak = s.*log(max(s, 1)/width(r)) - s;  % keeps the numbers in range
                p = normal(x - tc.Start(r));
                for k = 1:tc.K
                    if k > 1, p = step*p; end
                    p = p.*exp(s(k)*x - width(r)*exp(x) - peak(k));
                    mass = sum(p)*dx;
                    total = total + log(mass) + peak(k);
                    p = p/mass;
                end
            end
        end

    end
end
