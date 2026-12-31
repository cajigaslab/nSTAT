classdef SSGLM
 %SSGLM State-space GLM with random-walk drifting coefficients.
 %
 % Trial-drifting GLM coefficients estimated via expectation-maximization
 % (Czanner et al. 2008). The PP-GLM coefficients evolve as a Gaussian
 % random walk across trials; the E-step is a forward-backward pass
 % over the spike-train likelihood and the M-step updates the
 % process-noise covariance, the history coefficient vector and the
 % state before trial 1.
 %
 % Extracted from DecodingAlgorithms.m (Phase 3 Task 3.2 Step F of the
 % 2026-05-19 nSTAT review action plan). DecodingAlgorithms.PPSS_* are
 % now thin deprecation shims that forward here.
 %
 % Static methods:
 % PPSS_EMFB -- Forward-backward EM variant.
 % PPSS_EM -- Main EM loop. Stops when the parameters settle.
 % PPSS_EStep -- Forward-backward E-step.
 % PPSS_MStep -- M-step: Q in closed form, gamma by Newton's method.
 % historyTerms -- Gradient and information of one trial for gamma.
 % fitResult -- FitResult with standard errors, AIC and BIC.
 % observedLogLikelihood -- Log-likelihood of the spikes (Eqs. A6-A7).
 % posteriorLogDet -- Log determinant of the posterior of all states.
 %
 % Cross-cluster calls in the E-step are rewired directly to
 % nstat.decoding.KalmanFilter.* (kalman_smootherFromFiltered) so EM
 % iterations do not emit the deprecation-shim warning on every pass.
 % Shared helpers prepareEMResults, ComputeStimulusCIs, and
 % estimateInfoMat remain as DecodingAlgorithms.* calls -- they are
 % unowned by any cluster and stay in DecodingAlgorithms.m until a
 % follow-up cleanup decides where they belong.
 %
 % Refs: Czanner et al. 2008, J Neurophysiol 99:2672-2693;
 %.B.6 SSGLM.

 methods (Static)
 function [xKFinal,WKFinal, WkuFinal,Qhat,gammahat,fitResults,stimulus,stimCIs,logll,QhatAll,gammahatAll,nIter]=PPSS_EMFB(A,Q0,x0,dN,fitType,delta,gamma0,windowTimes, numBasis,neuronName)
 % if(nargin<10 || isempty(neuronName))
 % neuronName = 1;
 % end
 dLikelihood(1)=inf;
 if(numel(Q0)==length(Q0)^2)
 Q0=diag(Q0); %turn Q into a vector
 end

 Qhat=Q0;
 gammahat=gamma0;
 xK0=x0;
 cnt=1; tol=1e-2; maxIter=2e3;
 tolAbs = nstat.Defaults.EM_TolAbs;
 tolRel = nstat.Defaults.EM_TolRel;
 llTol = nstat.Defaults.EM_LogLTol;
 stoppingCriteria=0;

 minTime=0;
 maxTime=(size(dN,2)-1)*delta;

 K=size(dN,1);
 if(~isempty(windowTimes))
 histObj = History(windowTimes,minTime,maxTime);
 for k=1:K
 nst{k} = nspikeTrain( (find(dN(k,:)==1)-1)*delta);
 nst{k}.setMinTime(minTime);
 nst{k}.setMaxTime(maxTime);
 HkAll{k} = histObj.computeHistory(nst{k}).dataToMatrix;
 end
 else
 for k=1:K
 HkAll{k} = 0;
 end
 gammahat=0;
 end

 HkAllR=HkAll(end:-1:1);
 % if(~isempty(windowTimes))
 % histObj = History(windowTimes,minTime,maxTime);
 % for k=K:-11:1
 % nstr{k} = nspikeTrain( (find(dN(k,:)==1)-1)*delta);
 % nstr{k}.setMinTime(minTime);
 % nstr{k}.setMaxTime(maxTime);
 % HkAllR{k} = histObj.computeHistory(nstr{k}).dataToMatrix;
 % end
 % else
 % for k=1:K
 % HkAllR{k} = 0;
 % end
 % gammahat=0;
 % end

 while(stoppingCriteria~=1 && cnt<maxIter)
 display('EMFB: Forward EM');
 [xK,WK, Wku,Qhat(:,cnt+1),gammahat(cnt+1,:),logll(cnt),~,~,nIter1,negLL,x0Pass]=nstat.decoding.SSGLM.PPSS_EM(A,Qhat(:,cnt),xK0,dN,fitType,delta,gammahat(cnt,:),windowTimes, numBasis,HkAll); 
 if(~negLL)
 display('EMFB: Backward EM');
 [xKR,~, ~,QhatR(:,cnt+1),gammahatR(cnt+1,:),logllR(cnt),~,~,nIter2,negLL]=nstat.decoding.SSGLM.PPSS_EM(A,Qhat(:,cnt+1),xK(:,end),flipud(dN),fitType,delta,gammahat(cnt+1,:),windowTimes, numBasis,HkAllR);
 if(~negLL)
 display('EMFB: Forward EM');

 [xK2,WK2, Wku2,Qhat2,gammahat2,logll2,~,~,nIter3,negLL2,x02]=nstat.decoding.SSGLM.PPSS_EM(A,QhatR(:,cnt+1),xKR(:,end),dN,fitType,delta,gammahatR(cnt+1,:),windowTimes, numBasis,HkAll);
 if(~negLL2)
 xK=xK2;
 WK=WK2;
 Wku=Wku2;
 Qhat(:,cnt+1) = Qhat2;
 gammahat(cnt+1,:) = gammahat2;
 logll(cnt) = logll2;
 x0Pass = x02;
 end
 end
 end

 if(cnt==1 || logll(cnt)>bestLL)
 bestPass = cnt; bestLL = logll(cnt); x0Final = x0Pass;
 xKFinal = xK; WKFinal = WK; WkuFinal = Wku;
 end

 xK0=xK(:,1);
 if(cnt==1)
 dLikelihood(cnt+1)=inf;
 else
 dLikelihood(cnt+1)=(logll(cnt)-logll(cnt-1));%./abs(logll(cnt-1));
 end
 cnt=cnt+1;

 % figure(1)
 % 
 % subplot(1,2,1); surf(xK);
 % subplot(1,2,2); plot(logll); ylabel('Log Likelihood');

 dQvals = abs(sqrt(Qhat(:,cnt))-sqrt(Qhat(:,cnt-1)));
 dGamma = abs(gammahat(cnt,:)-gammahat(cnt-1,:));
 dMax = max([dQvals',dGamma]);

 dQRel = max(abs(dQvals./sqrt(Qhat(:,cnt-1))));
 dGammaRel = max(abs(dGamma./gammahat(cnt-1,:)));
 dMaxRel = max([dQRel,dGammaRel]);
 % dMax
 % dMaxRel
 if(dMax<tolAbs && dMaxRel<tolRel)
 stoppingCriteria=1;
 display(['EMFB converged at iteration:' num2str(cnt) ' b/c change in params was within criteria']);
 end
 if(abs(dLikelihood(cnt))<llTol || dLikelihood(cnt)<0 || ~isfinite(logll(cnt-1)))
 stoppingCriteria=1;
 display(['EMFB stopped at iteration:' num2str(cnt) ' b/c the likelihood did not increase']);
 end

 end

 %States, variances and likelihood all come from the best pass
 QhatAll = Qhat;
 Qhat = QhatAll(:,bestPass+1);
 gammahatAll = gammahat;
 gammahat = gammahatAll(bestPass+1,:);
 logll = bestLL;

 McCI = 3000;

 nIter = [];%[nIter1,nIter2,nIter3];

 fitResults = nstat.decoding.SSGLM.fitResult(fitType,neuronName,dN,HkAll,A,x0Final,xKFinal,WKFinal,WkuFinal,Qhat,gammahat,windowTimes,delta);
 [stimCIs, stimulus] = DecodingAlgorithms.ComputeStimulusCIs(fitType,xKFinal,WkuFinal,delta,McCI);
 % 

 end
 function fitResults = fitResult(fitType,neuronName,dN,HkAll,A,x0,xK,WK,Wku,Q,gamma,windowTimes,delta)
 %FITRESULT summary of a fit, for PPSS_EMFB and nstColl.ssglm.
 %
 % x0 is the state before trial 1 with which xK, WK and Wku were found.
 numDraws = 100;
 [~,~,~,~,SumXkTerms] = nstat.decoding.SSGLM.PPSS_EStep(A,Q,x0,dN,HkAll,fitType,delta,gamma,size(xK,1));
 infoMat = DecodingAlgorithms.estimateInfoMat(fitType,dN,HkAll,A,x0,xK,WK,Wku,Q,gamma,windowTimes,SumXkTerms,delta,numDraws);
 fitResults = DecodingAlgorithms.prepareEMResults(fitType,neuronName,dN,HkAll,xK,WK,Q,gamma,windowTimes,delta,infoMat);
 end
 function [xKFinal,WKFinal, WkuFinal,Qhat,gammahat,logll,QhatAll,gammahatAll,nIter,negLL,x0hat]=PPSS_EM(A,Q0,x0,dN,fitType,delta,gamma0,windowTimes, numBasis,Hk)
 %PPSS_EM estimate the states and their parameters by EM.
 %
 % Czanner et al. (2008) estimate the variances of the states (Q), the
 % history coefficients (gamma) and the state before trial 1 (x0). Q0,
 % gamma0 and x0 are start values; Qhat, gammahat and x0hat are the
 % estimates. All outputs belong to the iteration with the highest logll,
 % the log-likelihood of the spikes.
 if(nargin<9 || isempty(numBasis))
 numBasis = 20;
 end
 if(nargin<8 || isempty(windowTimes))
 if(isempty(gamma0))
 windowTimes =[];
 else
 % numWindows =length(gamma0)+1; 
 windowTimes = 0:delta:(length(gamma0)+1)*delta;
 end
 end
 if(nargin<7)
 gamma0=[];
 end
 if(nargin<6 || isempty(delta))
 delta =.001;
 end
 if(nargin<5)
 fitType = 'poisson';
 end

 minTime=0;
 maxTime=(size(dN,2)-1)*delta;
 K=size(dN,1);

 tolAbs = nstat.Defaults.EM_TolAbs;
 tolRel = nstat.Defaults.EM_TolRel;
 llTol = nstat.Defaults.EM_LogLTol;
 maxIter = nstat.Defaults.EM_MaxIter;

 if(numel(Q0)==length(Q0)^2)
 Q0=diag(Q0); %turn Q into a vector
 end
 QhatAll = Q0(:);
 gammahatAll = reshape(gamma0,1,[]);
 x0All = x0(:);
 bestIter = 1; bestLL = -inf; lastLL = -inf;
 nIter = 0;
 stopReason = 'the limit on the number of iterations was reached';

 while(nIter<maxIter)
 nIter = nIter+1;
 Q = QhatAll(:,nIter);
 gamma = gammahatAll(nIter,:);
 x0 = x0All(:,nIter);
 [xK,WK,Wku,expectedLL,SumXkTerms] = nstat.decoding.SSGLM.PPSS_EStep(A,Q,x0,dN,Hk,fitType,delta,gamma,numBasis);
 currLL = nstat.decoding.SSGLM.observedLogLikelihood(expectedLL,WK,Wku);
 if(nIter==1 || currLL>bestLL)
 bestIter = nIter; bestLL = currLL;
 xKFinal = xK; WKFinal = WK; WkuFinal = Wku;
 end

 % M-step for the state before trial 1 (Eq. A5): the one from which trial 1
 % needs no step. The sum of the squared steps, from which Q follows,
 % changes with it.
 x0New = pinv(A)*xK(:,1);
 firstOld = xK(:,1)-A*x0;
 firstNew = xK(:,1)-A*x0New;
 SumXkTerms = SumXkTerms - firstOld*firstOld' + firstNew*firstNew';
 [Qnew,gammaNew] = nstat.decoding.SSGLM.PPSS_MStep(dN,Hk,fitType,xK,WK,gamma,delta,SumXkTerms,windowTimes);
 QhatAll(:,nIter+1) = Qnew(:);
 gammahatAll(nIter+1,:) = gammaNew;
 x0All(:,nIter+1) = x0New;

 sdOld = sqrt(max(Q,1e-30));
 change = abs([sqrt(max(Qnew(:),1e-30))-sdOld; gammaNew(:)-gamma(:); x0New-x0]);
 relChange = change./max(abs([sdOld; gamma(:); x0]),1e-30);
 if(max(change)<tolAbs && max(relChange)<tolRel)
 stopReason = 'change in params was within criteria';
 break;
 elseif(abs(currLL-lastLL)<llTol)
 stopReason = 'change in likelihood was within criteria';
 break;
 end
 lastLL = currLL;
 end
 display([' EM stopped at iteration# ' num2str(nIter) ' b/c ' stopReason]);

 Qhat = QhatAll(:,bestIter);
 gammahat = gammahatAll(bestIter,:);
 x0hat = x0All(:,bestIter);
 logll = bestLL;
 negLL = bestIter<nIter; %the likelihood fell after the returned iteration

 end

 function logll = observedLogLikelihood(expectedLL,WK,Wku)
 %OBSERVEDLOGLIKELIHOOD log-likelihood of the spikes, up to a constant.
 %
 % Czanner et al. (2008), Eqs. A6-A7: the expected complete-data
 % log-likelihood minus the expected log posterior of the states.
 % PPSS_EStep returns the first term only. That term can fall while the
 % likelihood rises (typically when Q grows from a small start value), so
 % it cannot tell EM when to stop. Returns -inf for a failed step.
 [R,~,K] = size(WK);
 % PPSS_EStep subtracts R*K*log(2*pi), twice the constant of Eq. A2.
 logll = expectedLL + R*K*(log(2*pi)+1/2) + ...
 1/2*nstat.decoding.SSGLM.posteriorLogDet(WK,Wku);
 if(~isfinite(logll))
 logll = -inf;
 end
 end

 function logdetW = posteriorLogDet(WK,Wku)
 %POSTERIORLOGDET log determinant of the joint posterior covariance of all states.
 %
 % The posterior is a Markov chain over trials, so the determinant is the
 % product of the determinants of Cov(x_k | x_{k+1}, spikes) and of the
 % covariance of the last trial. NaN if a covariance is not positive definite.
 K = size(WK,3);
 logdetW = 0;
 for k=1:K
 W = WK(:,:,k);
 if(k<K)
 W = W - Wku(:,:,k,k+1)*(WK(:,:,k+1)\Wku(:,:,k,k+1)');
 end
 [C,notPosDef] = chol((W+W')/2);
 if(notPosDef)
 logdetW = NaN;
 return;
 end
 logdetW = logdetW + 2*sum(log(diag(C)));
 end
 end

 % Subroutines for the PPSS_EM algorithm
 function [x_K,W_K,Wku,logll,sumXkTerms,sumPPll]=PPSS_EStep(A,Q,x0,dN,HkAll,fitType,delta,gamma,numBasis)

 minTime=0;
 maxTime=(size(dN,2)-1)*delta;

 if(~isempty(numBasis))
 basisWidth = (maxTime-minTime)/numBasis;
 sampleRate=1/delta;
 unitPulseBasis=nstColl.generateUnitImpulseBasis(basisWidth,minTime,maxTime,sampleRate);
 basisMat = unitPulseBasis.data;
 end
 if(numel(Q)==length(Q))
 Q=diag(Q); %turn Q into a diagonal matrix
 end
 [K,N] = size(dN); 
 R=size(basisMat,2);

 x_p = zeros( size(A,2), K );
 x_u = zeros( size(A,2), K );
 W_p = zeros( size(A,2),size(A,2), K);
 W_u = zeros( size(A,2),size(A,2), K );

 for k=1:K

 if(k==1)
 x_p(:,k) = A * x0;
 W_p(:,:,k) = Q;
 else
 x_p(:,k) = A * x_u(:,k-1);
 W_p(:,:,k) = A * W_u(:,:,k-1) * A' + Q;
 end

 sumValVec=zeros(size(W_p,1),1);
 sumValMat=zeros(size(W_p,2),size(W_p,2));

 if(strcmp(fitType,'poisson'))
 Hk=HkAll{k};
 Wk = basisMat*diag(W_p(:,:,k));
 stimK=basisMat*x_p(:,k);

 histEffect=exp(gamma*Hk')';
 stimEffect=exp(stimK);
 lambdaDelta =stimEffect.*histEffect;
 GradLogLD =basisMat;
 JacobianLogLD = zeros(R,R);
 GradLD = basisMat.*repmat(lambdaDelta,[1 R]);

 sumValVec = GradLogLD'*dN(k,:)' - diag(GradLD'*basisMat);
 sumValMat = GradLD'*basisMat;

 elseif(strcmp(fitType,'binomial'))
 Hk=HkAll{k};
 Wk = basisMat*diag(W_p(:,:,k));
 stimK=basisMat*x_p(:,k);

 lambdaDelta=exp(stimK+(gamma*Hk')')./(1+exp(stimK+(gamma*Hk')')); 
 GradLogLD =basisMat.*(repmat(1-lambdaDelta,[1 R]));
 JacobianLogLD = basisMat.*repmat(lambdaDelta.*(-1+lambdaDelta),[1 R]);
 GradLD = basisMat.*(repmat(lambdaDelta.*(1-lambdaDelta),[1 R]));
 JacobianLD = basisMat.*(repmat(lambdaDelta.*(1-lambdaDelta).*(1-2*lambdaDelta),[1 R])); % FIX (#59): was (1-2*lambdaDelta.^2); the canonical sigmoid 2nd derivative is sigma*(1-sigma)*(1-2*sigma) -- linear in sigma. All sibling call sites (DecodingAlgorithms.m:533, 603; SSGLM.m:458, 545) use the linear form; this was the lone outlier.

 sumValVec = GradLogLD'*dN(k,:)' - diag(GradLD'*basisMat);
 sumValMat = -diag(JacobianLogLD'*dN(k,:)')+ JacobianLD'*basisMat;

 end 

% invW_u = pinv(W_p(:,:,k))+ sumValMat;
% W_u(:,:,k) = pinv(invW_u);% +100*diag(eps*rand(size(W_p,1),1));
%
 % FIX (nstat-python#249): regularize the posterior covariance update.
 % For high-rate or sparse bins, lambdaDelta = exp(stimK).*histEffect can
 % reach e^30 ~ 1e13, making sumValMat (and hence invW_u) non-finite.
 % The bare inv + eig flow then either errors with "Eigenvalues did not
 % converge" or returns garbage. The Python port (PPSS_EStep) aborted EM
 % entirely on this. nstat.decoding.SSGLM.robustPsdInverse mirrors the
 % regularized update -- nan-scrub, symmetrize, ridge, inv with pinv
 % fallback, eigenvalue floor at eps -- and returns the same PSD matrix
 % the previous code did on well-conditioned input.
 invW_u = eye(size(W_p(:,:,k)))/W_p(:,:,k)+ sumValMat;
 W_u(:,:,k) = nstat.decoding.SSGLM.robustPsdInverse(invW_u, size(W_p,1));

 % FIX (nstat-python#249): bound the log-rate state so a diverged step
 % cannot poison the next iteration via x_p = A*x_u. Real states sit
 % near log(rate*delta) ~ [-12, 5]; |x| <= 50 corresponds to rate in
 % (e^-50, e^50)/delta -- far outside any physical neural firing rate.
 SSGLM_STATE_BOUND = 50;
 x_u(:,k) = max(-SSGLM_STATE_BOUND, ...
                min(SSGLM_STATE_BOUND, ...
                    x_p(:,k) + W_u(:,:,k)*(sumValVec)));

 end

 [x_K, W_K,Lk] = nstat.decoding.KalmanFilter.kalman_smootherFromFiltered(A, x_p, W_p, x_u, W_u);

 Wku=zeros(R,R,K,K);
 Dk = zeros(R,R,K);
 for k=1:K
 Wku(:,:,k,k)=W_K(:,:,k);
 if(k<K)
 Dk(:,:,k)=W_u(:,:,k)*A'/W_p(:,:,k+1); %From deJong and MacKinnon 1988
 end
 end

 for u=K:-1:2
 for k=(u-1):-1:1
 Wku(:,:,k,u)=Dk(:,:,k)*Wku(:,:,k+1,u);
 Wku(:,:,u,k)=Wku(:,:,k,u)';
 end
 end
 

 %All terms
 Sxkxkp1 = zeros(R,R);
 Sxkp1xkp1 = zeros(R,R);
 Sxkxk = zeros(R,R);
 for k=1:K-1
% Sxkxkp1 = Sxkxkp1+x_u(:,k)*x_K(:,k+1)'+...
% Lk(:,:,k)*(W_K(:,:,k+1)+(x_K(:,k+1)-x_p(:,k+1))*x_K(:,k+1)');
 Sxkxkp1 = Sxkxkp1+Wku(:,:,k,k+1)+x_K(:,k)*x_K(:,k+1)';
 Sxkp1xkp1 = Sxkp1xkp1+W_K(:,:,k+1)+x_K(:,k+1)*x_K(:,k+1)';
 Sxkxk = Sxkxk+W_K(:,:,k)+x_K(:,k)*x_K(:,k)';

 end

 sumXkTerms = Sxkp1xkp1-A*Sxkxkp1-Sxkxkp1'*A'+A*Sxkxk*A'+...
 W_K(:,:,1)+x_K(:,1)*x_K(:,1)' +... %expected value of xK(1)^2
 -A*x0*x_K(:,1)' -x_K(:,1)*x0'*A' +A*(x0*x0')*A';

 if(strcmp(fitType,'poisson'))
 sumPPll=0;
 for k=1:K
 Hk=HkAll{k};
 Wk = basisMat*diag(W_K(:,:,k));
 stimK=basisMat*x_K(:,k);
 histEffect=exp(gamma*Hk')';
 stimEffect=exp(stimK)+exp(stimK)/2.*Wk;
 % stimEffect=exp(stimK + Wk*0.5);
 ExplambdaDelta =stimEffect.*histEffect;
 ExplogLD = (stimK + (gamma*Hk')');
 sumPPll=sumPPll+sum(dN(k,:)'.*ExplogLD - ExplambdaDelta);

 end
 elseif(strcmp(fitType,'binomial'))

 sumPPll=0;
 for k=1:K
 Hk=HkAll{k};
 Wk = basisMat*diag(W_K(:,:,k));
 stimK=basisMat*x_K(:,k);
 lambdaDelta = exp(stimK+(gamma*Hk')')./(1+exp(stimK+(gamma*Hk')'));
 ExplambdaDelta=lambdaDelta+Wk.*(lambdaDelta.*(1-lambdaDelta).*(1-2*lambdaDelta))/2; 
 % logLD = stimK+(gamma*Hk')' - log(1+lambdaDelta)
 ExplogLD = stimK+(gamma*Hk')' - log(1+exp(stimK+(gamma*Hk')')) -Wk.*(lambdaDelta).*(1-lambdaDelta)*.5;
 %E(f(x)]=f(x_hat) + 1/2sigma_x^2 * d^2/dx*f(x_hat)
 %This is applied to log(1+exp(x_K))
 % 
 sumPPll=sumPPll+sum(dN(k,:)'.*ExplogLD - ExplambdaDelta);
 end

 end
 R=numBasis;

 logdetQ = sum(log(max(eig(Q),eps))); % det(Q) is 0 for many small variances
 logll = -R*K*log(2*pi)-K/2*logdetQ + sumPPll - 1/2*trace(pinv(Q)*sumXkTerms);

 end
 function [Qhat,gamma_new] = PPSS_MStep(dN,HkAll,fitType,x_K,W_K,gamma, delta,sumXkTerms,windowTimes)
 K=size(dN,1);
 N=size(dN,2);

 sumQ = diag(diag(sumXkTerms));
 Qhat = sumQ*(1/K);

 [vec,val]=eig(Qhat); val(val<=0)=0.00000001;
 Qhat =vec*val*vec';
 Qhat = (diag(Qhat));

 minTime=0;
 maxTime=(size(dN,2)-1)*delta;

 numBasis = size(x_K,1);
 if(~isempty(numBasis))
 basisWidth = (maxTime-minTime)/numBasis;
 sampleRate=1/delta;
 unitPulseBasis=nstColl.generateUnitImpulseBasis(basisWidth,minTime,maxTime,sampleRate);
 basisMat = unitPulseBasis.data;
 end

 gamma_new = gamma;

 % Without history windows HkAll{k} is the number 0. A start value of zero
 % does not mean that there is no history.
 if(~isempty(windowTimes) && size(HkAll{1},1)==N)
 % A window that never holds a spike (refractory period) has its optimum at
 % -inf. Its coefficient gets the limit below at once.
 spikes = 0; bins = 0;
 for k=1:K
 spikes = spikes+dN(k,:)*HkAll{k};
 bins = bins+sum(HkAll{k},1);
 end
 free = spikes>0 | bins==0;
 gamma_new(~free) = -1e1;
 converged=~any(free);
 iter = 1;
 maxIter=300;
 while(~converged && iter<maxIter)
 % disp([' - Newton-Raphson alg. iter #',num2str(iter)])
 gradQ=zeros(size(gamma_new,2),1);
 infoQ=zeros(size(gamma_new,2),size(gamma_new,2));
 for k=1:K
 Hk=HkAll{k};
 [gradk,infok]=nstat.decoding.SSGLM.historyTerms(fitType,dN(k,:)',Hk,...
 basisMat*x_K(:,k)+Hk*gamma_new',basisMat*diag(W_K(:,:,k)));
 gradQ = gradQ + gradk;
 infoQ = infoQ + infok;
 end

 step = zeros(size(gamma_new));
 step(free) = pinv(infoQ(free,free))*gradQ(free);
 if(any(isnan(step)))
 break;
 end
 % A full step from a far start value can jump to where a bin is certain
 % to hold a spike; the gradient is zero there.
 gamma_new = gamma_new+step/max([abs(step) 1]);
 if(max(abs(step))<10^-2)
 converged=1;
 end
 iter=iter+1;
 end
 %Keep gamma from getting too large since this effect is
 %exponentiated
 gamma_new(gamma_new>1e2)=1e1;
 gamma_new(gamma_new<-1e2)=-1e1;
 end

 % pause;
 end

 function [grad,info] = historyTerms(fitType,dNk,Hk,eta,Wk)
 %HISTORYTERMS one trial's gradient and information for the history coefficients.
 %
 % eta is the expected log rate (for 'binomial' the log odds) per bin at the
 % current coefficients, and Wk its variance. The two are the first and the
 % negative second derivative of the expected log-likelihood in PPSS_EStep,
 % which is taken to second order in eta. With Wk=0 they belong to known
 % states.
 if(strcmp(fitType,'poisson'))
 rate = exp(eta).*(1+Wk/2);
 slope = dNk-rate;
 weight = rate;
 elseif(strcmp(fitType,'binomial'))
 p = 1./(1+exp(-eta));
 v = p.*(1-p);
 slope = dNk.*(1-p-Wk/2.*v.*(1-2*p)) - v.*(1+Wk/2.*(1-6*v));
 weight = dNk.*v.*(1+Wk/2.*(1-6*v)) + v.*(1-2*p).*(1+Wk/2.*(1-12*v));
 end
 grad = Hk'*slope;
 info = (Hk.*repmat(weight,[1 size(Hk,2)]))'*Hk;
 end

 function W = robustPsdInverse(invW, dim, ridge)
 %ROBUSTPSDINVERSE invert a precision matrix and project to PSD, robust to
 % non-finite entries from extreme observed-information conditioning.
 %
 % Mirrors the original `inv` + eigenvalue-floor flow used in PPSS_EStep,
 % but is nan-safe and never aborts: scrub non-finite entries, symmetrize,
 % add a tiny ridge, attempt `inv` and fall back to `pinv` if the result
 % is non-finite, scrub again, run `eig`, floor non-positive eigenvalues
 % to eps. On well-conditioned input it returns the same PSD matrix the
 % previous code did (no behavioural change). On the extreme-conditioning
 % path that previously crashed the EM, it returns a near-zero PSD matrix
 % so the Kalman update degrades gracefully instead of poisoning the next
 % iteration with NaN/Inf entries.
 %
 % Mirrors nstat-python's _robust_psd_inverse (cajigaslab/nSTAT-python#249).
 if nargin < 3, ridge = 1e-12; end
 invW(~isfinite(invW)) = 0;
 invW = 0.5*(invW + invW.') + ridge*eye(dim);
 warnState = warning('off','MATLAB:singularMatrix');
 cleanupSing = onCleanup(@() warning(warnState)); %#ok<NASGU>
 warnState2 = warning('off','MATLAB:nearlySingularMatrix');
 cleanupNear = onCleanup(@() warning(warnState2)); %#ok<NASGU>
 W = inv(invW);
 if any(~isfinite(W(:)))
 W = pinv(invW);
 end
 W = 0.5*(W + W.');
 W(~isfinite(W)) = 0;
 try
 [vec, val] = eig(W);
 catch
 W = eye(dim) * max(ridge, eps);
 return
 end
 val(val <= 0) = eps;
 W = vec*val*vec.';
 W = 0.5*(W + W.');  % final symmetrize against round-off
 end
 end
end
