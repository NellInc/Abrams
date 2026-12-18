// Sin-free quintic multi-octave turbulent FBM for crisp pyroclastic fireballs,
// curling black-oil smoke columns, and flickering wreck flames (zero grid blobs).
float efx_hash(vec2 p) {
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}
float efx_qnoise(vec2 p) {
    vec2 i=floor(p);
    vec2 f=fract(p);
    vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);
    return mix(mix(efx_hash(i),efx_hash(i+vec2(1.0,0.0)),u.x),
               mix(efx_hash(i+vec2(0.0,1.0)),efx_hash(i+vec2(1.0,1.0)),u.x),u.y);
}
float efx_fbm4(vec2 p) {
    mat2 r=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
    float s=0.0;
    s+=0.50*efx_qnoise(p); p=r*p*2.04+vec2(7.1,3.4);
    s+=0.26*efx_qnoise(p); p=r*p*2.06+vec2(13.8,9.2);
    s+=0.15*efx_qnoise(p); p=r*p*2.03+vec2(21.4,15.7);
    s+=0.09*efx_qnoise(p);
    return s;
}

// Kill debris: irregular charred armour fragments trailing dark soot/ember
// micro-plumes plus incandescent velocity-aligned ballistic spark & slag arcs.
const float DEBRIS_LIFE=1.6;
vec4 kill_debris(vec2 q, float age, float seed, vec2 down, float pixel, float base) {
    vec2 right=vec2(down.y,-down.x);
    vec3 premultiplied=vec3(0.0);
    float coverage=0.0;
    float half_px=max(0.5*pixel,1e-4);
    // 1) 24 compact jagged steel splinters each pulling a curling smoke/ember trail.
    for (int k=0;k<24;k++) {
        float n=float(k);
        float a=efx_hash(vec2(seed*17.0+n,3.1));
        float b=efx_hash(vec2(seed*29.0+n,7.7));
        float c=efx_hash(vec2(seed*41.0+n,11.3));
        float d=efx_hash(vec2(seed*53.0+n,19.9));
        float scale=k<6 ? 2.6+1.1*c : (k<14 ? 1.55 : 0.85);
        float vx=(a-0.5)*1.74;
        // Stagger the larger pieces around the fireball's shoulders.
        if(k<8) vx=(mod(n,2.0)<0.5 ? -1.0 : 1.0)*(0.64+0.33*a);
        float lift=k<8 ? 2.14+0.98*b : 1.50+b*1.35;
        float ground=base*(0.28+0.72*d);
        float landing=(lift+sqrt(lift*lift+12.0*ground))/6.0;
        if (age>landing+0.28) continue;
        float t=min(age,landing);
        vec2 at=right*((c-0.5)*0.20+vx*t)+down*(-lift*t+3.0*t*t);
        vec2 vel=right*vx+down*(-lift+6.0*t);
        float vlen=max(length(vel),0.001);
        vec2 vdir=vel/vlen;
        vec2 rel=q-at;
        float life_k=1.0-smoothstep(landing-0.02,landing+0.26,age);
        // Trailing dark-soot & hot-ember micro-plume behind each flying fragment.
        float along=dot(rel,vdir);
        float trail_len=clamp(vlen*0.068*smoothstep(0.02,0.20,age),0.018,0.165);
        if (along>-trail_len-0.02 && along<0.016) {
            float trail_s=clamp(-along/max(trail_len,0.001),0.0,1.0);
            vec2 perp_v=rel-vdir*clamp(along,-trail_len,0.0);
            float perp_d=length(perp_v);
            float wisp_n=efx_qnoise(vec2(along*34.0-age*8.0+n*5.7,perp_d*45.0+a*13.0));
            float t_rad=mix(0.0045+0.004*c,0.017+0.011*d,trail_s)*(0.72+0.56*wisp_n);
            float trail_hit=(1.0-smoothstep(t_rad*0.25,t_rad+half_px,perp_d))*pow(1.0-trail_s,1.35)*smoothstep(0.0,0.09,trail_s);
            trail_hit*=life_k*(1.0-smoothstep(0.55,1.25,age))*(0.32+0.34*wisp_n);
            float head_heat=(1.0-smoothstep(0.0,0.34,trail_s))*(1.0-smoothstep(0.08,0.52,age))*step(0.35,b);
            vec3 tcol=mix(vec3(0.09,0.088,0.085),vec3(0.26,0.24,0.21),wisp_n);
            tcol=mix(tcol,vec3(1.0,0.44,0.06),head_heat*0.65);
            premultiplied=tcol*trail_hit+premultiplied*(1.0-trail_hit);
            coverage=trail_hit+coverage*(1.0-trail_hit);
        }
        // Compact organically jagged steel fragment (zero cartoon triangle/bow-tie shapes).
        if (dot(rel,rel)<0.0009*scale*scale) {
            float angle=a*6.2832+(b-0.5)*22.0*t;
            float ca=cos(angle), sa=sin(angle);
            vec2 local=mat2(vec2(ca,-sa),vec2(sa,ca))*rel;
            float half_w=(0.0052+0.0058*c)*scale;
            float half_h=(0.0032+0.0038*d)*scale*(0.35+0.65*abs(cos(angle*1.31)));
            vec2 nr=local/vec2(half_w,half_h);
            float ang=pc_atan2(nr.y,nr.x);
            float jag=1.0+0.24*sin(ang*3.0+a*6.28)+0.16*cos(ang*5.0-b*6.28);
            float sdf=(length(nr)-jag)*min(half_w,half_h);
            float hit=(1.0-smoothstep(-half_px,half_px,sdf))*life_k;
            float ember=step(0.42,b)*(1.0-smoothstep(0.06,0.46,age));
            vec3 tone=mix(vec3(0.075,0.072,0.068),vec3(0.24,0.215,0.175),d);
            float glint=smoothstep(0.15,0.85,dot(vec2(sa,-ca),-down))*step(0.0,-local.y);
            tone*=1.0+0.85*glint;
            tone+=vec3(0.42,0.26,0.14)*smoothstep(0.56,0.93,length(nr))*glint;
            tone*=mix(0.62,1.26,step(nr.x*0.64,nr.y));
            tone=mix(tone,mix(vec3(1.0,0.36,0.04),vec3(1.0,0.92,0.52),1.0-smoothstep(0.0,0.24,age)),ember*0.78);
            premultiplied=tone*hit+premultiplied*(1.0-hit);
            coverage=hit+coverage*(1.0-hit);
        }
    }
    // 2) 38 blazing incandescent ballistic spark & molten-slag streaks with bloom halos!
    float spark_fade=1.0-smoothstep(0.30,0.96,age);
    if (spark_fade>0.001) {
        for (int s=0;s<38;s++) {
            float m=float(s);
            float sa=efx_hash(vec2(seed*31.0+m,23.7));
            float sb=efx_hash(vec2(seed*47.0+m,37.3));
            float sc=efx_hash(vec2(seed*61.0+m,51.9));
            float vx=(sa-0.5)*2.78;
            float vy=1.10+sb*2.05;
            float ground=base*(0.18+0.82*sc);
            float landing=(vy+sqrt(vy*vy+11.2*ground))/5.6;
            if (age>landing+0.06) continue;
            float t=min(age,landing);
            vec2 pos=right*((sc-0.5)*0.18+vx*t)+down*(-vy*t+2.8*t*t);
            vec2 vel=right*vx+down*(-vy+5.6*t);
            float vlen=max(length(vel),0.001);
            vec2 vdir=vel/vlen;
            vec2 rel=q-pos;
            float along=dot(rel,vdir);
            float streak_len=clamp(vlen*(0.026+0.022*sc)*(1.0-age*0.52),0.010,0.092);
            if (along<-streak_len-0.015 || along>0.015) continue;
            float clamped_along=clamp(along,-streak_len,0.003);
            float perp=length(rel-vdir*clamped_along);
            float tail_t=clamp(1.0+along/max(streak_len,0.001),0.0,1.0);
            float thickness=mix(0.0021,0.0064,tail_t);
            float core_hit=(1.0-smoothstep(thickness*0.30,thickness+half_px,perp))*tail_t;
            float halo_hit=exp(-perp/max(thickness*2.6,0.003))*tail_t*0.26;
            float life_fade=(1.0-smoothstep(0.22+sc*0.44,0.48+sc*0.48,age))*(1.0-smoothstep(landing-0.02,landing+0.05,age));
            float spark_hit=clamp(core_hit+halo_hit,0.0,1.0)*life_fade;
            float hot=clamp((1.0-age*1.40)*0.65+tail_t*0.55,0.0,1.0);
            vec3 scol=mix(vec3(1.0,0.28,0.03),vec3(1.0,0.86,0.40),smoothstep(0.14,0.70,hot));
            scol=mix(scol,vec3(1.0,0.99,0.88),smoothstep(0.76,1.0,hot)*core_hit);
            premultiplied=scol*spark_hit+premultiplied*(1.0-spark_hit);
            coverage=spark_hit+coverage*(1.0-spark_hit);
        }
    }
    float fade=1.0-smoothstep(DEBRIS_LIFE-0.4,DEBRIS_LIFE,age);
    return vec4(premultiplied/max(coverage,0.0001),coverage*fade);
}

// Wreck fire: natural tapering turbulent flames licking upward across the
// burning hull, transitioning from searing fuel roots to dark oil smoke wisps
// and dancing sparks. Strictly admitted on the wreck's own pixels.
vec4 wreck_fire(vec2 q, float age, float seed, vec2 down, float base) {
    vec2 right=vec2(down.y,-down.x);
    float x=dot(q,right);
    float rise=base-dot(q,down); // 0 at the wreck's base, positive upward
    if (rise<-0.03) return vec4(0.0);
    // Concentrate burning hatches/engine deck near hull centre, tapering cleanly
    // at edges & top so wreck flames never cut a hard box line across the main blast.
    float lateral=1.0-smoothstep(0.14,0.40,abs(x));
    float top_taper=1.0-smoothstep(0.14,0.34,rise);
    vec2 warp=vec2(efx_qnoise(vec2(x*10.0+seed*7.0,rise*8.0-age*5.5))-0.5,
                   efx_qnoise(vec2(x*14.0-seed*11.0,rise*10.0-age*9.0))-0.5);
    float n1=efx_fbm4(vec2(x*11.0+seed*9.0+warp.x*1.2,rise*6.5-age*6.2));
    float n2=efx_qnoise(vec2(x*26.0-seed*5.0+warp.x*1.8,rise*15.0-age*14.5));
    float tongue_mask=n1*0.68+n2*0.32-rise*1.45-(1.0-lateral)*0.48;
    float density=smoothstep(0.18,0.54,tongue_mask)*top_taper;
    float heat=clamp(density*(1.0-smoothstep(0.22,0.88,age))*(0.80+0.50*n2-rise*0.60),0.0,1.0);
    vec3 flame=mix(vec3(0.52,0.06,0.015),vec3(1.0,0.38,0.04),smoothstep(0.06,0.40,heat));
    flame=mix(flame,vec3(1.0,0.82,0.26),smoothstep(0.38,0.74,heat));
    flame=mix(flame,vec3(1.0,0.97,0.82),smoothstep(0.76,0.98,heat));
    vec3 smoke=mix(vec3(0.08,0.078,0.075),vec3(0.24,0.225,0.205),n1);
    vec3 colour=mix(smoke,flame,smoothstep(0.08,0.34,heat));
    // Fade wreck flames in smoothly as the initial blinding detonation fireball clears.
    float post_blast=smoothstep(0.22,0.48,age);
    float alpha=density*post_blast*(1.0-smoothstep(0.72,1.12,age))*(0.55+0.45*lateral);
    return vec4(colour,alpha);
}

// Over-compositing for the blast layers (non-premultiplied in and out).
vec4 over(vec4 top, vec4 under) {
    float a=top.a+under.a*(1.0-top.a);
    return vec4((top.rgb*top.a+under.rgb*under.a*(1.0-top.a))/max(a,0.0001),a);
}

// Pyroclastic kill blast standing on the wreck's ground line: supersonic shockwave
// condensation arc, turbulent ground dust skirt, 4-octave curling blackbody fireball
// cooling to cracked soot crust, and a sun-lit / fire-underlit black-oil smoke column.
vec4 kill_blast(vec2 q, float age, float seed, vec2 down, float base) {
    vec2 right=vec2(down.y,-down.x);
    vec2 p=vec2(dot(q,right),-dot(q,down)); // +y up, origin at the wreck centre
    float frame_edge=1.0-smoothstep(0.80,0.98,max(abs(p.x),abs(p.y)));
    float ground=-base;
    float above=smoothstep(ground-0.012,ground+0.032,p.y);
    vec4 layer=vec4(0.0);
    // A stable off-centre origin for each vehicle. The hot core lifts
    // first, the smoke follows, and only the upper folds drift away.
    float lean=efx_hash(vec2(seed,8.1))*2.0-1.0;
    float gust=lean*smoothstep(0.06,1.38,age);
    float lift=max(0.0,p.y-ground);

    // 1) Turbulent Prandtl-Glauert vapour condensation dome in the opening 0.30 s.
    if (age<0.30) {
        vec2 dp=p-vec2(0.0,ground+0.12);
        float sr=0.14+age*2.85;
        float d_ring=length(dp);
        float ang=pc_atan2(dp.y,dp.x);
        float wisp=efx_fbm4(vec2(ang*3.2+seed*7.0,d_ring*6.5-age*5.5));
        float lead_w=0.022+age*0.045;
        float trail_w=0.058+age*0.135;
        float delta_r=d_ring-(sr+(wisp-0.5)*0.036);
        float ring_offset=delta_r/(delta_r>0.0 ? lead_w : trail_w);
        float dome_shell=pc_gaussian(ring_offset)*(delta_r>0.0 ? 1.0 : 0.68);
        float mist=dome_shell*(0.42+0.88*smoothstep(0.28,0.82,wisp))*(1.0-smoothstep(0.05,0.29,age))*above;
        float low_flash=1.0-smoothstep(0.0,0.48,max(dp.y,0.0));
        vec3 ring_col=mix(vec3(0.89,0.91,0.90),vec3(1.0,0.82,0.54),low_flash*(1.0-smoothstep(0.0,0.22,age))*0.52);
        layer=over(vec4(ring_col,clamp(mist*0.38,0.0,0.52)),layer);
    }

    // 2) Rolling ground-hugging Fulda earth & soot blast surge along the ground line.
    float spread=0.84*(1.0-exp(-age*4.6));
    float skirt_n=efx_fbm4(vec2(p.x*5.8+seed*5.0,p.y*7.5-age*3.1));
    vec2 sd=vec2(p.x/max(spread,0.01),(p.y-ground-0.068)/(0.072+0.095*age));
    float dust_d=length(sd)+(skirt_n-0.5)*0.62;
    float dust=(1.0-smoothstep(0.42,1.0,dust_d))*(1.0-smoothstep(0.36,1.22,age))*0.82*smoothstep(ground-0.008,ground+0.026,p.y);
    vec3 dust_col=mix(vec3(0.18,0.16,0.13),vec3(0.52,0.46,0.34),skirt_n);
    // Warm orange flash bounce on the dust surge during detonation & early burn.
    dust_col+=vec3(0.54,0.23,0.045)*(1.0-smoothstep(0.05,0.58,age))*(1.0-smoothstep(0.0,0.62,abs(p.x)));
    layer=over(vec4(clamp(dust_col,vec3(0.0),vec3(1.0)),dust),layer);

    // 3) Turbulent rising black-oil smoke column with sculpted sunlit upper domes,
    // cool soot-indigo shadow folds, internal thermal veins & drifting ash embers.
    float s=smoothstep(0.08,1.35,age);
    vec2 sc=vec2(gust*lift*0.33,ground+0.18+0.44*s);
    float sr_col=0.23+0.25*s;
    vec2 sp_warp=vec2(efx_qnoise(p*4.5+vec2(seed*3.0,-age*1.4))-0.5,
                      efx_qnoise(p*4.5+vec2(seed*11.0+4.2,-age*1.8))-0.5);
    vec2 sp_s=(p-sc)+sp_warp*0.14;
    float sn=efx_fbm4(sp_s*5.2+vec2(seed*9.0,-age*2.1));
    float sn_sun=efx_fbm4((sp_s+vec2(-0.06,0.06))*5.2+vec2(seed*9.0,-age*2.1));
    // Two rolling shoulders peel off the main column. Leave a thinning
    // neck above the wreck rather than fading a single circular sprite.
    vec2 column=(p-sc)/sr_col;
    float crown=length(column*vec2(1.10,0.91));
    float left=length(column+vec2(0.48,0.24-0.46*s))*1.62;
    float right_lobe=length(column-vec2(0.44,0.35-0.54*s))*1.78;
    float sd2=min(crown,min(left,right_lobe))+(sn-0.5)*0.58;
    sd2+=smoothstep(0.48,1.18,age)*(1.0-smoothstep(0.06,0.44,lift))*0.5;
    float smoke=(1.0-smoothstep(0.56,0.98,sd2))*smoothstep(0.03,0.24,age)*(1.0-smoothstep(1.08,DEBRIS_LIFE,age))*0.95*above;
    float sun_crest=clamp(0.42+(sn-sn_sun)*3.8+(0.38-(p.x-sc.x)/max(sr_col,0.05))*0.38+clamp((p.y-sc.y)/max(sr_col,0.05),-0.5,0.65)*0.38,0.0,1.0);
    vec3 smoke_col=mix(vec3(0.052,0.058,0.074),vec3(0.41,0.39,0.35),sun_crest);
    // Sunward silver-ochre backlit rim on the upper-left smoke silhouette.
    float s_rim=smoothstep(0.48,0.88,sd2)*smoothstep(0.44,0.90,sun_crest);
    smoke_col+=vec3(0.16,0.145,0.115)*s_rim;
    // Fiery orange under-lighting + internal ridged thermal convection veins in lower billows.
    float under_glow=(1.0-smoothstep(ground,ground+0.55,p.y))*(1.0-smoothstep(0.18,0.96,age))*(0.45+0.55*sn);
    float vein=smoothstep(0.56,0.92,1.0-abs(2.0*sn-1.0))*under_glow*(1.0-smoothstep(0.35,0.86,sd2));
    smoke_col+=vec3(0.62,0.22,0.04)*under_glow+vec3(0.52,0.24,0.03)*vein;
    // Drifting glowing orange ash embers suspended inside the rising oil smoke column.
    vec2 ash_p=p*22.0+vec2(seed*17.0+sin(p.y*9.0+age*3.0)*0.4,-age*8.5);
    float ash_h=efx_hash(floor(ash_p));
    float ash_dot=(1.0-smoothstep(0.06,0.24,length(fract(ash_p)-vec2(0.5))))*step(0.925,ash_h);
    float ash_mask=smoothstep(0.20,0.55,age)*(1.0-smoothstep(0.85,1.35,age))*(1.0-smoothstep(0.45,0.92,sd2));
    smoke_col=mix(smoke_col,vec3(1.0,0.58,0.12),ash_dot*ash_mask*0.92);
    layer=over(vec4(clamp(smoke_col,vec3(0.0),vec3(1.0)),smoke),layer);

    // 4) Pyroclastic 5-octave curling fireball dome cooling to glowing cracked soot!
    float r=0.35+0.32*(1.0-exp(-age*9.5));
    vec2 fc=vec2(0.14*lean*r,ground+0.42*r+0.18*smoothstep(0.08,0.85,age));
    // Scale only the ignition and transition sheet, about the hull centre.
    // Dust, smoke and the separately drawn debris keep their original reach.
    const float ignition_scale=0.75;
    vec2 ignition=p/ignition_scale;
    vec2 fp=ignition-fc;
    vec2 fwarp=vec2(efx_qnoise(fp*5.5+vec2(seed*7.0,-age*3.2))-0.5,
                    efx_qnoise(fp*5.5+vec2(-seed*4.0+6.3,-age*3.8))-0.5);
    float fn=efx_fbm4((fp+fwarp*0.14)*5.8+vec2(seed*11.0,-age*3.4));
    float fn_hi=efx_fbm4((fp+fwarp*0.10)*13.5+vec2(-seed*5.0,-age*5.8));
    float fn_sun=efx_fbm4((fp+fwarp*0.14+vec2(-0.05,0.05))*5.8+vec2(seed*11.0,-age*3.4));
    // Sharp crisp cauliflower silhouette instead of soft Gaussian blur.
    float split=smoothstep(0.09,0.42,age);
    vec2 core=fp/r;
    float primary=length(core*vec2(1.02+0.38*split,0.94));
    vec2 curl=vec2(0.52*sign(lean),0.16+0.30*split);
    float secondary=length(core-curl)/max(0.01,0.55*split);
    float fd=min(primary,secondary)+(fn-0.5)*0.58+(fn_hi-0.5)*0.24;
    float cool=smoothstep(0.06,0.80,age);
    float ball=(1.0-smoothstep(0.76,0.95,fd))*(1.0-smoothstep(0.42,0.89,age))*above;
    // Glowing hot thermal fissures peek between curling dark carbon soot billows
    // without blowing the whole mid-age core into flat white.
    float ridge_crack=smoothstep(0.38,0.78,1.0-abs(2.0*fn_hi-1.0));
    float temp=clamp((1.0-fd)*1.18+(fn-0.52)*0.56+ridge_crack*0.36*(1.0-cool*0.62)-cool*0.68,0.0,1.0);
    // True blackbody detonation spectrum: soot -> deep crimson -> molten orange -> white-hot.
    vec3 fire=mix(vec3(0.07,0.065,0.068),vec3(0.56,0.055,0.010),smoothstep(0.02,0.22,temp));
    fire=mix(fire,vec3(0.98,0.34,0.025),smoothstep(0.18,0.50,temp));
    fire=mix(fire,vec3(1.0,0.78,0.20),smoothstep(0.48,0.78,temp));
    fire=mix(fire,vec3(1.0,0.98,0.86),smoothstep(0.78,0.98,temp));
    // Sculpted cauliflower billow shading on cooler soot edges (sunlit top-left vs dark folds).
    float soot_w=1.0-smoothstep(0.06,0.44,temp);
    float billow_lit=clamp(0.55+(fn-fn_sun)*3.2+0.28*clamp(fp.y/max(r,0.05),-1.0,1.0),0.22,1.30);
    fire=mix(fire,fire*(0.52+0.78*billow_lit)+vec3(0.075,0.068,0.060)*max(billow_lit-0.62,0.0),soot_w);
    fire=clamp(fire,vec3(0.0),vec3(1.0));
    layer=over(vec4(fire,ball),layer);

    // Light caught in the low dust outlasts the compact white core.
    float bounce=(1.0-smoothstep(0.02,0.27,age))*above;
    bounce*=1.0-smoothstep(0.06,0.68,length(vec2(p.x,lift*2.3)));
    layer=over(vec4(vec3(1.0,0.56,0.18),0.46*bounce),layer);
    float flash=(1.0-smoothstep(0.0,0.11,age))*(1.0-smoothstep(0.0,0.34,length(p-vec2(0.0,ground+0.12))))*above;
    layer=over(vec4(vec3(1.0,0.98,0.88),flash),layer);
    // Begin at full coverage on the swap frame. A broad, low sheet
    // separates into rolling lobes before the rising core breaks through.
    if(age<0.44) {
        float spread_t=1.0-exp(-11.0*age);
        vec2 plume=ignition-vec2(0.0,0.13*spread_t);
        float fold=0.64*fn+0.36*fn_hi;
        float shell=length(plume/vec2(0.81+0.12*spread_t,0.63+0.17*spread_t));
        float edge=shell+0.23*(fold-0.5);
        float wash=1.0-smoothstep(0.79,1.0,edge);
        // Include the near track below the nominal ground line in angled
        // range views. Protect the opaque centre without enlarging the dome.
        vec2 lower=(p+vec2(0.0,0.065))/vec2(0.50,max(base+0.09,0.235));
        float hull=sqrt(length(lower*lower));
        float cover=(1.0-smoothstep(0.99,1.15,hull+min(0.015,0.42*(fold-0.53))))*(1.0-smoothstep(0.085,0.20,age));
        float skirt=smoothstep(ground-0.22,ground-0.06,p.y+0.17*(fn_hi-0.5)+0.12*p.x*p.x);
        skirt*=1.0-smoothstep(0.12,0.37,age)*(1.0-smoothstep(ground-0.17,ground+0.08,p.y));
        float glare=1.0-smoothstep(0.03,0.30,age);
        float light=clamp(1.15-0.86*shell+0.92*(fold-0.5)+0.22*ridge_crack-0.69*spread_t,0.0,1.0);
        vec3 flame=mix(vec3(0.38,0.044,0.012),vec3(1.0,0.31,0.019),smoothstep(0.0,0.36,light));
        flame=mix(flame,vec3(1.0,0.79,0.19),smoothstep(0.30,0.70,light));
        flame=mix(flame,vec3(1.0,0.985,0.86),smoothstep(0.68,1.0,light)*glare);
        float sheet=max(cover,wash*skirt)*(1.0-smoothstep(0.14,0.44,age));
        layer=over(vec4(flame,sheet),layer);
    }
    layer.a*=frame_edge;
    return layer;
}

// Long tail of the live effect. Keep the expensive fragments out of this path.
// Flames contract into small pockets before the last smoke disperses.
const float BURN_SECONDS=300.0;
vec4 wreck_burn(vec2 q, float age, float seed, vec2 down, float base) {
    float y=base-dot(q,down);
    float x=dot(q,vec2(down.y,-down.x));
    if (y<0.0 || abs(x)>0.75 || age<0.55 || age>=BURN_SECONDS) return vec4(0.0);
    float wind=0.25+0.055*sin(17.0*seed)+0.075*sin(age*1.3)+0.04*sin(age*2.1);
    float heat=1.0-smoothstep(28.0,268.0,age);
    float rise=max(0.0,y-0.10);
    float centre=x-((seed-0.5)*0.20+wind*rise)*smoothstep(0.02,0.42,rise);
    float sweep=efx_qnoise(vec2(centre*6.0+seed*31.0,y*5.0-age*1.4));
    float soot=efx_fbm4(vec2(centre*7.0+sweep*1.7+seed*14.0,y*6.0-age*1.9));
    float w=0.12+0.23*rise;
    float smoke=1.0-smoothstep(0.32,1.0,abs(centre+0.12*(sweep-0.5))/w+(0.5-soot)*1.4);
    smoke*=smoothstep(0.06,0.20,y)*(1.0-smoothstep(0.46,0.92,y));
    vec3 ash=mix(vec3(0.075,0.068,0.065),vec3(0.47,0.46,0.43),soot*soot+0.20*rise);
    ash+=vec3(0.33,0.095,0.018)*heat*(1.0-smoothstep(0.10,0.35,y));
    float tongue=efx_qnoise(vec2(centre*28.0+sweep*2.4+seed*9.0,y*9.0-age*5.0));
    float field=0.50*tongue+0.38*soot+0.36*heat-1.42*rise-abs(centre)*1.82;
    float flame=(1.0-smoothstep(0.09,0.19+0.28*rise,abs(centre)))*smoothstep(0.20,0.37,field)*smoothstep(0.015,0.105,y)*smoothstep(0.0,0.28,heat);
    vec3 gold=mix(vec3(0.84,0.13,0.012),vec3(1.0,0.85,0.33),smoothstep(0.25,0.78,field));
    vec4 layer=over(vec4(gold,flame),vec4(ash,smoke*(0.50+0.36*heat)));
    layer.a*=smoothstep(0.55,1.26,age)*(1.0-smoothstep(245.0,BURN_SECONDS,age));
    return layer;
}
