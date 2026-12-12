%% Amphibious Drone Electronics Enclosure - 2D Cross-Section Thermal Model
% Transverse (circular) cross-section of the sealed PVC tube at the ESC
% location, with ONE heat source (ESC) on the BOTTOM and ONE on the TOP.
%
% What is resolved that the 1-D axial model could not show:
%   * natural convection of the internal air (buoyant plumes off both ESCs)
%   * the bottom ESC's plume washing over the top ESC (top runs hotter)
%   * thermal stratification: hot air collecting at the top of the tube
%   * wall temperature varying around the circumference (top vs bottom)
%
% Physics (per unit length along the tube axis):
%   air      : 2-D incompressible Boussinesq flow, stream function-vorticity,
%              semi-Lagrangian advection + implicit diffusion
%   ESCs     : lumped (isothermal) nodes, heated by P_loss/L_esc, exchange heat
%              with air by conduction/convection through the grid and with the
%              wall by radiation
%   wall     : ring of Nth lumped PVC sectors, conducting around the
%              circumference and through the wall to ambient (air or water)
%
% Outputs over time: average air temp, peak air temp, both ESC temps, inner
% and outer wall surface temps (mean / max / top / bottom).
%
% IMPORTANT MODEL LIMITS
%   * 2-D = infinitely long ESCs. Real ESCs are 2.7 in long in an 18 in tube,
%     so axial heat spreading is ignored -> this is a CONSERVATIVE (hot) case.
%   * Each source is ONE ESC's heat per unit ESC length. Set p.ESC_per_source
%     = 2 to lump two ESCs into each source (4-ESC equivalent).
%   * No fan here (a fan is a 3-D effect); see drone_thermal_model_v3.m.
%   * ESC-to-wall radiation uses a simple distance-weighted view; no
%     ESC-to-ESC radiation.
%   * Stair-stepped circular boundary, laminar flow (Ra ~ 1e6), constant
%     air properties.
%
% Runtime: ~60,000 time steps per case (2-5 minutes each in MATLAB).
% Requires MATLAB R2018b or newer (decomposition, yline, sgtitle).

clear; clc; close all;

%% 1. USER-ADJUSTABLE INPUTS

% Geometry
p.ID_in       = 2 + 23/64;       % tube inner diameter [in]
p.OD_in       = 2.5;             % tube outer diameter [in]
p.L_in        = 18;              % tube length [in] (only used for other-electronics heat)
p.esc_L_in    = 2.7;             % ESC length along tube [in]
p.esc_W_in    = 1.1;             % ESC width  (horizontal in cross-section) [in]
p.esc_H_in    = 0.28;            % ESC thickness (vertical in cross-section) [in]
p.esc_center_y_mm = 20;          % ESC centerline distance above/below tube axis [mm]
% Tube inner radius is ~30.1 mm, so 20 mm puts each ESC ~6.5 mm from the wall.

% Heat sources
p.ESC_per_source = 1;            % number of ESCs lumped into each source (1 or 2)
p.V_batt      = 14.8;            % battery voltage [V]
p.I_bottom    = 7.5;             % current of the BOTTOM ESC [A]
p.I_top       = 7.5;             % current of the TOP ESC [A]
p.ESC_eff     = 0.96;            % assumed ESC efficiency
p.P_other_W   = 2.0;             % other electronics heat [W], spread over the air

% ESC / wall properties
p.m_ESC       = 0.025;           % mass of one ESC [kg]
p.cp_ESC      = 900;             % ESC effective heat capacity [J/kg-K]
p.emissivity  = 0.85;
p.k_PVC       = 0.16;
p.rho_PVC     = 1400;
p.cp_PVC      = 900;

% Air properties (about 45-50 C)
p.k_air       = 0.027;           % [W/m-K]
p.rho_air     = 1.18;            % [kg/m^3]
p.cp_air      = 1005;            % [J/kg-K]
p.nu_air      = 1.7e-5;          % kinematic viscosity [m^2/s]
p.beta        = 1/323;           % thermal expansion coefficient [1/K]

% External conditions
p.T_air_C     = 25;
p.T_water_C   = 20;
p.h_ext_air   = 8;
p.h_ext_water = 150;

% Simulation / numerics
p.t_end_min   = 20;
p.T_initial_C = 25;
p.dt          = 0.02;            % time step [s]. Do NOT exceed ~0.03 (unstable).
p.N_cells_across = 80;           % grid cells across the inner diameter
p.N_theta     = 72;              % wall sectors around the circumference
p.rec_every_s = 10;              % history sampling interval [s]

%% 2. RUN

fprintf('Running external WATER case...\n');
R_wat = runCrossSection(p,p.T_water_C,p.h_ext_water);
fprintf('Running external AIR case...\n');
R_air = runCrossSection(p,p.T_air_C,p.h_ext_air);

%% 3. PLOTS

plotHistory(R_air,'2-D cross-section: external air',[0.85 0.2 0.1]);
plotHistory(R_wat,'2-D cross-section: external water',[0.1 0.3 0.85]);
plotField(R_air,'External air, end of run');
plotField(R_wat,'External water, end of run');

figure('Name','Air vs water','Color','w');
plot(R_air.t,max(R_air.Teb,R_air.Tet),'r-','LineWidth',2); hold on;
plot(R_wat.t,max(R_wat.Teb,R_wat.Tet),'b-','LineWidth',2);
plot(R_air.t,R_air.Tpeak,'r--','LineWidth',1.5);
plot(R_wat.t,R_wat.Tpeak,'b--','LineWidth',1.5);
yline(80,'k:','80°C ref');
grid on; xlabel('Time [min]'); ylabel('[°C]');
title('Hottest ESC (solid) and peak air (dashed)');
legend('Max ESC, air','Max ESC, water','Peak air, air','Peak air, water','Location','best');

%% 4. PRINT RESULTS

fprintf('\nHeat per source: bottom %.2f W, top %.2f W per ESC-equivalent (x%d)\n', ...
    p.V_batt*p.I_bottom*(1-p.ESC_eff),p.V_batt*p.I_top*(1-p.ESC_eff),p.ESC_per_source);
printResults('WATER',R_wat);
printResults('AIR',R_air);

%% LOCAL FUNCTIONS

function R = runCrossSection(p,Tamb,hext)
    inch = 0.0254; sig = 5.670374419e-8; grav = 9.81;
    ri = (p.ID_in*inch)/2;  ro = (p.OD_in*inch)/2;
    W  = p.esc_W_in*inch;   H  = p.esc_H_in*inch;
    yc = p.esc_center_y_mm*1e-3;
    Lesc = p.esc_L_in*inch; Ltube = p.L_in*inch;
    Nth = p.N_theta; Nin = p.N_cells_across;
    N = Nin + 4; h = 2*ri/Nin; dt = p.dt;
    alpha = p.k_air/(p.rho_air*p.cp_air);
    nu = p.nu_air;

    %% grid and masks (arrays indexed A(iy,ix), iy increasing upward)
    x = ((1:N)-(N+1)/2)*h;
    [X,Y] = meshgrid(x,x);
    escb  = (abs(X)<=W/2) & (abs(Y+yc)<=H/2);     % bottom ESC cells
    esct  = (abs(X)<=W/2) & (abs(Y-yc)<=H/2);     % top ESC cells
    fluid = (hypot(X,Y)<ri) & ~escb & ~esct;
    nF = nnz(fluid);
    idx = zeros(N,N); idx(fluid) = 1:nF;
    [iy,ix] = find(fluid);
    linC = (ix-1)*N + iy;                          % linear index of fluid cells
    k = (1:nF)';

    % node id of every solid cell: 1..Nth wall sectors, Nth+1 bottom ESC, Nth+2 top ESC
    th = atan2(Y,X);
    node = mod(floor((th+pi)/(2*pi)*Nth),Nth) + 1;
    node(escb) = Nth+1;
    node(esct) = Nth+2;

    %% sparse operators
    shifts = [1 0; -1 0; 0 1; 0 -1];               % [dy dx]
    rows = []; cols = []; br = []; bc = []; fn = [];
    for q = 1:4
        jy = iy + shifts(q,1);
        jx = ix + shifts(q,2);
        jl = (jx-1)*N + jy;
        nb = fluid(jl);
        rows = [rows; k(nb)];                      %#ok<AGROW>
        cols = [cols; idx(jl(nb))];                %#ok<AGROW>
        br   = [br;   k(~nb)];                     %#ok<AGROW>
        bc   = [bc;   jl(~nb)];                    %#ok<AGROW>
        fn   = [fn;   node(jl(~nb))];              %#ok<AGROW>
    end
    Lff = sparse(rows,cols,ones(numel(rows),1)/h^2,nF,nF) - (4/h^2)*speye(nF);
    Bs  = sparse(br,bc,ones(numel(br),1)/h^2,nF,N*N);    % solid-neighbor coupling
    ff  = br;                                            % fluid cell of each solid face

    bset = unique(bc);                             % boundary solid cells
    bnode = node(bset);
    bpos = zeros(N*N,1); bpos(bset) = (1:numel(bset))';
    sr = bpos(bc);
    cnt = accumarray(sr,1,[numel(bset) 1]);
    Mb = sparse(sr,br,-2/h^2./cnt(sr),numel(bset),nF);   % Thom wall vorticity

    valid = false(N*N,1); valid(bset) = true; valid(linC) = true;
    interior = true(nF,1); interior(ff) = false;         % air not touching a solid

    dPsi = decomposition(-Lff,'chol');
    dW   = decomposition(speye(nF) - dt*nu*Lff,'chol');
    dT   = decomposition(speye(nF) - dt*alpha*Lff,'chol');

    %% wall ring and ESC parameters
    dth = 2*pi/Nth;
    thj = ((1:Nth)'-0.5)/Nth*2*pi - pi;
    xw = ri*cos(thj); yw = ri*sin(thj);
    w_b = 1./hypot(xw,yw+yc); w_b = w_b/sum(w_b);        % radiation weights, bottom ESC
    w_t = 1./hypot(xw,yw-yc); w_t = w_t/sum(w_t);        % radiation weights, top ESC
    Cw    = p.rho_PVC*p.cp_PVC*pi*(ro^2-ri^2)/Nth;       % J/m-K per sector
    Rcond = log(ro/ri)/(p.k_PVC*dth);
    Rext  = 1/(hext*ro*dth);
    Gw    = 1/(Rcond+Rext);                              % sector to ambient [W/m-K]
    Gc    = p.k_PVC*(ro-ri)/(ri*dth);                    % circumferential conduction
    Aper  = 2*(W+H);                                     % ESC perimeter [m]
    nesc  = p.ESC_per_source;
    Pbt   = p.V_batt*p.I_bottom*(1-p.ESC_eff)/Lesc*nesc; % W/m
    Ptp   = p.V_batt*p.I_top   *(1-p.ESC_eff)/Lesc*nesc;
    Ce    = nesc*p.m_ESC*p.cp_ESC/Lesc;                  % J/m-K
    qvol  = (p.P_other_W/Ltube)/(nF*h*h);                % W/m^3 in the air
    iBot  = floor(Nth/4)+1;  iTop = floor(3*Nth/4)+1;    % sectors at 6 and 12 o'clock

    %% state
    T  = p.T_initial_C*ones(nF,1);
    w  = zeros(nF,1);
    Tn = p.T_initial_C*ones(Nth+2,1);                    % [wall sectors; ESC bottom; ESC top]
    Tfull = zeros(N*N,1); wfull = zeros(N*N,1);

    nsteps = round(p.t_end_min*60/dt);
    nrec   = round(p.rec_every_s/dt);
    nh = floor(nsteps/nrec)+1;
    H_ = struct('t',zeros(nh,1),'Tavg',zeros(nh,1),'Tpeak',zeros(nh,1), ...
        'Teb',zeros(nh,1),'Tet',zeros(nh,1),'Twm',zeros(nh,1),'Twx',zeros(nh,1), ...
        'Twb',zeros(nh,1),'Twt',zeros(nh,1),'Tom',zeros(nh,1),'Tox',zeros(nh,1));
    irec = 0; t = 0; maxCFL = 0; tic;
    fracOut = Rext/(Rcond+Rext);

    for n = 0:nsteps
        Tfull(linC) = T;  Tfull(bset) = Tn(bnode);
        if mod(n,nrec) == 0
            irec = irec+1;
            Tw = Tn(1:Nth);
            Tout = Tamb + (Tw-Tamb)*fracOut;
            H_.t(irec)=t/60;       H_.Tavg(irec)=mean(T);   H_.Tpeak(irec)=max(T(interior));
            H_.Teb(irec)=Tn(Nth+1); H_.Tet(irec)=Tn(Nth+2);
            H_.Twm(irec)=mean(Tw); H_.Twx(irec)=max(Tw);
            H_.Twb(irec)=Tw(iBot); H_.Twt(irec)=Tw(iTop);
            H_.Tom(irec)=mean(Tout); H_.Tox(irec)=max(Tout);
            if mod(irec-1,12) == 0
                fprintf('  t = %5.1f min   ESC %.1f / %.1f C   avg air %.1f C   (%.0f s elapsed)\n', ...
                    t/60,Tn(Nth+1),Tn(Nth+2),mean(T),toc);
            end
        end
        if n == nsteps, break; end

        % stream function and velocity
        psi = dPsi\w;
        psif = zeros(N*N,1); psif(linC) = psi;
        u =  (psif(linC+1) - psif(linC-1))/(2*h);
        v = -(psif(linC+N) - psif(linC-N))/(2*h);
        maxCFL = max(maxCFL,max(abs([u;v]))*dt/h);

        % wall vorticity (Thom) and semi-Lagrangian advection
        wfull(linC) = w;  wfull(bset) = Mb*psi;
        wa = semiLag(wfull,u,v,ix,iy,dt,h,N,valid);  bad = isnan(wa); wa(bad) = w(bad);
        Ta = semiLag(Tfull,u,v,ix,iy,dt,h,N,valid);  bad = isnan(Ta); Ta(bad) = T(bad);

        % buoyancy source and implicit diffusion
        dTdx = (Tfull(linC+N) - Tfull(linC-N))/(2*h);
        w = dW\(wa + dt*grav*p.beta*dTdx + dt*nu*(Bs*wfull));
        T = dT\(Ta + dt*alpha*(Bs*Tfull) + dt*qvol/(p.rho_air*p.cp_air));

        % heat flow from each node (wall sector / ESC) into the air
        qf = p.k_air*(Tn(fn) - T(ff));
        Q  = accumarray(fn,qf,[Nth+2 1]);

        % ESC <-> wall radiation (distance-weighted view of the wall)
        Tw = Tn(1:Nth);
        Twe_b = sum(w_b.*Tw);  Twe_t = sum(w_t.*Tw);
        Qr_b = p.emissivity*sig*Aper*((Tn(Nth+1)+273.15)^4 - (Twe_b+273.15)^4);
        Qr_t = p.emissivity*sig*Aper*((Tn(Nth+2)+273.15)^4 - (Twe_t+273.15)^4);

        circ = Gc*(circshift(Tw,1) + circshift(Tw,-1) - 2*Tw);
        dTw  = (-Q(1:Nth) + Qr_b*w_b + Qr_t*w_t - Gw*(Tw-Tamb) + circ)/Cw;
        Tn(Nth+1) = Tn(Nth+1) + dt*(Pbt - Q(Nth+1) - Qr_b)/Ce;
        Tn(Nth+2) = Tn(Nth+2) + dt*(Ptp - Q(Nth+2) - Qr_t)/Ce;
        Tn(1:Nth) = Tw + dt*dTw;
        t = t + dt;
    end

    fprintf('  done: %.0f s runtime, max CFL %.1f, %d air cells\n',toc,maxCFL,nF);

    R = H_;
    R.T = T; R.Tn = Tn; R.psi = dPsi\w;
    R.fluid = fluid; R.escb = escb; R.esct = esct; R.x = x; R.N = N; R.ri = ri; R.Nth = Nth;
    R.Tamb = Tamb; R.fracOut = fracOut;
    R.Q_gen = Pbt + Ptp + p.P_other_W/Ltube;             % W/m
    R.Q_wall = sum(Gw*(Tn(1:Nth)-Tamb));                 % W/m leaving through the wall
end

function out = semiLag(Ffull,u,v,ix,iy,dt,h,N,valid)
    % back-trace each fluid cell and bilinearly interpolate; only valid
    % (fluid or wall-boundary) corner cells contribute. NaN = no valid corner.
    dx = min(max(ix - u*dt/h,1),N-1e-4);
    dy = min(max(iy - v*dt/h,1),N-1e-4);
    x0 = floor(dx); y0 = floor(dy);
    fx = dx - x0;   fy = dy - y0;
    num = zeros(size(dx)); den = zeros(size(dx));
    for q = 1:4
        switch q
            case 1, ox = 0; oy = 0; wt = (1-fx).*(1-fy);
            case 2, ox = 1; oy = 0; wt = fx.*(1-fy);
            case 3, ox = 0; oy = 1; wt = (1-fx).*fy;
            case 4, ox = 1; oy = 1; wt = fx.*fy;
        end
        lin = (x0+ox-1)*N + (y0+oy);
        wv = wt.*valid(lin);
        num = num + wv.*Ffull(lin);
        den = den + wv;
    end
    out = num./den;
    out(den < 1e-12) = NaN;
end

function plotHistory(R,ttl,col)
    figure('Name',ttl,'Color','w','Position',[100 100 1000 700]);

    subplot(2,2,1);
    plot(R.t,R.Tavg,'-','Color',col,'LineWidth',2); hold on;
    plot(R.t,R.Tpeak,'--','Color',col,'LineWidth',2);
    grid on; xlabel('Time [min]'); ylabel('[°C]');
    title('Internal air'); legend('Average','Peak (free air)','Location','best');

    subplot(2,2,2);
    plot(R.t,R.Teb,'b-','LineWidth',1.8); hold on;
    plot(R.t,R.Tet,'r-','LineWidth',1.8);
    grid on; xlabel('Time [min]'); ylabel('[°C]');
    title('ESC temperatures'); legend('Bottom ESC','Top ESC','Location','best');

    subplot(2,2,3);
    plot(R.t,R.Twm,'-','Color',col,'LineWidth',2); hold on;
    plot(R.t,R.Twt,':','Color',col,'LineWidth',1.8);
    plot(R.t,R.Twb,'-.','Color',col,'LineWidth',1.8);
    plot(R.t,R.Tom,'--','Color',col,'LineWidth',2);
    plot(R.t,R.Tox,'--','Color',0.5*col,'LineWidth',1.5);
    grid on; xlabel('Time [min]'); ylabel('[°C]');
    title('Enclosure surface');
    legend('Inner mean','Inner top','Inner bottom','Outer mean','Outer max','Location','best');

    subplot(2,2,4);
    plot(R.t,max(R.Teb,R.Tet),'r-','LineWidth',2); hold on;
    plot(R.t,R.Tpeak,'m-','LineWidth',1.6);
    plot(R.t,R.Tavg,'g-','LineWidth',1.6);
    plot(R.t,R.Twm,'b-','LineWidth',1.6);
    plot(R.t,R.Tom,'c-','LineWidth',1.6);
    yline(80,'k--','80°C ref');
    grid on; xlabel('Time [min]'); ylabel('[°C]');
    title('All together');
    legend('Max ESC','Peak air','Avg air','Inner wall (mean)','Outer surface (mean)','Location','best');

    sgtitle(ttl);
end

function plotField(R,ttl)
    N = R.N; x = R.x*1e3;
    Tg = nan(N,N);  Tg(R.fluid) = R.T;
    Tg(R.escb) = R.Tn(R.Nth+1);  Tg(R.esct) = R.Tn(R.Nth+2);
    psig = nan(N,N); psig(R.fluid) = R.psi;
    phi = linspace(0,2*pi,200);

    figure('Name',ttl,'Color','w','Position',[100 100 950 480]);
    subplot(1,2,1);
    imagesc(x,x,Tg,'AlphaData',~isnan(Tg)); set(gca,'YDir','normal');
    axis equal tight; colorbar; hold on;
    contour(x,x,psig,12,'k','LineWidth',0.6);
    plot(R.ri*1e3*cos(phi),R.ri*1e3*sin(phi),'k','LineWidth',1.5);
    xlabel('x [mm]'); ylabel('y [mm]');
    title('Air temperature [°C] with streamlines');

    subplot(1,2,2);
    cm = unique([floor((N+1)/2) ceil((N+1)/2)]);
    Tc = mean(Tg(:,cm),2,'omitnan');
    plot(Tc,x,'r-','LineWidth',2);
    grid on; xlabel('Temperature [°C]'); ylabel('Height y [mm]');
    title('Vertical profile along tube centerline (gaps = ESCs)');

    sgtitle(ttl);
end

function printResults(label,R)
    fprintf('\n%s CASE (end of run):\n',label);
    fprintf('  ESC bottom / top:     %.1f / %.1f °C\n',R.Teb(end),R.Tet(end));
    fprintf('  Peak air (free air):  %.1f °C\n',R.Tpeak(end));
    fprintf('  Average air:          %.1f °C\n',R.Tavg(end));
    fprintf('  Inner wall mean/max:  %.1f / %.1f °C (top %.1f, bottom %.1f)\n', ...
        R.Twm(end),R.Twx(end),R.Twt(end),R.Twb(end));
    fprintf('  Outer surface mean/max: %.1f / %.1f °C\n',R.Tom(end),R.Tox(end));
    fprintf('  Heat generated %.1f W/m, leaving through wall %.1f W/m (rest is stored)\n', ...
        R.Q_gen,R.Q_wall);
end