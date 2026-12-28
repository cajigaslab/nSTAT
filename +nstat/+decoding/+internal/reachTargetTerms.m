function [B, QT, G, x0, Pi0] = reachTargetTerms(A, Q, N, x0, Pi0, yT, PiT)
%REACHTARGETTERMS Condition a linear state model on a target for its last step.
%
% [B, QT, G, x0, Pi0] = nstat.decoding.internal.reachTargetTerms(A, Q, N, x0, Pi0, yT, PiT)
%
% The target is yT = x_N + v with v ~ N(0, PiT). Given the target, the state
% x_n = A_n*x_(n-1) + w_n, w_n ~ N(0, Q_n), still follows a linear model:
%
% x_n = B_n*x_(n-1) + G_n*yT + e_n, e_n ~ N(0, QT_n)
%
% G_n = Q_n*M_n'*inv(V_n)
% B_n = A_n - G_n*M_(n-1)
% QT_n = Q_n - G_n*M_n*Q_n
%
% M_n carries the state of step n to the last step, and V_n is the
% covariance of yT given the state of step n-1. The paper writes G_n as
% Q_n*inv(Pi(n,T))*phi(n,T). That is the same gain, but it needs the inverse
% of A and loses its precision when a state decays over a long recording.
%
% Inputs:
% A, Q — transition matrix and process noise covariance, ns x ns or
% ns x ns x N.
% N — number of time steps.
% x0, Pi0 — mean and covariance of the state before the first step.
% yT, PiT — target for the state at step N (ns x 1) and its covariance.
%
% Outputs:
% B, QT, G — the terms above, ns x ns x N.
% x0, Pi0 — mean and covariance of the state before the first step,
% given the target.
%
% Refs: Srinivasan, Eden, Willsky & Brown 2006, Neural Comp 18:2465-2494,
% Eqs. 2.16 to 2.23, with Eq. 2.16 as corrected in the erratum, Neural
% Comp 24:1106-1107 (2012), doi:10.1162/NECO_c_00279.

 ns = size(A,1);
 B = zeros(ns,ns,N);
 QT = zeros(ns,ns,N);
 G = zeros(ns,ns,N);
 M = eye(ns);
 V = PiT;
 for n = N:-1:1
 An = A(:,:,min(size(A,3),n));
 Qn = Q(:,:,min(size(Q,3),n));
 V = V + M*Qn*M';
 G(:,:,n) = Qn*M'*pinv(V);
 QT(:,:,n) = Qn - G(:,:,n)*M*Qn;
 M = M*An;
 B(:,:,n) = An - G(:,:,n)*M;
 end

 priorGain = Pi0*M'*pinv(M*Pi0*M' + V);
 x0 = x0 + priorGain*(yT - M*x0);
 Pi0 = Pi0 - priorGain*M*Pi0;
 Pi0 = 0.5*(Pi0 + Pi0');
end
