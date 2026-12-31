classdef SSGLM
 %SSGLM State-space GLM with random-walk drifting coefficients.
 %
 % Trial-drifting GLM coefficients estimated via expectation-maximization
 % (Czanner et al. 2008). The PP-GLM coefficients evolve as a Gaussian
 % random walk across trials; the E-step is a forward-backward pass
 % over the spike-train likelihood and the M-step updates the
 % process-noise covariance and the history coefficient vector.
 %
 % Extracted from DecodingAlgorithms.m (Phase 3 Task 3.2 Step F of the
 % 2026-05-19 nSTAT review action plan). DecodingAlgorithms.PPSS_* are
 % now thin deprecation shims that forward here.
 %
 % Static methods:
 % PPSS_EMFB -- Forward-backward EM variant.
 % PPSS_EM -- Main EM loop; stops on the parameters, returns the best step.
 % PPSS_EStep -- Forward-backward E-step.
 % PPSS_MStep -- Closed-form M-step (Q, gamma).
 % observedLogll -- Log-likelihood of the observed spikes (Eqs. A6-A7).
 % posteriorLogDet -- Log determinant of the joint posterior covariance.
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
 best=[]; % the pass with the highest log-likelihood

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
 gamma0=0;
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
 [xK,WK, Wku,Qhat(:,cnt+1),gammahat(cnt+1,:),logll(cnt),~,~,nIter1,negLL]=nstat.decoding.SSGLM.PPSS_EM(A,Qhat(:,cnt),xK0,dN,fitType,delta,gammahat(cnt,:),windowTimes, numBasis,HkAll); 
 if(~negLL)
 display('EMFB: Backward EM');
 [xKR,~, ~,QhatR(:,cnt+1),gammahatR(cnt+1,:),logllR(cnt),~,~,nIter2,negLL]=nstat.decoding.SSGLM.PPSS_EM(A,Qhat(:,cnt+1),xK(:,end),flipud(dN),fitType,delta,gammahat(cnt+1,:),windowTimes, numBasis,HkAllR);
 if(~negLL)
 display('EMFB: Forward EM');

 [xK2,WK2, Wku2,Qhat2,gammahat2,logll2,~,~,nIter3,negLL2]=nstat.decoding.SSGLM.PPSS_EM(A,QhatR(:,cnt+1),xKR(:,end),dN,fitType,delta,gammahatR(cnt+1,:),windowTimes, numBasis,HkAll);
 if(~negLL2)
 xK=xK2;
 WK=WK2;
 Wku=Wku2;
 Qhat(:,cnt+1) = Qhat2;
 gammahat(cnt+1,:) = gammahat2;
 logll(cnt) = logll2;

 end
 end
 end

 % FIX: keep the states with the variances of the same pass. The states
 % came from the last pass and Qhat from the best one.
 if(isempty(best) || logll(cnt)>best.logll)
 best=struct('xK',xK,'WK',WK,'Wku',Wku,'Qhat',Qhat(:,cnt+1),'gammahat',gammahat(cnt+1,:),'logll',logll(cnt));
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
 display(['EMFB stopped at iteration:' num2str(cnt) ' b/c the likelihood stopped rising']);
 end

 end

 xKFinal = best.xK;
 x0Final=xKFinal(:,1);
 WKFinal = best.WK;
 WkuFinal = best.Wku;
 QhatAll =Qhat;
 Qhat = best.Qhat;
 gammahatAll =gammahat;
 gammahat = best.gammahat;
 logll = best.logll;

 K=size(dN,1);
 SumXkTermsFinal = diag(Qhat(:,:,end))*K;
 McInfo=100;
 McCI = 3000;

 nIter = [];%[nIter1,nIter2,nIter3];
 
 
 % FitResult keeps the expected log-likelihood of the spikes given the
 % states, because its AIC counts the states of every trial as parameters.
 % Removing the state terms from logll (Eq. A6) leaves it.
 logllobs = logll-1/2*nstat.decoding.SSGLM.posteriorLogDet(WKFinal,WkuFinal)+K/2*sum(log(max(Qhat,eps)));

 InfoMat = DecodingAlgorithms.estimateInfoMat(fitType,dN,HkAll,A,x0Final,xKFinal,WKFinal,WkuFinal,Qhat,gammahat,windowTimes,SumXkTermsFinal,delta,McInfo);
 fitResults = DecodingAlgorithms.prepareEMResults(fitType,neuronName,dN,HkAll,xKFinal,WKFinal,Qhat,gammahat,windowTimes,delta,InfoMat,logllobs);
 [stimCIs, stimulus] = DecodingAlgorithms.ComputeStimulusCIs(fitType,xKFinal,WkuFinal,delta,McCI);
 % 

 end
 function [xKFinal,WKFinal, WkuFinal,Qhat,gammahat,logll,QhatAll,gammahatAll,nIter,negLL]=PPSS_EM(A,Q0,x0,dN,fitType,delta,gamma0,windowTimes, numBasis,Hk)
 %PPSS_EM EM for the state-space GLM (Czanner et al. 2008).
 %
 % The loop ends when the parameters settle, when the log-likelihood changes
 % by less than nstat.Defaults.EM_LogLTol, or after nstat.Defaults.EM_MaxIter
 % steps. It returns the step with the highest log-likelihood of the observed
 % spikes. The E-step is approximate, so that value can fall; a fall does not
 % end the loop.
 %
 % logll -- log-likelihood of the observed spikes at the returned step
 % QhatAll -- one column per step, start value first
 % gammahatAll -- one row per step, start value first
 % nIter -- number of steps; EM_MaxIter means that the limit was reached
 % negLL -- 1 if the log-likelihood fell after the returned step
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

 if(numel(Q0)==length(Q0)^2)
 Q0=diag(Q0); %turn Q into a vector
 end
 QhatAll=Q0(:);
 gammahatAll=gamma0(:)';
 best=[];
 lastLL=-inf;
 nIter=0;

 % FIX: the loop ended when the expected complete-data log-likelihood
 % (Eq. A2) fell. That value falls at once when Q has to grow from Q0, so
 % EM returned Q0 after two or three steps. The likelihood of the spikes
 % needs the second term of Eq. A6; see observedLogll.
 while(nIter<nstat.Defaults.EM_MaxIter)
 Qcur=QhatAll(:,end);
 gammacur=gammahatAll(end,:);
 [xK,WK,Wku,expectedLL,SumXkTerms]=nstat.decoding.SSGLM.PPSS_EStep(A,Qcur,x0,dN,Hk,fitType,delta,gammacur,numBasis);
 ll=nstat.decoding.SSGLM.observedLogll(expectedLL,WK,Wku);
 nIter=nIter+1;
 if(isempty(best) || ll>best.logll)
 best=struct('step',nIter,'xK',xK,'WK',WK,'Wku',Wku,'logll',ll);
 end

 [Qnew,gammanew]=nstat.decoding.SSGLM.PPSS_MStep(dN,Hk,fitType,xK,WK,gammacur,delta,SumXkTerms,windowTimes);
 QhatAll(:,end+1)=Qnew; %#ok<AGROW>
 gammahatAll(end+1,:)=gammanew; %#ok<AGROW>

 sdcur=sqrt(max(Qcur,1e-30));
 change=[abs(sqrt(max(Qnew(:),1e-30))-sdcur);abs(gammanew-gammacur)'];
 relChange=change./[sdcur;max(abs(gammacur),1e-30)'];
 if(max(change)<nstat.Defaults.EM_TolAbs && max(relChange)<nstat.Defaults.EM_TolRel)
 display([' EM converged at iteration# ' num2str(nIter) ' b/c change in params was within criteria']);
 break;
 end
 if(abs(ll-lastLL)<nstat.Defaults.EM_LogLTol)
 display([' EM converged at iteration# ' num2str(nIter) ' b/c change in likelihood was within criteria']);
 break;
 end
 lastLL=ll;
 end

 xKFinal=best.xK;
 WKFinal=best.WK;
 WkuFinal=best.Wku;
 Qhat=QhatAll(:,best.step);
 gammahat=gammahatAll(best.step,:);
 logll=best.logll;
 negLL=double(best.step<nIter);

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
 Tk = zeros(R,R,K-1);
 for k=1:K
 Wku(:,:,k,k)=W_K(:,:,k);
 end

 for u=K:-1:2
 for k=(u-1):-1:1
 Tk(:,:,k)=A;
% Dk(:,:,k)=W_u(:,:,k)*Tk(:,:,k)'*pinv(W_p(:,:,k)); %From deJong and MacKinnon 1988
 Dk(:,:,k)=W_u(:,:,k)*Tk(:,:,k)'/(W_p(:,:,k+1)); %From deJong and MacKinnon 1988
 Wku(:,:,k,u)=Dk(:,:,k)*Wku(:,:,k+1,u);
 Wku(:,:,u,k)=Wku(:,:,k,u);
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
 sumPPll=sumPPll+sum(dN(k,:)'.*ExplogLD - ExplambdaDelta); % FIX: was the last trial only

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
 sumPPll=sumPPll+sum(dN(k,:)'.*ExplogLD - ExplambdaDelta); % FIX: was the last trial only
 end

 end
 R=numBasis;

 % FIX: sum of logs. det(Q) underflows to 0 for many small variances.
 logdetQ = sum(log(max(eig(Q),eps)));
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

 if(~isempty(windowTimes) && all(gamma_new~=0))
 converged=0;
 iter = 1;
 maxIter=300;
 while(~converged && iter<maxIter)
 % disp([' - Newton-Raphson alg. iter #',num2str(iter)])
 if(strcmp(fitType,'poisson'))

 gradQ=zeros(size(gamma_new,2),1);
 jacQ =zeros(size(gamma_new,2),size(gamma_new,2));
 for k=1:K
 Hk=HkAll{k};

 Wk = basisMat*diag(W_K(:,:,k));
 stimK=basisMat*(x_K(:,k));
 histEffect=exp(gamma_new*Hk')';
 stimEffect=exp(stimK)+exp(stimK)/2.*Wk;
 % stimEffect=exp(stimK+Wk*0.5);
 lambdaDelta = stimEffect.*histEffect;

 gradQ = gradQ + Hk'*dN(k,:)' - Hk'*lambdaDelta;
 % jacQ = jacQ - diag(diag((Hk.*repmat(lambdaDelta,[1 size(Hk,2)]))'*Hk));
 jacQ = jacQ - (Hk.*repmat(lambdaDelta,[1 size(Hk,2)]))'*Hk;
 end

 elseif(strcmp(fitType,'binomial'))
 gradQ=zeros(size(gamma_new,2),1);
 jacQ =zeros(size(gamma_new,2),size(gamma_new,2));
 for k=1:K
 Hk=HkAll{k};

 Wk = basisMat*diag(W_K(:,:,k));
 stimK=basisMat*(x_K(:,k));

 histEffect=exp(gamma_new*Hk')';
 stimEffect=exp(stimK);
 % stimEffect=exp(stimK+Wk*0.5);
 C = stimEffect.*histEffect;
 M = 1./C;
 lambdaDelta = exp(stimK+(gamma*Hk')')./(1+exp(stimK+(gamma*Hk')'));
 ExpLambdaDelta = lambdaDelta+Wk.*(lambdaDelta.*(1-lambdaDelta).*(1-2*lambdaDelta))/2;
 ExpLDSquaredTimesInvExp = (lambdaDelta).^2.*1./C;
 ExpLDCubedTimesInvExpSquared = (lambdaDelta).^3.*M.^2 +Wk/2.*(3.*M.^4.*lambdaDelta.^3+12.*lambdaDelta.^3.*M.^3-12.*M.^4.*lambdaDelta.^4);

 % ExpLambdaDeltaTimesExp = C.*lambdaDelta + (2.*C.*lambdaDelta-3*C.*lambdaDelta.*lambdaDelta).*Wk/2;
 % ExpLambdaDeltaTimesExpSquared = C.^2.*lambdaDelta + (7.*C.^2.*lambdaDelta-5*C.^2.*lambdaDelta.*lambdaDelta).*Wk/2;

 % lambdaDelta = C./(1+C);

 % gradQ = gradQ + (Hk.*repmat(1-lambdaDelta,[1,size(Hk,2)]))'*dN(k,:)'...
 % - (Hk.*repmat(C,[1,size(Hk,2)]))'*lambdaDelta;
 % jacQ = jacQ - (Hk.*repmat(C.*lambdaDelta.*dN(k,:)',[1,size(Hk,2)]))'*Hk...
 % - (Hk.*repmat(lambdaDelta,[1,size(Hk,2)]))'*Hk...
 % - (Hk.*repmat(C.^2.*lambdaDelta,[1,size(Hk,2)]))'*Hk;
 gradQ = gradQ + (Hk.*repmat(1-ExpLambdaDelta,[1,size(Hk,2)]))'*dN(k,:)'...
 - (Hk.*repmat(ExpLDSquaredTimesInvExp./lambdaDelta,[1,size(Hk,2)]))'*lambdaDelta;
 jacQ = jacQ - (Hk.*repmat(ExpLDSquaredTimesInvExp.*dN(k,:)',[1,size(Hk,2)]))'*Hk...
 - (Hk.*repmat(ExpLDSquaredTimesInvExp,[1,size(Hk,2)]))'*Hk...
 - (Hk.*repmat(2*ExpLDCubedTimesInvExpSquared,[1,size(Hk,2)]))'*Hk;

 end

 end

 gamma_newTemp = (gamma_new'-pinv(jacQ)*gradQ)';
 if(any(isnan(gamma_newTemp)))
 gamma_newTemp = gamma_new;
 % gradQ=max(gradQ,-10);
 % gradQ=min(gradQ,10);
 % gamma_newTemp = (gamma_new' - jacQ\gradQ)';
 % if(any(isnan(gamma_newTemp)))
 % if(isinf(gamma_new))
 % gamma_newTemp(isinf(gamma_new))=-5;
 % else
 % gamma_newTemp=gamma_new; 
 % end
 % 
 % end
 % elseif(abs(gamma_newTemp)>1e1)
 % gamma_newTemp = sign(gamma_newTemp)*1e1;
 end
 mabsDiff = max(abs(gamma_newTemp - gamma_new));
 if(mabsDiff<10^-2)
 converged=1;
 end
 gamma_new=gamma_newTemp;
 iter=iter+1;
 end
 %Keep gamma from getting too large since this effect is
 %exponentiated
 gamma_new(gamma_new>1e2)=1e1;
 gamma_new(gamma_new<-1e2)=-1e1;
 end

 % pause;
 end

 function logll = observedLogll(expectedLogll,WK,Wku)
 %OBSERVEDLOGLL log-likelihood of the spikes of a state-space GLM, up to a
 % constant (Czanner et al. 2008, Eqs. A6-A7): the expected complete-data
 % log-likelihood, which PPSS_EStep returns, minus the expected log posterior
 % of the states. Returns -Inf for a failed step.
 [R,~,K]=size(WK);
 % PPSS_EStep subtracts R*K*log(2*pi), twice the constant of Eq. A2.
 logll=expectedLogll+R*K*(log(2*pi)+0.5)+0.5*nstat.decoding.SSGLM.posteriorLogDet(WK,Wku);
 if(~isfinite(logll))
 logll=-inf;
 end
 end

 function logdet = posteriorLogDet(WK,Wku)
 %POSTERIORLOGDET log determinant of the joint posterior covariance of the
 % states of all trials. The posterior is a Markov chain over trials, so the
 % determinant is the product of the determinants of Cov(x_k | x_(k+1), spikes)
 % and of the last trial. Returns NaN when a covariance is not positive definite.
 K=size(WK,3);
 logdet=0;
 for k=1:K
 S=WK(:,:,k);
 if(k<K)
 C=Wku(:,:,k,k+1);
 S=S-C*(WK(:,:,k+1)\C');
 end
 if(any(~isfinite(S(:))))
 logdet=NaN;
 return;
 end
 [L,notPD]=chol((S+S')/2);
 if(notPD)
 logdet=NaN;
 return;
 end
 logdet=logdet+2*sum(log(diag(L)));
 end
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
