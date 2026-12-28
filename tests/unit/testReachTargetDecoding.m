classdef testReachTargetDecoding < matlab.unittest.TestCase
    %TESTREACHTARGETDECODING decoding toward a reach target (Srinivasan et
    % al. 2006) with nstat.decoding.PPAF and nstat.decoding.PPHF.
    %
    % When the spikes carry no information, a decoder with a target must
    % return the distribution of the path given the target. The expected
    % values come directly from the joint Gaussian distribution of the
    % states and the target. The old code counted the pull toward the
    % target twice in every prediction.

    methods (TestMethodSetup)
        function isolateGlobalState(tc)
            warnState = warning;
            tc.addTeardown(@() warning(warnState));
            warning('off', 'all');
        end
    end

    methods (Test)
        function testPathWithoutInformativeSpikesIsExact(tc)
            P = testReachTargetDecoding.problem();
            % name, A, Q, Pi0, PiT, number of steps
            cases = { ...
                'constant model',     P.A,        P.Q,        P.Pi0,      P.PiT,      40; ...
                'time-varying model', P.Avarying, P.Qvarying, P.Pi0,      P.PiT,      40; ...
                'exact target',       P.A,        P.Q,        P.Pi0,      zeros(2,2), 40; ...
                'known start',        P.A,        P.Q,        zeros(2,2), P.PiT,      40; ...
                'state that decays',  P.Adecay,   P.Q,        P.Pi0,      P.PiT,      400};
            for i = 1:size(cases,1)
                [name, A, Q, Pi0, PiT, N] = cases{i,:};
                [x, W] = testReachTargetDecoding.pathGivenTarget(A, Q, N, P.x0, Pi0, P.yT, PiT);
                dN = zeros(3, N); flat = zeros(2, 3);
                [~, ~, xSingle, WSingle] = nstat.decoding.PPAF.PPDecodeFilterLinear( ...
                    A, Q, dN, P.mu, flat, 'poisson', P.delta, [], [], P.x0, Pi0, P.yT, PiT, 0);
                [~, xHybrid, WHybrid] = nstat.decoding.PPHF.PPHybridFilterLinear( ...
                    {A}, {Q}, 1, 1, dN, P.mu, flat, 'poisson', P.delta, [], [], ...
                    {P.x0}, {Pi0}, {P.yT}, {PiT}, 0);
                % The last covariances are zero for an exact target;
                % PPDecode_predict then keeps the one before (rcond test).
                steps = 1:(N - 2*all(PiT(:) == 0));
                tc.verifyEqual(xSingle, x, 'AbsTol', 1e-10, ['PPAF, state: ' name]);
                tc.verifyEqual(xHybrid, x, 'AbsTol', 1e-10, ['PPHF, state: ' name]);
                tc.verifyEqual(WSingle(:,:,steps), W(:,:,steps), 'AbsTol', 1e-10, ['PPAF, covariance: ' name]);
                tc.verifyEqual(WHybrid(:,:,steps), W(:,:,steps), 'AbsTol', 1e-10, ['PPHF, covariance: ' name]);
            end
        end

        function testDecodersAgreeForOneLogLinearModel(tc)
            % The CIF decoders and the linear decoders are the same model
            % when the log-intensity is linear in the state.
            P = testReachTargetDecoding.problem();
            N = 20; dN = zeros(2, N); dN(1, 3:5:N) = 1; dN(2, 4:4:N) = 1;
            mu = P.mu(1:2); beta = [1 -0.5; 0.2 0.4];
            cifs = {CIF([mu(1) beta(:,1)'], {'one','x','v'}, {'x','v'}, 'poisson'), ...
                    CIF([mu(2) beta(:,2)'], {'one','x','v'}, {'x','v'}, 'poisson')};

            [~, ~, x, W] = nstat.decoding.PPAF.PPDecodeFilterLinear( ...
                P.A, P.Q, dN, mu, beta, 'poisson', P.delta, [], [], P.x0, P.Pi0, P.yT, P.PiT, 0);
            [~, ~, xCIF, WCIF] = nstat.decoding.PPAF.PPDecodeFilter( ...
                P.A, P.Q, [], dN, cifs, P.delta, P.x0, P.Pi0, P.yT, P.PiT, 0, []);
            [~, xHybrid, WHybrid] = nstat.decoding.PPHF.PPHybridFilter( ...
                {P.A}, {P.Q}, 1, 1, dN, cifs, P.delta, {P.x0}, {P.Pi0}, {P.yT}, {P.PiT}, 0);

            tc.verifyEqual(xCIF, x, 'AbsTol', 1e-10, 'PPDecodeFilter, state');
            tc.verifyEqual(WCIF, W, 'AbsTol', 1e-10, 'PPDecodeFilter, covariance');
            tc.verifyEqual(xHybrid, x, 'AbsTol', 1e-10, 'PPHybridFilter, state');
            tc.verifyEqual(WHybrid, W, 'AbsTol', 1e-10, 'PPHybridFilter, covariance');
        end

        function testOneModelOfAHybridFilterCanHaveTheTarget(tc)
            P = testReachTargetDecoding.problem();
            decode = @(yT, PiT) testReachTargetDecoding.lastPosition(P, yT, PiT);
            none = decode([], []);
            one = decode({[], P.yT}, {[], P.PiT});
            both = decode({P.yT, P.yT}, {P.PiT, P.PiT});
            tc.verifyGreaterThan(one, none);
            tc.verifyLessThan(one, both);
        end

        function testHybridFilterUsesEverySliceOfQ(tc)
            % Without a target the old index took the last slice of a
            % time-varying Q in every step.
            P = testReachTargetDecoding.problem();
            N = size(P.Qvarying, 3); W = zeros(2, 2, N); last = P.Pi0;
            for n = 1:N
                last = P.A*last*P.A' + P.Qvarying(:,:,n);
                W(:,:,n) = last;
            end
            [~, ~, WHybrid] = nstat.decoding.PPHF.PPHybridFilterLinear( ...
                {P.A}, {P.Qvarying}, 1, 1, zeros(3, N), P.mu, zeros(2, 3), 'poisson', P.delta, ...
                [], [], {P.x0}, {P.Pi0});
            tc.verifyEqual(WHybrid, W, 'AbsTol', 1e-10);
        end
    end

    methods (Static)
        function P = problem()
            % Position and velocity in one dimension, target at 1.
            P.delta = 0.01; N = 40; n = reshape(1:N, 1, 1, N);
            P.A = [1 P.delta; 0 0.95]; P.Adecay = [1 P.delta; 0 0.9];
            P.Q = diag([1e-4 0.05]);
            P.Avarying = P.A + bsxfun(@times, [0 0; 0 0.05], sin(n));
            P.Qvarying = bsxfun(@times, P.Q, 1.5 + cos(n));
            P.x0 = [0; 0]; P.Pi0 = 0.1*eye(2);
            P.yT = [1; 0]; P.PiT = 1e-4*eye(2);
            P.mu = -2*ones(3, 1);
        end

        function [x, W] = pathGivenTarget(A, Q, N, x0, Pi0, yT, PiT)
            % Mean and covariance of every state given yT = x_N + v.
            A = bsxfun(@plus, A, zeros(1, 1, N)); Q = bsxfun(@plus, Q, zeros(1, 1, N));
            x = zeros(2, N); W = zeros(2, 2, N); last = x0; lastW = Pi0;
            for n = 1:N
                last = A(:,:,n)*last;
                lastW = A(:,:,n)*lastW*A(:,:,n)' + Q(:,:,n);
                x(:,n) = last; W(:,:,n) = lastW;
            end
            toEnd = eye(2);
            for n = N:-1:1
                gain = W(:,:,n)*toEnd'/(lastW + PiT);
                x(:,n) = x(:,n) + gain*(yT - last);
                W(:,:,n) = W(:,:,n) - gain*toEnd*W(:,:,n);
                toEnd = toEnd*A(:,:,n);
            end
        end

        function p = lastPosition(P, yT, PiT)
            % Final position from two models and spikes without information.
            [~, X] = nstat.decoding.PPHF.PPHybridFilterLinear({P.A, P.A}, {P.Q, P.Q}, ...
                [0.9 0.1; 0.1 0.9], [0.5; 0.5], zeros(3, 40), P.mu, zeros(2, 3), 'poisson', ...
                P.delta, [], [], {P.x0, P.x0}, {P.Pi0, P.Pi0}, yT, PiT, 0);
            p = X(1, end);
        end
    end
end
