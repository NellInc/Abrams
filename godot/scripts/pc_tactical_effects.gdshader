shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled;
uniform sampler2D source_ownership : filter_nearest, repeat_disable;
uniform sampler2D allowed_terrain : filter_nearest, repeat_disable;
uniform sampler2D roots : filter_nearest, repeat_disable;
uniform float owner_count;
uniform float root_width;
uniform float dynamics_time=-1.0;
uniform float plume_phase=0.0;
uniform vec3 plume_sun=vec3(-0.58,-0.74,0.34);
uniform vec3 plume_world_up=vec3(0.0,0.0,1.0);
uniform vec4 plume_projection=vec4(1.0,1.0,-0.5,0.5);
varying flat vec4 emitter;
varying flat vec4 anchor;
varying flat float confined;
varying flat float extent;
varying flat vec3 plume_frame;
varying flat float debris_seen;
#include "res://scripts/pc_shader_math.gdshaderinc"
#include "res://scripts/pc_tactical_effect_finish.gdshaderinc"
float hash(vec2 p) { return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }
float noise(vec2 p) {
    vec2 c=floor(p);vec2 f=fract(p);f=f*f*(3.0-2.0*f);
    return mix(mix(hash(c),hash(c+vec2(1.0,0.0)),f.x),mix(hash(c+vec2(0.0,1.0)),hash(c+vec2(1.0)),f.x),f.y);
}
// The animated colour field's existing four corner hashes also supply its
// analytic slope. No extra noise samples or post-discard screen derivatives.
vec3 noise_slope(vec2 p) {
    vec2 cell=floor(p);vec2 f=fract(p);
    vec2 df=6.0*f*(1.0-f);f=f*f*(3.0-2.0*f);
    float a=hash(cell);float b=hash(cell+vec2(1.0,0.0));
    float c=hash(cell+vec2(0.0,1.0));float d=hash(cell+vec2(1.0));
    return vec3(mix(mix(a,b,f.x),mix(c,d,f.x),f.y),
                mix(b-a,d-c,f.y)*df.x,mix(c-a,d-b,f.x)*df.y);
}
vec3 plume_billow(vec2 p,float phase,float seed) {
    vec2 angles=phase+p.yx*vec2(1.8,1.5);
    vec2 flow=vec2(sin(angles.x),cos(angles.y))*0.22;
    vec3 field=noise_slope(p*3.0+seed*7.0+flow);
    // Warp Jacobian: derivatives remain in the plume's right/down frame.
    return vec3(field.x,3.0*field.y-0.33*sin(angles.y)*field.z,
                        3.0*field.z+0.396*cos(angles.x)*field.y);
}
float owner_at(vec2 uv) {
    if (any(lessThan(uv,vec2(0.0))) || any(greaterThanEqual(uv,vec2(1.0)))) return -1.0;
    vec2 id=round(textureLod(source_ownership,uv,0.0).rg*255.0);
    return id.x+256.0*id.y;
}
vec3 plume_frame_at(vec2 root) {
    // Perspective-project world-up at the observed root, including off-centre
    // emitters in a pitched sight. The whole puff shares this tangent frame.
    vec2 ray=vec2(root.x*plume_projection.x+plume_projection.z,
                  plume_projection.w-root.y*plume_projection.y);
    vec2 up=vec2(plume_world_up.x-ray.x*plume_world_up.y,
                 -plume_world_up.z+ray.y*plume_world_up.y);
    float magnitude=length(up);
    if(magnitude<0.00001)return vec3(0.0,-1.0,0.0);
    return vec3(up/magnitude,smoothstep(0.02,0.20,magnitude));
}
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

// Tactical puff colour only. The shared source-sprite finish stays byte-exact.
// Reuse the incumbent density and footprint, preserving every mask and alpha.
vec3 tactical_particle_volume(vec3 colour, vec2 q, float density, float kind, vec2 fold_light) {
    float dome=sqrt(max(1.0-clamp(dot(q,q),0.0,1.0),0.0));
    float crown=clamp(0.5-q.y*0.38-q.x*0.22,0.0,1.0);
    float lower=smoothstep(0.05,0.75,q.y)*(0.35+0.65*dome);
    float shoulder=dome*(1.0-dome)*4.0*crown;
    float core=clamp(density,0.0,1.0);
    // Broad upper shoulders and lower folds survive tiny projected footprints.
    // Fine structure already fades through the incumbent filtered noise field.
    colour*=1.0-lower*core*0.11+shoulder*0.075;
    if(kind>1.5 && kind<3.5) {
        // Subdued amber motor shoulders, with the existing hot core retained.
        colour*=mix(vec3(1.0),vec3(1.0,0.96,0.90),dome*0.48);
    } else {
        // Cool dense folds and warm sunlit rims give real volumetric smoke depth.
        float cool=core*(1.0-crown)*0.72;
        colour*=mix(vec3(1.02,1.005,0.975),vec3(0.955,0.985,1.035),cool);
        // The visible hemisphere receives the same world-fixed sun as armour.
        // Lighting changes RGB only, including the thin, backlit shoulders.
        vec3 normal=normalize(vec3(q*0.80-fold_light*1.25,max(dome,0.12)));
        float direct=max(dot(normal,plume_sun),0.0);
        float back=max(-plume_sun.z,0.0);
        float edge=max(1.0-dome,0.0);
        float rim=edge*edge*(1.0-core*0.75)*(0.35+0.65*back);
        vec3 fill=mix(vec3(0.83,0.905,1.045),vec3(1.13,1.075,0.945),direct);
        colour=colour*fill+vec3(0.115,0.098,0.064)*rim;
    }
    return clamp(colour,vec3(0.0),vec3(1.0));
}

// Kill debris: irregular charred armour fragments trailing dark soot/ember
// micro-plumes plus incandescent velocity-aligned ballistic spark & slag arcs.
const float DEBRIS_LIFE=1.6;
vec4 kill_debris(vec2 q, float age, float seed, vec2 down, float pixel, float base) {
    vec2 right=vec2(down.y,-down.x);
    vec3 premultiplied=vec3(0.0);
    float coverage=0.0;
    float half_px=max(0.5*pixel,1e-4);
    // 1) 12 compact jagged steel splinters each pulling a curling smoke/ember trail.
    for (int k=0;k<12;k++) {
        float n=float(k);
        float a=efx_hash(vec2(seed*17.0+n,3.1));
        float b=efx_hash(vec2(seed*29.0+n,7.7));
        float c=efx_hash(vec2(seed*41.0+n,11.3));
        float d=efx_hash(vec2(seed*53.0+n,19.9));
        float vx=(a-0.5)*1.42;
        float lift=1.50+b*1.35;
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
        if (dot(rel,rel)<0.0009) {
            float angle=a*6.2832+(b-0.5)*22.0*t;
            float ca=cos(angle), sa=sin(angle);
            vec2 local=mat2(vec2(ca,-sa),vec2(sa,ca))*rel;
            float half_w=0.0052+0.0058*c;
            float half_h=0.0032+0.0038*d;
            vec2 nr=local/vec2(half_w,half_h);
            float ang=pc_atan2(nr.y,nr.x);
            float jag=1.0+0.24*sin(ang*3.0+a*6.28)+0.16*cos(ang*5.0-b*6.28);
            float sdf=(length(nr)-jag)*min(half_w,half_h);
            float hit=(1.0-smoothstep(-half_px,half_px,sdf))*life_k;
            float ember=step(0.42,b)*(1.0-smoothstep(0.06,0.46,age));
            vec3 tone=mix(vec3(0.075,0.072,0.068),vec3(0.24,0.215,0.175),d);
            float glint=smoothstep(0.15,0.85,dot(vec2(sa,-ca),-down))*step(0.0,-local.y);
            tone*=1.0+0.85*glint;
            tone=mix(tone,mix(vec3(1.0,0.36,0.04),vec3(1.0,0.92,0.52),1.0-smoothstep(0.0,0.24,age)),ember*0.78);
            premultiplied=tone*hit+premultiplied*(1.0-hit);
            coverage=hit+coverage*(1.0-hit);
        }
    }
    // 2) 22 blazing incandescent ballistic spark & molten-slag streaks with bloom halos!
    float spark_fade=1.0-smoothstep(0.30,0.96,age);
    if (spark_fade>0.001) {
        for (int s=0;s<22;s++) {
            float m=float(s);
            float sa=efx_hash(vec2(seed*31.0+m,23.7));
            float sb=efx_hash(vec2(seed*47.0+m,37.3));
            float sc=efx_hash(vec2(seed*61.0+m,51.9));
            float vx=(sa-0.5)*2.35;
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
            float thickness=mix(0.0016,0.0052,tail_t);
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
    vec2 sc=vec2(0.0,ground+0.18+0.44*s);
    float sr_col=0.23+0.25*s;
    vec2 sp_warp=vec2(efx_qnoise(p*4.5+vec2(seed*3.0,-age*1.4))-0.5,
                      efx_qnoise(p*4.5+vec2(seed*11.0+4.2,-age*1.8))-0.5);
    vec2 sp_s=(p-sc)+sp_warp*0.14;
    float sn=efx_fbm4(sp_s*5.2+vec2(seed*9.0,-age*2.1));
    float sn_sun=efx_fbm4((sp_s+vec2(-0.06,0.06))*5.2+vec2(seed*9.0,-age*2.1));
    float sd2=length((p-sc)*vec2(1.05,0.82))/sr_col+(sn-0.5)*0.58;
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
    float r=0.52*(1.0-exp(-age*9.5))+0.05;
    vec2 fc=vec2(0.0,ground+0.42*r+0.18*smoothstep(0.08,0.85,age));
    vec2 fp=p-fc;
    vec2 fwarp=vec2(efx_qnoise(fp*5.5+vec2(seed*7.0,-age*3.2))-0.5,
                    efx_qnoise(fp*5.5+vec2(-seed*4.0+6.3,-age*3.8))-0.5);
    float fn=efx_fbm4((fp+fwarp*0.14)*5.8+vec2(seed*11.0,-age*3.4));
    float fn_hi=efx_fbm4((fp+fwarp*0.10)*13.5+vec2(-seed*5.0,-age*5.8));
    float fn_sun=efx_fbm4((fp+fwarp*0.14+vec2(-0.05,0.05))*5.8+vec2(seed*11.0,-age*3.4));
    // Sharp crisp cauliflower silhouette instead of soft Gaussian blur.
    float fd=length(fp*vec2(1.02,0.92))/r+(fn-0.5)*0.58+(fn_hi-0.5)*0.24;
    float cool=smoothstep(0.06,0.80,age);
    float ball=(1.0-smoothstep(0.76,0.95,fd))*(1.0-smoothstep(0.58,0.98,age))*above;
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

    // 5) Blinding white-hot detonation flash core in the opening frames.
    float flash=(1.0-smoothstep(0.0,0.11,age))*(1.0-smoothstep(0.0,0.34,length(p-vec2(0.0,ground+0.12))))*above;
    layer=over(vec4(vec3(1.0,0.98,0.88),flash),layer);
    layer.a*=frame_edge;
    return layer;
}

void vertex() {
    // UV2.x: puff index; its fraction carries a kill burst's wreck extent
    // (wreck radius over burst radius, halved), zero for every other puff.
    float index=floor(UV2.x);
    emitter=texture(roots,vec2((index*2.0+0.5)/root_width,0.5));
    anchor=texture(roots,vec2((index*2.0+1.5)/root_width,0.5));
    extent=fract(UV2.x)*2.0;
    confined=UV2.y;
    plume_frame=plume_frame_at(anchor.xy);
    // Evaluate debris wreck visibility once per vertex rather than 35 probes
    // per fragment. Unset ARRAY_CUSTOM0 defaults to 0 and falls back safely.
    debris_seen=1.0;
    if (emitter.y>3.5) {
        if (CUSTOM0.x>0.0 && CUSTOM0.y>0.0) {
            bool seen=false;
            for (int i=0;i<35 && !seen;i++) {
                int ix=i%7;int iy=i/7;
                float px=float((ix+1)/2)*(ix%2==1 ? -1.0 : 1.0);
                float py=float((iy+1)/2)*(iy%2==1 ? -1.0 : 1.0);
                float probe=owner_at(anchor.xy+vec2(px*0.11,py*0.07)*extent*CUSTOM0.xy);
                if (probe<0.0 || probe>=owner_count) continue;
                seen=abs(probe-emitter.x)<0.25 || textureLod(allowed_terrain,vec2((probe+0.5)/owner_count,0.5),0.0).g>0.5;
            }
            debris_seen=seen ? 1.0 : 0.0;
        } else {
            debris_seen=-1.0;
        }
    }
}
void fragment() {
    // Evaluate the quad footprint before source-ownership discard diverges.
    // Only colour grain is filtered; opacity and source coverage stay exact.
    vec2 q=UV;
    float filtered=1.0-smoothstep(0.12,0.65,max(length(dFdx(q*7.0)),length(dFdy(q*7.0))));
    float pixel=max(length(dFdx(q)),length(dFdy(q)));
    bool debris=emitter.y>3.5;
    float id=owner_at(SCREEN_UV);
    float root=owner_at(anchor.xy);
    // Emitter-owned puffs (vehicle fumes, flare glow, effect ash) require a
    // visible root and shade strictly that object's final painter coverage, so
    // nearer terrain, trees and actors that covered it cover the puff too.
    // Smoke deployments use only the observed terrain/background, never actors.
    if (id<0.0 || root<0.0 || id>=owner_count || root>=owner_count) discard;
    if (!debris && emitter.x>0.5 && abs(root-emitter.x)>=0.25) discard;
    vec4 owner_class=texture(allowed_terrain,vec2((id+0.5)/owner_count,0.5));
    if (debris) {
        // A kill burst covers the wreck's own pixels, original impact sprites,
        // and terrain and background the original painted before the wreck.
        // Actors, trees and nearer terrain always stay in front. Fragments
        // cross that open ground only in the open form (anchor -4, wrecks of
        // 6 px or more). Nothing draws without the explicit clock.
        bool behind=id<emitter.x-0.25 && owner_class.r>0.5;
        if (abs(id-emitter.x)>=0.25 && owner_class.g<0.5 && !behind) discard;
        if (dynamics_time<0.0 || emitter.w<=0.0 || dynamics_time-(emitter.w-1.0)>DEBRIS_LIFE) discard;
        // The burst needs a visible source: some pixel of the wreck's drawn
        // rectangle (half-extent 0.357*extent quad units) painted by the wreck
        // or an impact sprite. A small wreck's centre may be a gap or covered,
        // so probe a grid. A wreck wholly hidden by a crest throws nothing.
        // Centre outward (0,-1,+1,-2,...), stopping at the first hit, so a
        // visible wreck usually costs one or two samples per fragment.
        if (debris_seen < -0.5) {
            vec2 uv_per_q=1.0/max(pixel*VIEWPORT_SIZE,vec2(0.0001));
            bool seen=false;
            for (int i=0;i<35 && !seen;i++) {
                int ix=i%7;int iy=i/7;
                float px=float((ix+1)/2)*(ix%2==1 ? -1.0 : 1.0);
                float py=float((iy+1)/2)*(iy%2==1 ? -1.0 : 1.0);
                float probe=owner_at(anchor.xy+vec2(px*0.11,py*0.07)*extent*uv_per_q);
                if (probe<0.0 || probe>=owner_count) continue;
                seen=abs(probe-emitter.x)<0.25 || texture(allowed_terrain,vec2((probe+0.5)/owner_count,0.5)).g>0.5;
            }
            if (!seen) discard;
        } else if (debris_seen < 0.5) {
            discard;
        }
    }
    else if (confined>0.5) { if (abs(id-emitter.x)>=0.25) discard; }
    else if (abs(id-emitter.x)>=0.25 && owner_class.r<0.5) discard;
    if (emitter.x<0.5 && texture(allowed_terrain,vec2((root+0.5)/owner_count,0.5)).r<0.5) discard;
    float coarse=noise(q*3.0+emitter.z*7.0);
    float detail=noise(q*7.0+emitter.z*11.0);
    float edge=length(q)+coarse*0.18-0.09;
    float density=(1.0-smoothstep(0.30,0.98,edge))*(0.70+coarse*0.30);
    // Preserve the two incumbent noise fields above for exact opacity. A
    // periodic, rising colour flow rolls within that stationary footprint.
    // Derivative filtering removes unresolved interior detail while panning.
    float billow=coarse;
    float grain=detail;
    vec2 fold_light=vec2(0.0);
    if(emitter.y<1.5) {
        vec2 down=-plume_frame.xy;
        vec2 right=vec2(down.y,-down.x);
        vec2 flow_q=vec2(dot(q,right),dot(q,down));
        float phase=plume_phase+emitter.z*0.73;
        vec3 billow_field=plume_billow(flow_q,phase,emitter.z);
        float resolved=filtered*clamp(plume_frame.z,0.0,1.0);
        billow=mix(coarse,billow_field.x,resolved*0.85);
        grain=mix(detail,0.5+0.5*sin(flow_q.y*7.0+flow_q.x*2.5+phase*2.0),resolved*0.35);
        // Rotate the analytic slope into the dome's screen-facing tangent
        // plane. Bounded relief shades moving folds without moving coverage.
        fold_light=(right*billow_field.y+down*billow_field.z)*(0.055*resolved);
        fold_light*=min(1.0,0.22/max(length(fold_light),0.0001));
    }
    vec3 colour=tactical_plume_finish(q,billow,grain,density,filtered,emitter.y);
    if (emitter.y>1.5 && emitter.y<2.5) {
        colour=tactical_hot_finish(q,coarse,detail,filtered,0.0);
    }
    if (emitter.y>2.5 && emitter.y<3.5) {
        colour=tactical_hot_finish(q,coarse,detail,filtered,1.0);
    }
    colour=tactical_particle_volume(colour,q,density,emitter.y,fold_light);
    if(abs(anchor.w + 2.0) < 0.25) {
        // Source-qualified missile puffs are incandescent. Grey smoke here
        // obscured the authored hot centre with a soft, dark "eye".
        // RGB only: retain density, alpha, discard and both incumbent clocks.
        float heat=smoothstep(0.02,0.75,density+(billow-coarse)*0.06*filtered);
        colour=mix(vec3(1.0,0.68,0.22),vec3(1.0,0.97,0.85),heat);
        // Keep the same moving colour fields; only the palette is replaced.
        colour*=0.96+0.04*(billow*0.65+grain*0.35)*filtered;
    }
    if(anchor.w>=0.0 && anchor.w<=1.0)colour=tactical_impact_phase(colour,q,anchor.w);
    if(dynamics_time>=0.0 && emitter.w>0.0 && !debris) {
        // Short ballistic sparks, colour-only inside the incumbent alpha/mask.
        float age=max(dynamics_time-(emitter.w-1.0),0.0);
        float energy=1.0-smoothstep(0.16,0.55,age);
        float angle=emitter.z*7.91;
        vec2 flight=vec2(cos(angle)*0.95,-0.95-abs(sin(angle))*0.5)*age;
        flight.y+=2.6*age*age;
        float spark=1.0-smoothstep(0.025,0.09,length(q-flight));
        colour=mix(colour,vec3(1.0,0.73,0.28),spark*energy*0.8);
    }
    float alpha=density*anchor.z;
    if (debris) {
        float age=max(dynamics_time-(emitter.w-1.0),0.0);
        vec4 chunk=kill_debris(q,age,emitter.z,-plume_frame.xy,pixel,confined-2.0);
        if (abs(id-emitter.x)>=0.25 && owner_class.g<0.5 && anchor.w>-3.5) chunk.a=0.0;
        // Wreck fire only on the wreck's own pixels.
        vec4 fire=abs(id-emitter.x)<0.25 ? wreck_fire(q,age,emitter.z,-plume_frame.xy,confined-2.0) : vec4(0.0);
        vec4 burst=over(chunk,over(fire,kill_blast(q,age,emitter.z,-plume_frame.xy,confined-2.0)));
        colour=burst.rgb;
        alpha=burst.a*anchor.z;
    }
    ALBEDO=OUTPUT_IS_SRGB ? colour : pow(colour,vec3(2.2));
    ALPHA=alpha;
}
