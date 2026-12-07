// Tactical terrain material/light only; no uniforms, textures or geometry.
// Natural loam and exposed mineral colour on verified brown hill recipes.
// Rebase the old discrete palette ramp to a continuous material; reuse the
// incumbent three hill samples and the already-filtered soil atlas gain.
// World-height strata colour never adds ledges, stones or collision geometry.
vec3 tactical_hill_earth(vec3 face,vec3 point,vec3 samples,vec2 filters,float gain,float mean) {
    filters=clamp(filters,vec2(0.0),vec2(1.0));
    // Real Tactical hills span abs(face.z) ~0.816 (steep 35 deg) to ~0.894 (moderate 26 deg)
    // and 1.0 (flat plateau crowns), with vertical bluffs near 0.0.
    float steep=1.0-smoothstep(0.76,0.96,abs(face.z));
    float gentle=1.0-steep;
    float foot=1.0-smoothstep(60.0,660.0,max(point.z,0.0));
    float patch=clamp(0.50+(samples.x-mean)*1.45+(samples.y-mean)*0.85*filters.x,0.0,1.0);
    // Restrained multi-scale warm brown loam base (breaks up uniformity without cloudy blobs).
    float macro_w=0.5+0.30*sin(point.x/640.0+sin(point.y/480.0)*1.2)*cos(point.y/700.0-sin(point.x/420.0)*1.0)+0.20*sin(point.x/230.0-point.y/270.0+sin(point.z/140.0));
    float loam=clamp(patch*0.64+macro_w*0.36,0.0,1.0);
    vec3 earth=mix(vec3(0.27,0.220,0.155),vec3(0.47,0.388,0.272),loam);
    // Crisp sedimentary soil banding (tight horizontal bedding planes warped by terrain).
    float warp_xy=sin(point.x/460.0+point.y/540.0)*1.15+cos(point.x/240.0-point.y/290.0)*0.65+(samples.x-mean)*2.4;
    float strata_broad=sin(point.z/96.0+warp_xy);
    float strata_bed=sin(point.z/40.0+warp_xy*1.65+sin(point.x/180.0)*0.55);
    float strata=strata_broad*0.58+strata_bed*0.42;
    vec3 ochre=vec3(0.53,0.425,0.285);
    earth=mix(earth,ochre,smoothstep(0.32,0.88,strata)*(0.15+0.15*steep)*filters.y);
    earth*=1.0+strata*(0.11+0.12*steep)*filters.y;
    // Craggy weathered limestone/shale rock ledges & scree veins along steep strata.
    vec3 rock=mix(vec3(0.35,0.335,0.29),vec3(0.54,0.515,0.445),clamp(patch*0.55+strata_bed*0.22+0.25,0.0,1.0));
    float mineral=smoothstep(0.015,0.12,max(gain-1.0,0.0));
    float rock_grain=0.50+0.32*strata_bed+0.28*sin(point.x/260.0-point.y/310.0+sin(point.z/110.0)*1.3)+0.22*cos(point.x/145.0+point.y/175.0)+(samples.x-mean)*1.5+(samples.y-mean)*0.9*filters.x;
    float outcrop=smoothstep(0.56,0.86,rock_grain)*filters.y;
    float rock_mask=clamp(mineral*(0.18+0.55*steep)+outcrop*steep*0.64,0.0,0.76);
    earth=mix(earth,rock,rock_mask);
    // Narrow downslope rainwater erosion rills/streaks across steep faces (vanishes on flat tops).
    vec2 h_axis=vec2(face.y,-face.x);
    float h_len=length(h_axis);
    float across=h_len>0.001 ? dot(point.xy,h_axis/h_len) : point.x;
    float rill_a=sin(across/74.0+sin(point.z/190.0+across/280.0)*0.90);
    float rill_b=cos(across/165.0-sin(point.z/290.0)*0.65);
    float rill=smoothstep(0.58,0.93,0.5+0.5*rill_a*rill_b)*steep*filters.y;
    earth*=1.0-rill*0.26;
    // Clumped olive-green hillside grass & dry scrub on gentle slopes and lower foot aprons.
    float scrub_f=0.50+0.26*sin(point.x/420.0+cos(point.y/360.0)*1.2)+0.22*cos(point.y/260.0-sin(point.x/310.0)*1.1)+0.16*sin(point.x/135.0+point.y/155.0)*filters.y+(samples.x-mean)*1.35+(samples.y-mean)*0.70*filters.x;
    float scrub_patch=smoothstep(0.46,0.78,scrub_f);
    float veg_zone=clamp(gentle*0.62+foot*(0.56-0.16*steep),0.0,0.74);
    vec3 scrub_col=mix(vec3(0.24,0.285,0.145),vec3(0.35,0.390,0.195),clamp(loam,0.0,1.0));
    earth=mix(earth,scrub_col,scrub_patch*veg_zone*(1.0-rock_mask*0.70)*(0.25+0.75*filters.y));
    earth*=1.0+(samples.z-mean)*0.24*filters.x;
    return clamp(earth,vec3(0.08),vec3(0.72));
}

// Shared orthonormal 3-4-5 rotations break axis-aligned lattice artifacts across octaves.
const mat2 TACTICAL_ROT1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
const mat2 TACTICAL_ROT2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
const mat2 TACTICAL_ROT3=mat2(vec2(-0.352,0.936),vec2(-0.936,-0.352));

// Sin-free integer cell hash (stable at large world coordinates up to 10^5+).
float tactical_hill_hash(vec2 p) {
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}

// Quintic C2 value noise returning vec3(value, d/dx, d/dy) for crisp high-res
// rock fractures, sedimentary micro-bedding, and matched analytical normal relief.
vec3 tactical_hill_vnoise(vec2 p) {
    vec2 i=floor(p);
    vec2 f=fract(p);
    vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);
    vec2 du=30.0*f*f*(f*(f-2.0)+1.0);
    float a=tactical_hill_hash(i);
    float b=tactical_hill_hash(i+vec2(1.0,0.0));
    float c=tactical_hill_hash(i+vec2(0.0,1.0));
    float d=tactical_hill_hash(i+vec2(1.0,1.0));
    float k1=b-a;
    float k2=c-a;
    float k3=a-b-c+d;
    return vec3(a+k1*u.x+k2*u.y+k3*u.x*u.y,
                du.x*(k1+k3*u.y),
                du.y*(k2+k3*u.x));
}

float tactical_hill_oct_fade(float px,float period,float far_fade) {
    return (1.0-smoothstep(0.20,0.62,px/max(period,1.0)))*far_fade;
}

// 6-octave rotated Nyquist-band-limited high-resolution mountain rock, scree,
// micro-strata, erosion crevices, and dry-scrub grain spanning 720u down to 10u.
vec3 tactical_hill_highres(vec3 earth,vec3 face,vec3 point,float px,float distance) {
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/42000.0,2.0));
    float f0=tactical_hill_oct_fade(px,720.0,far_fade);
    float f1=tactical_hill_oct_fade(px,310.0,far_fade);
    float f2=tactical_hill_oct_fade(px,135.0,far_fade);
    float f3=tactical_hill_oct_fade(px,58.0,far_fade);
    float f4=tactical_hill_oct_fade(px,24.0,far_fade);
    float f5=tactical_hill_oct_fade(px,10.0,far_fade);
    if(f0+f1+f2+f3+f4+f5<0.0001)return earth;
    float steep=1.0-smoothstep(0.76,0.96,abs(face.z));
    float gentle=1.0-steep;
    float foot=1.0-smoothstep(60.0,680.0,max(point.z,0.0));
    vec2 h_axis=vec2(face.y,-face.x);
    float h_len=length(h_axis);
    float across=h_len>0.001 ? dot(point.xy,h_axis/h_len) : point.x;
    vec2 sp=h_len>0.001 ? vec2(across,point.z) : point.xy;
    // Two-scale organic domain warp for natural geological flow.
    vec2 w0=f0>0.001 ? vec2(tactical_hill_vnoise(sp/540.0+vec2(4.7,11.3)).x,
                 tactical_hill_vnoise(sp/540.0+vec2(19.1,3.4)).x)-0.5 : vec2(0.0);
    vec2 w1=f1>0.001 ? vec2(tactical_hill_vnoise((TACTICAL_ROT1*sp)/220.0+vec2(7.2,14.8)).x,
                 tactical_hill_vnoise((TACTICAL_ROT1*sp)/220.0+vec2(23.5,6.1)).x)-0.5 : vec2(0.0);
    vec2 sw=sp+w0*135.0*f0+w1*36.0*f1;
    vec2 sw1=TACTICAL_ROT1*sw;
    vec2 sw2=TACTICAL_ROT2*sw;
    vec2 sw3=TACTICAL_ROT3*sw;
    float n0=f0>0.001 ? tactical_hill_vnoise(sw/720.0+vec2(1.2,5.8)).x : 0.5;
    float n1=f1>0.001 ? tactical_hill_vnoise(sw1/310.0+vec2(8.3,2.9)).x : 0.5;
    float n2=f2>0.001 ? tactical_hill_vnoise(sw2/135.0+vec2(15.6,9.4)).x : 0.5;
    float n3=f3>0.001 ? tactical_hill_vnoise(sw3/58.0+vec2(27.1,14.2)).x : 0.5;
    float n4=f4>0.001 ? tactical_hill_vnoise(sw1/24.0+vec2(41.7,23.5)).x : 0.5;
    float n5=f5>0.001 ? tactical_hill_vnoise(sw2/10.0+vec2(63.2,37.8)).x : 0.5;
    // Sharp ridged rock crags (faceted limestone/shale ledges & dark fracture crevices).
    float r0=1.0-abs(2.0*n0-1.0);
    float r1=1.0-abs(2.0*n1-1.0);
    float r2=1.0-abs(2.0*n2-1.0);
    float r3=1.0-abs(2.0*n3-1.0);
    float r4=1.0-abs(2.0*n4-1.0);
    float ridge=(r0*r0*0.22*f0+r1*r1*0.30*f1+r2*r2*0.28*f2+r3*r3*0.14*f3+r4*r4*0.06*f4);
    // Crisp horizontal sedimentary micro-bedding ledges (compressed along Z).
    float bed1=f1>0.001 ? tactical_hill_vnoise(vec2(sw.x/380.0,sw.y/68.0)+vec2(3.1,7.4)).x : 0.5;
    float bed2=f2>0.001 ? tactical_hill_vnoise(vec2(sw.x/165.0,sw.y/28.0)+vec2(12.4,5.2)).x : 0.5;
    float micro_bed=(bed1-0.5)*0.26*f1+(bed2-0.5)*0.24*f2;
    // Organic meandering rainwater erosion rills & rock fissures (gently warped along Z).
    vec2 rill_p=vec2(sw.x+sin(sw.y/170.0+n0*3.2)*26.0,sw.y);
    float crack1=steep>0.01 && f1>0.001 ? tactical_hill_vnoise(vec2(rill_p.x/115.0,rill_p.y/460.0)+vec2(6.8,19.2)).x : 0.5;
    float crack2=steep>0.01 && f2>0.001 ? tactical_hill_vnoise(vec2(rill_p.x/52.0,rill_p.y/210.0)+vec2(22.1,9.7)).x : 0.5;
    float crack=smoothstep(0.64,0.94,1.0-abs(2.0*crack1-1.0))*0.20*steep*f1+smoothstep(0.66,0.95,1.0-abs(2.0*crack2-1.0))*0.16*steep*f2;
    // Crisp high-frequency rock-scree & mineral speckle down to 10u/px.
    float grit=(n2-0.5)*0.26*f2+(n3-0.5)*0.24*f3+(n4-0.5)*0.20*f4+(n5-0.5)*0.16*f5;
    // Layer craggy stone outcrops, deep cool-slate fracture seams, sunlit cliff ledges,
    // talus scree aprons, micro-bedding, and fine grit.
    vec3 crag_stone=mix(vec3(0.33,0.32,0.285),vec3(0.60,0.565,0.475),clamp(n1*0.42+n2*0.38+n3*0.20,0.0,1.0));
    float crag_mask=smoothstep(0.27,0.67,ridge)*(0.30+0.46*steep);
    earth=mix(earth,crag_stone,crag_mask);
    // Warm sunlit limestone/sandstone cliff-ledge lips & quartz ridge catches,
    // paired with cool-slate under-ledge shadow and mossy-loam boulder crevices.
    float ledge_sun=smoothstep(0.56,0.88,bed1*0.55+bed2*0.45)*steep*max(f1,f2);
    float ledge_under=smoothstep(0.38,0.10,bed1*0.55+bed2*0.45)*steep*max(f1,f2);
    earth=mix(earth,vec3(0.71,0.65,0.50),ledge_sun*0.42);
    earth=mix(earth,earth*vec3(0.70,0.80,0.95),ledge_under*0.38);
    float moss_pocket=smoothstep(0.54,0.84,n1*0.45+n2*0.55)*(1.0-ledge_sun)*steep*max(f1,f2);
    earth=mix(earth,vec3(0.20,0.28,0.12),moss_pocket*0.30);
    // Cascading grey-ochre talus scree fans settling at the steep-to-gentle hill base.
    float talus=smoothstep(0.48,0.82,n2*0.55+n3*0.45)*foot*steep*max(f1,f2);
    earth=mix(earth,vec3(0.50,0.47,0.38),talus*0.36);
    float crevice_in=mix(1.0,r1*0.46+r2*0.54,max(f1,f2));
    float crevice=smoothstep(0.36,0.08,crevice_in)*(0.32+0.28*steep);
    earth*=1.0-crevice-crack*1.25;
    earth=mix(earth,earth*vec3(0.76,0.86,1.00),crevice*0.62);
    earth*=1.0+micro_bed*(0.82+0.78*steep)+grit;
    // Crisp clumped olive-green shrub, heather & dry grass tufts breaking up smooth scrub edges.
    float tuft=smoothstep(0.42,0.76,n1*0.36+n2*0.42+n3*0.22)*max(f1,f2);
    float veg_w=clamp(gentle*0.64+foot*(0.62-0.14*steep),0.0,0.76)*(1.0-crag_mask*0.68);
    vec3 tuft_col=mix(vec3(0.18,0.26,0.11),vec3(0.37,0.42,0.18),clamp(n2*0.62+n3*0.38,0.0,1.0));
    // Occasional sunlit golden-gorse & russet-heather accents on mid/lower hillsides.
    float heath_spec=smoothstep(0.70,0.90,n2*0.45+n3*0.55)*veg_w*(1.0-steep*0.42)*max(f1,f2);
    tuft_col=mix(tuft_col,vec3(0.52,0.44,0.18),heath_spec*0.62);
    earth=mix(earth,tuft_col,tuft*veg_w);
    // Organic noise-warped Fulda meadow-foot grass skirt grounds the base of brown
    // hillsides into the surrounding olive pasture so the polygon seam dissolves naturally.
    float skirt_z=max(point.z,0.0)+(n0-0.5)*110.0+(n1-0.5)*48.0-talus*34.0;
    float base_skirt=(1.0-smoothstep(6.0,152.0,skirt_z))*smoothstep(-24.0,2.0,point.z)*far_fade;
    vec3 skirt_grass=mix(vec3(0.28,0.345,0.140),vec3(0.47,0.515,0.220),clamp(n0*0.45+n1*0.35+n2*0.20,0.0,1.0));
    earth=mix(earth,skirt_grass,base_skirt*0.80*(1.0-talus*0.42));
    // Mossy damp talus-apron grounding near the meadow foot + warm sunlit Hessian upland
    // heather/grass crown and subtle high-altitude valley-sky rim lift along the upper ridge.
    float ridge_sun=smoothstep(160.0,680.0,max(point.z,0.0))*far_fade;
    float crown_z=max(point.z,0.0)+(n0-0.5)*140.0+(n1-0.5)*56.0;
    float upland_crown=smoothstep(340.0,660.0,crown_z)*far_fade*(1.0-crag_mask*0.58);
    vec3 crown_heath=mix(vec3(0.32,0.365,0.185),vec3(0.50,0.475,0.265),clamp(n1*0.55+n2*0.45,0.0,1.0));
    earth=mix(earth,crown_heath,upland_crown*0.42);
    earth=mix(earth,earth*vec3(0.92,0.97,0.90),foot*0.18*far_fade);
    earth*=mix(vec3(0.955,0.986,1.036),vec3(1.095,1.038,0.925),ridge_sun);
    float crest_haze=smoothstep(430.0,760.0,max(point.z,0.0)+(n0-0.5)*68.0)*smoothstep(1800.0,8500.0,distance)*far_fade;
    earth=mix(earth,vec3(0.60,0.65,0.61),crest_haze*0.24);
    return clamp(earth,vec3(0.07),vec3(0.80));
}

// Analytical multi-octave rotated rocky surface normal relief matched pixel-for-pixel
// to tactical_hill_highres so directional sunlight sculpts rock ledges, crags, and rills.
vec3 tactical_hill_normal(vec3 face,vec3 broad_normal,vec3 point,float px,float distance) {
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/42000.0,2.0));
    float f0=tactical_hill_oct_fade(px,720.0,far_fade);
    float f1=tactical_hill_oct_fade(px,310.0,far_fade);
    float f2=tactical_hill_oct_fade(px,135.0,far_fade);
    float f3=tactical_hill_oct_fade(px,58.0,far_fade);
    if(f0+f1+f2+f3<0.0001)return broad_normal;
    float steep=1.0-smoothstep(0.76,0.96,abs(face.z));
    vec2 h_axis=vec2(face.y,-face.x);
    float h_len=length(h_axis);
    vec3 t_u=h_len>0.001 ? vec3(h_axis/h_len,0.0) : vec3(1.0,0.0,0.0);
    vec3 t_v=normalize(cross(face,t_u));
    vec2 sp=h_len>0.001 ? vec2(dot(point.xy,t_u.xy),point.z) : point.xy;
    vec2 w0=f0>0.001 ? vec2(tactical_hill_vnoise(sp/540.0+vec2(4.7,11.3)).x,
                 tactical_hill_vnoise(sp/540.0+vec2(19.1,3.4)).x)-0.5 : vec2(0.0);
    vec2 w1=f1>0.001 ? vec2(tactical_hill_vnoise((TACTICAL_ROT1*sp)/220.0+vec2(7.2,14.8)).x,
                 tactical_hill_vnoise((TACTICAL_ROT1*sp)/220.0+vec2(23.5,6.1)).x)-0.5 : vec2(0.0);
    vec2 sw=sp+w0*135.0*f0+w1*36.0*f1;
    vec3 g0=f0>0.001 ? tactical_hill_vnoise(sw/720.0+vec2(1.2,5.8)) : vec3(0.5,0.0,0.0);
    vec3 g1=f1>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*sw)/310.0+vec2(8.3,2.9)) : vec3(0.5,0.0,0.0);
    vec3 g2=f2>0.001 ? tactical_hill_vnoise((TACTICAL_ROT2*sw)/135.0+vec2(15.6,9.4)) : vec3(0.5,0.0,0.0);
    vec3 g3=f3>0.001 ? tactical_hill_vnoise((TACTICAL_ROT3*sw)/58.0+vec2(27.1,14.2)) : vec3(0.5,0.0,0.0);
    // Chain-rule pull-back of rotated octave gradients (g.yz * R == transpose(R) * g.yz).
    vec2 dr0=g0.yz*(-sign(2.0*g0.x-1.0))*0.34*f0;
    vec2 dr1=(g1.yz*TACTICAL_ROT1)*(-sign(2.0*g1.x-1.0))*0.44*f1;
    vec2 dr2=(g2.yz*TACTICAL_ROT2)*(-sign(2.0*g2.x-1.0))*0.46*f2;
    vec2 dr3=(g3.yz*TACTICAL_ROT3)*(-sign(2.0*g3.x-1.0))*0.30*f3;
    // Horizontal sedimentary strata shelf relief + meandering downslope erosion gullies.
    vec3 gb1=f1>0.001 ? tactical_hill_vnoise(vec2(sw.x/380.0,sw.y/68.0)+vec2(3.1,7.4)) : vec3(0.5,0.0,0.0);
    vec3 gb2=f2>0.001 ? tactical_hill_vnoise(vec2(sw.x/165.0,sw.y/28.0)+vec2(12.4,5.2)) : vec3(0.5,0.0,0.0);
    vec2 rill_p=vec2(sw.x+sin(sw.y/170.0+g0.x*3.2)*26.0,sw.y);
    vec3 gc1=steep>0.01 && f1>0.001 ? tactical_hill_vnoise(vec2(rill_p.x/115.0,rill_p.y/460.0)+vec2(6.8,19.2)) : vec3(0.5,0.0,0.0);
    vec2 d_bed=(vec2(gb1.y*0.05,gb1.z*0.42)*f1+vec2(gb2.y*0.05,gb2.z*0.36)*f2)*(0.58+0.42*steep);
    vec2 d_rill=vec2(gc1.y*0.32,gc1.z*0.04)*steep*f1;
    vec2 grad=(dr0+dr1+dr2+dr3)*(0.68+0.34*steep)+d_bed+d_rill;
    vec3 perturb=t_u*grad.x+t_v*grad.y;
    perturb-=face*dot(face,perturb);
    float plen=length(perturb);
    if(plen>0.66)perturb*=0.66/plen;
    return normalize(broad_normal-perturb);
}

vec3 tactical_terrain_profile(float family) {
    if(family>7.5 && family<8.5)return vec3(1.20,0.16,0.0);
    if(family>9.5 && family<10.5)return vec3(1.65,0.22,0.0);
    if(family>10.5 && family<11.5)return vec3(0.65,0.09,0.018);
    return vec3(0.0);
}

// The atlas already supplies height neighbours for colour. Convert that same
// gradient through its terrain warp and the original face's tangent plane.
// Source UVs are world-plane projections, so their ambient height gradient
// projects directly onto that plane. No additional derivative or inversion.
vec3 tactical_terrain_slope(vec3 face,vec2 gradient,vec2 uv,float kind,float family) {
    float amplitude=tactical_terrain_profile(family).x;
    bool terrain=(kind>0.5 && kind<3.5) || (kind>6.5 && kind<9.5);
    if(!terrain || amplitude==0.0 || dot(gradient,gradient)<0.00000001)return vec3(0.0);
    vec2 u=vec2(1.0,0.0);vec2 v=vec2(0.0,1.0);
    realism_ground_coordinates(uv,u,v);
    gradient=vec2(dot(gradient,u),dot(gradient,v))/realism_period(family);
    vec3 slope=vec3(gradient,0.0);
    if(kind>8.5)slope=vec3(gradient.x,0.0,gradient.y);
    else if(kind>7.5)slope=vec3(0.0,gradient);
    slope-=face*dot(face,slope);
    return slope*amplitude;
}

// Combine broad and microscopic relief once, preserving the incumbent broad
// normal exactly when fine detail has filtered away. Existing broad slopes
// are never flattened merely because their atlas family has a smaller budget.
vec3 tactical_terrain_normal(vec3 face,vec3 broad,vec3 slope,float family) {
    if(dot(slope,slope)<0.00000001)return broad;
    vec3 tangent=broad/max(dot(face,broad),0.0001)-face;
    float limit=max(length(tangent),tactical_terrain_profile(family).y);
    tangent-=slope;
    tangent*=min(1.0,limit/max(length(tangent),0.000001));
    return normalize(face+tangent);
}

// Dry aggregate gets a low, broad sun response, not a wet reflection. Atlas
// gain controls roughness; pixel footprint and distance quietly remove glints.
vec3 tactical_asphalt_light(vec3 base,vec3 normal,vec3 eye,float gain,float distance,float eye_pixel) {
    vec3 sun=normalize(vec3(-0.58,0.34,0.74));
    vec3 half_vector=sun+eye;
    if(dot(half_vector,half_vector)<0.000001)return base;
    float roughness=clamp(0.78-(gain-1.0)*1.65,0.52,0.95);
    float power=mix(9.0,26.0,1.0-roughness);
    float blur=eye_pixel*power*0.5;
    float grazing_term=1.0-clamp(abs(dot(normal,eye)),0.0,1.0);
    float grazing=grazing_term*grazing_term*grazing_term;
    float range=distance/9000.0;
    float ndoth=max(dot(normal,normalize(half_vector)),0.0);
    float light=ndoth>0.0 ? pow(ndoth,power) : 0.0;
    light*=max(dot(normal,sun),0.0)*(0.38+0.62*grazing);
    light*=0.036/((1.0+blur*blur)*(1.0+range*range));
    // Subtle cool open-sky grazing Fresnel sheen across worn tarmac crown & wheel ruts.
    float sky_sheen=grazing*0.022/((1.0+blur*blur)*(1.0+range*range));
    return base+vec3(0.92,0.89,0.80)*light+vec3(0.68,0.75,0.82)*sky_sheen;
}

// 5-octave orthonormal weathered asphalt, faded country-road edge markings,
// crisp chipped tarmac lip with tight drop-shadow crease, pebbly limestone gravel
// shoulder, and seamless blend weight into the exact surrounding Fulda meadow.
// Returns vec4(road_or_gravel_rgb, verge_meadow_blend).
vec4 tactical_road_verge(vec3 base,vec2 ground,vec2 edges,vec2 footprint,float distance,float eye_pixel) {
    float px=max(distance*max(eye_pixel,0.0004),0.5);
    float spx=max(px,min(max(footprint.x,footprint.y),px*3.8)*0.42);
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/18000.0,2.0));
    float f0=tactical_hill_oct_fade(spx,320.0,far_fade);
    float f1=tactical_hill_oct_fade(spx,140.0,far_fade);
    float f2=tactical_hill_oct_fade(spx,58.0,far_fade);
    float f3=tactical_hill_oct_fade(spx,24.0,far_fade);
    float f4=tactical_hill_oct_fade(spx,9.0,far_fade);
    float width=edges.x+edges.y;
    bool has_edges=edges.x>=0.0 && edges.y>=0.0 && width>=16.0;
    float lat_fade=has_edges ? (1.0-smoothstep(0.18,0.58,px/max(width*0.14,1.0)))*far_fade : 0.0;
    if(f0+f1+f2+f3+f4+lat_fade<0.0001 && !has_edges)return vec4(base,0.0);
    vec2 g1=TACTICAL_ROT1*ground;
    vec2 g2=TACTICAL_ROT2*ground;
    vec2 g3=TACTICAL_ROT3*ground;
    float n0=f0>0.001 ? tactical_hill_vnoise(ground/320.0+vec2(3.4,7.1)).x : 0.5;
    float n1=f1>0.001 ? tactical_hill_vnoise(g1/140.0+vec2(11.2,5.8)).x : 0.5;
    float n2=f2>0.001 ? tactical_hill_vnoise(g2/58.0+vec2(19.7,13.4)).x : 0.5;
    float n3=f3>0.001 ? tactical_hill_vnoise(g3/24.0+vec2(31.5,21.9)).x : 0.5;
    float n4=f4>0.001 ? tactical_hill_vnoise(g1/9.0+vec2(47.3,29.1)).x : 0.5;
    float f5=tactical_hill_oct_fade(spx,6.5,far_fade);
    float n5=f5>0.001 ? tactical_hill_vnoise(g2/6.5+vec2(67.1,43.8)).x : 0.5;
    // Weathered tarmac patches, subtle dark bitumen repair spots & crushed aggregate grit.
    float patch_mod=(n0-0.5)*0.16*f0+(n1-0.5)*0.14*f1;
    float aggregate=(n2-0.5)*0.17*f2+(n3-0.5)*0.16*f3+(n4-0.5)*0.16*f4+(n5-0.5)*0.14*f5;
    // Fine crushed granite/quartz mineral sparkle flecks on close-up asphalt.
    float quartz=smoothstep(0.80,0.96,n5)*0.068*f5;
    float tar_patch=smoothstep(0.74,0.89,n0*0.55+n1*0.45)*0.17*max(f0,f1);
    // Occasional road-crew weathered bitumen repair strips (sharper dark tar repairs
    // with faint pale tar-edge sealant margins along rural German highways).
    float repair_cell=(f0+f1)>0.001 ? tactical_hill_vnoise(vec2(ground.x/520.0,ground.y/260.0)+vec2(18.7,6.4)).x : 0.0;
    float repair_strip=smoothstep(0.76,0.84,repair_cell)*smoothstep(0.28,0.72,n1)*max(f0,f1);
    float repair_rim=smoothstep(0.73,0.77,repair_cell)*(1.0-smoothstep(0.77,0.81,repair_cell))*f1;
    // Crisp dark tar-sealed hairline cracks + occasional weathered transverse frost-heave
    // bitumen joints across rural German asphalt (Nyquist-filtered so far roads stay calm).
    float r2=1.0-abs(2.0*n2-1.0);
    float r3=1.0-abs(2.0*n3-1.0);
    float crack=smoothstep(0.85,0.985,r2)*0.16*f2+smoothstep(0.88,0.99,r3)*0.12*f3;
    float frost_n=(f1+f2)>0.001 ? tactical_hill_vnoise(g1/410.0+vec2(13.4,27.8)).x : 0.5;
    float frost_r=1.0-abs(2.0*frost_n-1.0);
    float frost_crack=smoothstep(0.955,0.996,frost_r)*0.22*max(f1,f2);
    vec3 col=base*(1.0+patch_mod+aggregate-crack-frost_crack-tar_patch-repair_strip*0.18-repair_rim*0.14)+vec3(quartz);
    // Subtle warm-grey crushed stone vs darker bitumen tint separation.
    col=mix(col,col*vec3(1.045,1.022,0.955),smoothstep(0.45,0.82,n1)*0.50*f1);
    col=mix(col,col*vec3(0.93,0.96,1.02),repair_strip*0.38);
    if(!has_edges && (f0+f1)>0.001) {
        // Road junctions & crossroads pick up worn tyre-sweep sheen & warm corner dust.
        float j_dust=smoothstep(0.58,0.88,n0*0.60+n1*0.40)*max(f0,f1);
        col=mix(col,vec3(0.44,0.415,0.345),j_dust*0.18);
    }
    float verge_meadow=0.0;
    if(has_edges) {
        float d_edge=min(edges.x,edges.y);
        float lip_base=min(width*0.115,52.0);
        float edge_warp=1.0+(n1-0.5)*0.44*f1+(n2-0.5)*0.32*f2+(n3-0.5)*0.20*f3;
        float lip_dist=lip_base*edge_warp;
        // Organic creeping meadow verge boundary stays active across ALL distances
        // (Nyquist-antialiased via spx) so the straight road polygon edge vanishes completely.
        float grass_reach=min(lip_base*(0.56+0.26*(n1-0.5)*f1+0.20*(n2-0.5)*f2),lip_dist-max(8.0,lip_base*0.26));
        float grass_aa=max(3.2,spx*0.42);
        verge_meadow=1.0-smoothstep(grass_reach-grass_aa,grass_reach+grass_aa,d_edge);
        if(lat_fade>0.0001) {
            float u=clamp(edges.x/width,0.0,1.0);
            float u_w=u+(n0-0.5)*0.028*f0;
            float t_left=exp(-pow((u_w-0.27)/0.105,2.0));
            float t_right=exp(-pow((u_w-0.73)/0.105,2.0));
            float tracks=clamp(t_left+t_right,0.0,1.0)*lat_fade;
            float crown=exp(-pow((u_w-0.50)/0.115,2.0))*lat_fade;
            // Twin darker armoured/truck wheel ruts + pale dusty central crown ridge.
            col*=1.0-tracks*(0.13+0.03*(n1-0.5)*f1)+crown*0.075;
            col=mix(col,col*vec3(1.055,1.032,0.955),crown*0.45);
            // Subtle weathered bitumen center-crown paving seam (iconic two-pass rural asphalt joint).
            float seam_w=max(width*0.007,2.4);
            float seam_fade=(1.0-smoothstep(0.22,0.65,px/max(seam_w,1.0)))*lat_fade;
            float center_seam=exp(-pow((abs(u_w-0.50)*width)/max(seam_w,1.4),2.0))*smoothstep(0.22,0.72,n2*0.6+n3*0.4)*seam_fade;
            col*=1.0-center_seam*0.24;
            // Subtle weathered pale-chalk rural road edge guidelines (broken by wear/grit).
            float line_pos=min(width*0.175,78.0);
            float line_w=max(width*0.015,4.2);
            float line_fade=(1.0-smoothstep(0.22,0.65,px/max(line_w,1.0)))*lat_fade;
            float wear=smoothstep(0.24,0.62,n1*0.5+n2*0.35+n3*0.15);
            float edge_line=exp(-pow((d_edge-line_pos)/max(line_w*0.65,1.5),2.0))*wear*line_fade;
            col=mix(col,vec3(0.68,0.67,0.60),edge_line*0.30);
        }
        // Crisp chipped asphalt lip stepping cleanly down onto the pebbly gravel shoulder.
        float lip_aa=max(1.8,spx*0.28);
        float tarmac_mask=smoothstep(lip_dist-lip_aa,lip_dist+lip_aa,d_edge);
        // Tight dark cast-shadow drop crease right beneath the crumbled asphalt lip.
        float lip_crease=exp(-pow((d_edge-(lip_dist-2.8))/max(3.6+spx*0.20,1.8),2.0))*lat_fade;
        // Crisp worn sunlit grey chipped bevel + light dust drift right along the tarmac rim.
        float lip_bevel=exp(-pow((d_edge-(lip_dist+2.6))/max(3.2+spx*0.20,1.8),2.0))*lat_fade;
        float silt_reach=10.0+16.0*smoothstep(0.45,0.88,n0*0.55+n1*0.45);
        float gutter_dust=exp(-pow((d_edge-(lip_dist+silt_reach*0.50))/max(silt_reach+spx*0.25,6.0),2.0))*smoothstep(0.32,0.80,n1*0.58+n2*0.42)*lat_fade;
        col=mix(col,vec3(0.48,0.45,0.36),gutter_dust*0.24*tarmac_mask);
        col+=vec3(0.068,0.064,0.054)*lip_bevel*(0.72+0.55*n4)*tarmac_mask;
        // Crisp pebbly pale-limestone & warm Fulda loam gravel shoulder outside the tarmac.
        vec3 gravel=mix(vec3(0.34,0.32,0.25),vec3(0.53,0.495,0.395),clamp(n2*0.50+n3*0.50,0.0,1.0));
        float pebbles=(n3-0.5)*0.30*f3+(n4-0.5)*0.30*f4+(n5-0.5)*0.22*f5;
        float stone_glint=smoothstep(0.78,0.95,n4)*0.085*f4;
        gravel=gravel*(1.0+pebbles-lip_crease*0.34)+vec3(stone_glint,stone_glint*0.97,stone_glint*0.86);
        col=mix(gravel,col,tarmac_mask);
        col*=1.0-lip_crease*0.22*tarmac_mask;
        // Scattered stray meadow-grass tufts poking organically through the outer gravel shoulder.
        float stray_tuft=smoothstep(0.66,0.88,n2*0.42+n3*0.58)*(1.0-tarmac_mask)*smoothstep(lip_dist,grass_reach,d_edge)*lat_fade;
        verge_meadow=clamp(verge_meadow+stray_tuft*0.62,0.0,1.0);
    }
    return vec4(clamp(col,vec3(0.06),vec3(0.80)),verge_meadow);
}

vec3 tactical_road_highres(vec3 base,vec2 ground,vec2 edges,vec2 footprint,float distance,float eye_pixel) {
    return tactical_road_verge(base,ground,edges,footprint,distance,eye_pixel).rgb;
}

// 5-octave orthonormal mid-ground meadow pasture, clover, dry-grass & turf micro-tuft
// texture spanning 680u down to 20u, anchoring 3D grass clumps and green hill slopes.
vec3 tactical_meadow_highres(vec3 base,vec2 ground,vec2 footprint,float distance,float eye_pixel,bool hill_slope) {
    float px=max(distance*max(eye_pixel,0.0004),0.5);
    float spx=hill_slope ? max(px,1.0) : max(px,min(max(footprint.x,footprint.y),px*3.6)*0.38);
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/(hill_slope ? 36000.0 : 26000.0),2.0));
    float f0=tactical_hill_oct_fade(spx,680.0,far_fade);
    float f1=tactical_hill_oct_fade(spx,290.0,far_fade);
    float f2=tactical_hill_oct_fade(spx,125.0,far_fade);
    float f3=tactical_hill_oct_fade(spx,52.0,far_fade);
    float f4=tactical_hill_oct_fade(spx,20.0,far_fade);
    vec3 col=base;
    if(f0+f1+f2+f3+f4>=0.0001) {
    vec2 w0=f0>0.001 ? vec2(tactical_hill_vnoise(ground/460.0+vec2(2.3,9.7)).x,
                 tactical_hill_vnoise(ground/460.0+vec2(17.4,4.2)).x)-0.5 : vec2(0.0);
    vec2 gw=ground+w0*95.0*f0;
    float n0=f0>0.001 ? tactical_hill_vnoise(gw/680.0+vec2(5.1,1.9)).x : 0.5;
    float n1=f1>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*gw)/290.0+vec2(12.8,6.3)).x : 0.5;
    float n2=f2>0.001 ? tactical_hill_vnoise((TACTICAL_ROT2*gw)/125.0+vec2(24.1,15.7)).x : 0.5;
    float n3=f3>0.001 ? tactical_hill_vnoise((TACTICAL_ROT3*gw)/52.0+vec2(39.4,27.2)).x : 0.5;
    float n4=f4>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*gw)/20.0+vec2(55.6,38.9)).x : 0.5;
    // Broad pasture damp-hollow green vs sunlit golden-ochre dry meadow patches,
    // layered over soft organic Hessian agricultural field-tone patchwork.
    float field_w=tactical_hill_vnoise((TACTICAL_ROT1*gw)/2200.0+vec2(17.3,9.4)).x;
    float field_c=tactical_hill_vnoise((TACTICAL_ROT2*gw)/1650.0+vec2(4.2,23.6)).x;
    float pasture=clamp(n0*0.56+n1*0.44,0.0,1.0);
    float dry=smoothstep(0.48,0.82,pasture)*max(f0,f1);
    float lush=smoothstep(0.50,0.18,pasture)*max(f0,f1);
    float field_fade=1.0/(1.0+pow(max(distance,0.0)/28000.0,2.0));
    vec3 ag_tint=mix(vec3(0.94,1.03,0.95),vec3(1.07,1.03,0.89),smoothstep(0.25,0.75,field_w));
    ag_tint=mix(ag_tint,vec3(0.95,1.00,0.96),smoothstep(0.58,0.88,field_c)*0.45);
    col*=mix(vec3(1.0),ag_tint,field_fade*0.85);
    float slope_boost=hill_slope ? 1.38 : 1.0;
    col=mix(col,col*vec3(1.13,1.055,0.81),dry*0.55*slope_boost);
    col=mix(col,col*vec3(0.84,0.965,0.81),lush*0.50*slope_boost);
    if(hill_slope && (f0+f1)>0.001) {
        // Pastoral Fulda hillside character: warm sunlit hay-meadow swaths, sweeping
        // wind-combed golden-green grass waves & subtle chalk/loam sheep-track wear.
        float swath=smoothstep(0.46,0.84,tactical_hill_vnoise(vec2(gw.x/1150.0,gw.y/340.0)+vec2(8.4,3.1)).x)*f0;
        float wind_wave=smoothstep(0.42,0.84,tactical_hill_vnoise(vec2((gw.x*0.85+gw.y*0.52)/480.0,(gw.y*0.85-gw.x*0.52)/145.0)+vec2(19.3,6.7)).x)*max(f0,f1);
        float loam_bank=smoothstep(0.76,0.93,n1*0.55+n2*0.45)*max(f1,f2);
        col=mix(col,col*vec3(1.09,1.045,0.86),swath*0.34);
        col=mix(col,col*vec3(1.10,1.08,0.84),wind_wave*0.28);
        col=mix(col,vec3(0.44,0.39,0.26),loam_bank*0.26);
    }
    // Crisp mid-scale turf clumps & shadowed soil/thatch pockets between tufts.
    float r2=1.0-abs(2.0*n2-1.0);
    float r3=1.0-abs(2.0*n3-1.0);
    float clump=(r2*r2-0.35)*0.16*f2+(r3*r3-0.35)*0.15*f3;
    float micro=(n2-0.5)*0.14*f2+(n3-0.5)*0.15*f3+(n4-0.5)*0.14*f4;
    float thatch=smoothstep(0.30,0.08,mix(1.0,n2*0.55+n3*0.45,max(f2,f3)))*(hill_slope ? 0.16 : 0.12);
    col*=1.0+(clump+micro)*slope_boost-thatch;
    // Fine close-range turf root-dapple & subtle directional grass-blade fiber
    // micro-texture (7.5u/px Nyquist-filtered).
    float f5_m=tactical_hill_oct_fade(spx,7.5,1.0/(1.0+pow(max(distance,0.0)/2200.0,2.0)));
    if(f5_m>0.001) {
        float turf_dapple=(tactical_hill_vnoise((TACTICAL_ROT2*gw)/7.5+vec2(47.2,13.6)).x-0.5)*0.16*f5_m;
        float turf_blade=(tactical_hill_vnoise(vec2((TACTICAL_ROT1*gw).x/5.0,(TACTICAL_ROT1*gw).y/14.0)+vec2(19.4,8.2)).x-0.5)*0.10*f5_m;
        col*=1.0+turf_dapple+turf_blade;
    }
    // Delicate near-field Fulda meadow wildflower pinpoints (buttercup gold,
    // chamomile ivory, and rare clover rose/thyme) at true fine blossom scale
    // so mid-distance meadows stay clean and organic without broad smudges.
    float wf_fade=tactical_hill_oct_fade(spx,6.8,1.0/(1.0+pow(max(distance,0.0)/1450.0,2.0)));
    if(wf_fade>0.001) {
        float meadow_patch=smoothstep(0.46,0.78,n1*0.55+n2*0.45);
        float w_gold=smoothstep(0.922,0.985,tactical_hill_vnoise((TACTICAL_ROT2*gw)/6.2+vec2(71.3,19.8)).x);
        float w_ivory=smoothstep(0.928,0.986,tactical_hill_vnoise((TACTICAL_ROT3*gw)/5.6+vec2(33.7,84.2)).x);
        float w_clover=smoothstep(0.942,0.990,tactical_hill_vnoise((TACTICAL_ROT1*gw)/5.8+vec2(91.4,42.6)).x);
        float w_thyme=smoothstep(0.948,0.992,tactical_hill_vnoise((TACTICAL_ROT2*gw)/6.0+vec2(14.8,62.3)).x);
        col=mix(col,vec3(0.84,0.74,0.18),w_gold*meadow_patch*wf_fade*0.64);
        col=mix(col,vec3(0.86,0.84,0.72),w_ivory*meadow_patch*wf_fade*0.52);
        col=mix(col,vec3(0.68,0.44,0.50),w_clover*meadow_patch*(1.0-dry*0.6)*wf_fade*0.42);
        col=mix(col,vec3(0.58,0.46,0.62),w_thyme*meadow_patch*(1.0-lush*0.5)*wf_fade*0.36);
    }
    }
    // Seamless far-field Fulda valley mist transition: cools and softly veils distant
    // flat pasture toward the misty woodland base so the horizon line melts organically.
    if(!hill_slope && distance>4200.0) {
        float valley_mist=smoothstep(4200.0,24000.0,distance)*0.42;
        col=mix(col,vec3(0.47,0.56,0.48),valley_mist);
    }
    return clamp(col,vec3(0.06),vec3(0.80));
}

// Handcrafted outdoor weathering, per-tile roof variation, plaster/plinth realism,
// and ground-contact AO for Tactical buildings, hangars, and German farmhouses
// (walls <=20.4, corrugated/flat roofs <=20.45, pitched tiled roofs >20.45).
vec3 tactical_structure_weathering_tint(vec2 source,vec2 footprint,float kind,float distance,float eye_pixel) {
    float px=max(distance*max(eye_pixel,0.0004),0.5);
    float spx=max(px,min(max(footprint.x,footprint.y),px*3.5)*0.45);
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/20000.0,2.0));
    float f0=tactical_hill_oct_fade(spx,160.0,far_fade);
    float f1=tactical_hill_oct_fade(spx,64.0,far_fade);
    float f2=tactical_hill_oct_fade(spx,24.0,far_fade);
    if(f0+f1+f2<0.0001 && far_fade<0.001)return vec3(1.0);
    float n0=tactical_hill_vnoise(source/160.0+vec2(4.2,8.7)).x;
    float n1=f1>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*source)/64.0+vec2(14.3,5.1)).x : 0.5;
    float n2=f2>0.001 ? tactical_hill_vnoise(source/24.0+vec2(29.1,17.4)).x : 0.5;
    vec3 tint=vec3(1.0);
    if(kind<=20.4) {
        // Ground-contact AO + aged stone damp-course / soil-splash zone at meadow contact.
        float splash_h=50.0*(0.78+0.42*n0);
        float base_ao=(1.0-smoothstep(0.0,splash_h,max(source.y,0.0)))*far_fade;
        float tight_ao=(1.0-smoothstep(0.0,15.0,max(source.y,0.0)))*far_fade;
        tint*=1.0-base_ao*0.16-tight_ao*0.16;
        tint=mix(tint,tint*vec3(0.93,0.92,0.82),base_ao*0.62);
        // Subtle lime-plaster trowel undulation + vertical rain-runoff weathering streaks.
        float rib_fade=tactical_hill_oct_fade(max(footprint.x,px),14.0,far_fade);
        float rib=sin(source.x*(6.2831853/14.0))*0.038*rib_fade;
        float streak_n=tactical_hill_vnoise(vec2(source.x/24.0,source.y/145.0)+vec2(6.5,2.3)).x;
        float streak=smoothstep(0.52,0.88,streak_n)*0.11*f1;
        float stucco=(n0-0.5)*0.08*f0+(n1-0.5)*0.10*f1+(n2-0.5)*0.09*f2;
        tint*=1.0+rib-streak+stucco;
        tint=mix(tint,tint*vec3(1.03,1.01,0.96),smoothstep(0.42,0.82,n0)*0.35*f0);
    } else if(kind<=20.45) {
        // Corrugated & paneled industrial/hangar roofs (US Base, sheds):
        // per-sheet galvanized tone shifts, crisp standing ribs & oxidized patina.
        float rib_fade=tactical_hill_oct_fade(max(footprint.x,px),16.0,far_fade);
        float rib=sin(source.x*(6.2831853/16.0))*0.068*rib_fade;
        float panel_fade=tactical_hill_oct_fade(max(footprint.x,footprint.y),64.0,far_fade);
        vec2 sheet_id=floor(vec2(source.x/64.0,source.y/96.0));
        float sheet_h=tactical_hill_hash(sheet_id+vec2(17.0,31.0));
        float sheet_var=(sheet_h-0.5)*0.12*panel_fade;
        float patina=(n0-0.5)*0.13*f0+(n1-0.5)*0.12*f1+(n2-0.5)*0.08*f2;
        float stain=smoothstep(0.54,0.88,n0*0.55+n1*0.45)*0.10*max(f0,f1);
        tint*=1.0+rib+sheet_var+patina-stain;
        tint=mix(tint,tint*vec3(1.05,0.99,0.92),stain*1.25);
        tint=mix(tint,tint*vec3(0.95,0.99,1.04),smoothstep(0.55,0.90,sheet_h)*0.40*panel_fade);
    } else {
        // Handcrafted pitched clay/slate tiled roofs (German farmhouses, village houses):
        // individual kiln-fired per-tile tonal variation, sunlit lower lip & overlap shadow,
        // plus mossy aged patina tucked across weathered roof slopes.
        float tile_fade=tactical_hill_oct_fade(min(footprint.x,footprint.y)*0.75,26.0,far_fade);
        float row=floor(source.y/14.0);
        float stagger=mod(row,2.0)*0.5;
        vec2 tile_id=vec2(floor(source.x/18.0+stagger),row);
        float th1=tactical_hill_hash(tile_id+vec2(5.0,13.0));
        float th2=tactical_hill_hash(tile_id+vec2(41.0,7.0));
        float tile_fy=fract(source.y/14.0);
        // Subtle shadow directly beneath the overhanging course above + sunlit tile lip.
        float under_shadow=(1.0-smoothstep(0.0,0.26,tile_fy))*0.17*tile_fade;
        float lip_catch=smoothstep(0.74,0.96,tile_fy)*0.09*tile_fade;
        float tile_val=(th1-0.5)*0.22*tile_fade;
        vec3 tile_chroma=mix(vec3(0.93,0.95,1.02),vec3(1.07,0.99,0.90),th2);
        float patina=(n0-0.5)*0.12*f0+(n1-0.5)*0.11*f1+(n2-0.5)*0.07*f2;
        float moss=smoothstep(0.56,0.86,n0*0.52+n1*0.48)*0.13*max(f0,f1);
        tint*=mix(vec3(1.0),tile_chroma,tile_fade*0.85);
        tint*=1.0+tile_val+lip_catch-under_shadow+patina-moss*0.52;
        tint=mix(tint,tint*vec3(0.86,0.98,0.80),moss*0.85);
    }
    return clamp(tint,vec3(0.56),vec3(1.20));
}

// Lush worn German farmhouse courtyard pasture turf (anchored to world coordinates),
// breaking up flat uniform paddock green with subtle grazing wear and clover clumps.
vec3 tactical_courtyard_turf(vec3 base,vec2 ground,vec2 footprint,float distance,float eye_pixel) {
    float px=max(distance*max(eye_pixel,0.0004),0.5);
    float spx=max(px,min(max(footprint.x,footprint.y),px*3.5)*0.40);
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/14000.0,2.0));
    float f0=tactical_hill_oct_fade(spx,96.0,far_fade);
    float f1=tactical_hill_oct_fade(spx,38.0,far_fade);
    float f2=tactical_hill_oct_fade(spx,14.0,far_fade);
    if(f0+f1+f2<0.0001)return base;
    float n0=f0>0.001 ? tactical_hill_vnoise(ground/96.0+vec2(3.7,8.2)).x : 0.5;
    float n1=f1>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*ground)/38.0+vec2(14.1,6.5)).x : 0.5;
    float n2=f2>0.001 ? tactical_hill_vnoise((TACTICAL_ROT2*ground)/14.0+vec2(27.4,19.3)).x : 0.5;
    vec3 col=base;
    // Worn earthy paddock patches & lush clover tufts around the farmhouse yard.
    float worn=smoothstep(0.56,0.86,n0*0.60+n1*0.40)*max(f0,f1);
    float lush=smoothstep(0.46,0.16,n0*0.55+n1*0.45)*max(f0,f1);
    col=mix(col,col*vec3(1.12,1.03,0.80),worn*0.58);
    col=mix(col,col*vec3(0.86,0.98,0.80),lush*0.52);
    col*=1.0+(n1-0.5)*0.16*f1+(n2-0.5)*0.18*f2;
    return clamp(col,vec3(0.05),vec3(0.78));
}

// High-resolution optical architectural & armoured vehicle glazing:
// deep dark-interior depth, subtle pane wave variation, crisp cerulean sky/cloud
// Fresnel reflections, cool soda-lime glass tint, and sunlit specular glints.
vec3 tactical_glazing_highres(vec3 base,vec3 normal,vec3 eye,vec2 source_uv,float distance,float eye_pixel,float gain) {
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/10000.0,2.0));
    float pane_n=tactical_hill_vnoise(source_uv/18.0+vec2(4.7,9.1)).x-0.5;
    vec3 n=normalize(normal+vec3(pane_n*0.045*far_fade,pane_n*0.035*far_fade,0.0));
    vec3 ray=reflect(-eye,n);
    float facing=clamp(abs(dot(n,eye)),0.0,1.0);
    float rough=clamp(0.18+(1.0-gain)*0.95,0.08,0.45);
    vec3 sky=tactical_optical_environment(tactical_sky_colour(ray),ray,rough);
    // Boost clear sky reflection richness + crisp bright cloud-horizon streak.
    sky=mix(sky,vec3(0.44,0.68,0.88),smoothstep(0.08,0.55,max(ray.z,0.0))*0.24);
    float fresnel=tactical_optical_fresnel(facing,0.14,0.78)*(1.0-rough*0.14);
    // Deep cool-slate interior glass core gives windows real architectural depth.
    vec3 interior=base*vec3(0.54,0.66,0.72)*(0.90+0.20*pane_n*far_fade);
    vec3 col=mix(interior,sky,fresnel);
    vec3 sun=normalize(vec3(-0.58,0.34,0.74));
    vec3 sum=sun+eye;
    vec3 halfway=sum/max(length(sum),0.0001);
    vec2 response=tactical_optical_response(gain,48.0,eye_pixel);
    float glint=pow(max(dot(n,halfway),0.0),response.y)*response.x*max(dot(n,sun),0.0);
    glint*=0.24*(1.0-smoothstep(800.0,5500.0,distance))*tactical_glint_fade(distance,eye_pixel);
    col+=vec3(1.0,0.97,0.88)*glint;
    return clamp(col,vec3(0.03),vec3(0.95));
}

// Analytical 3-octave rolling meadow undulation normal for Tactical green hillsides
// and gentle sun-dappled swells across flat Fulda meadow plains.
vec3 tactical_meadow_normal(vec3 face,vec3 broad_normal,vec2 ground,vec2 footprint,float distance,float eye_pixel,bool hill_slope) {
    float px=max(distance*max(eye_pixel,0.0004),0.5);
    float spx=max(px,min(max(footprint.x,footprint.y),px*3.6)*0.38);
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/(hill_slope ? 36000.0 : 18000.0),2.0));
    float f0=tactical_hill_oct_fade(spx,680.0,far_fade);
    float f1=tactical_hill_oct_fade(spx,290.0,far_fade);
    float f2=tactical_hill_oct_fade(spx,125.0,far_fade);
    if(f0+f1+f2<0.0001)return broad_normal;
    vec3 g0=f0>0.001 ? tactical_hill_vnoise(ground/680.0+vec2(5.1,1.9)) : vec3(0.5,0.0,0.0);
    vec3 g1=f1>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*ground)/290.0+vec2(12.8,6.3)) : vec3(0.5,0.0,0.0);
    vec3 g2=f2>0.001 ? tactical_hill_vnoise((TACTICAL_ROT2*ground)/125.0+vec2(24.1,15.7)) : vec3(0.5,0.0,0.0);
    float amp=hill_slope ? 1.0 : 0.44;
    vec2 grad=(g0.yz*0.34*f0+(g1.yz*TACTICAL_ROT1)*0.36*f1+(g2.yz*TACTICAL_ROT2)*0.24*f2)*amp;
    vec3 perturb=vec3(grad.x,grad.y,0.0);
    perturb-=face*dot(face,perturb);
    float plen=length(perturb);
    float cap=hill_slope ? 0.38 : 0.22;
    if(plen>cap)perturb*=cap/plen;
    return normalize(broad_normal-perturb);
}

// Analytical physical road camber (parabolic rural crown + concave wheel ruts +
// crumbled asphalt curb lip) combined with 3-octave weathered aggregate micro-normals.
vec3 tactical_road_normal(vec3 face,vec3 broad_normal,vec2 ground,vec2 edges,vec2 dx,vec2 dy,vec2 edge_d,vec2 footprint,float distance,float eye_pixel) {
    float px=max(distance*max(eye_pixel,0.0004),0.5);
    float spx=max(px,min(max(footprint.x,footprint.y),px*3.8)*0.42);
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/16000.0,2.0));
    float f1=tactical_hill_oct_fade(spx,140.0,far_fade);
    float f2=tactical_hill_oct_fade(spx,58.0,far_fade);
    float f3=tactical_hill_oct_fade(spx,24.0,far_fade);
    float width=edges.x+edges.y;
    bool has_edges=edges.x>=0.0 && edges.y>=0.0 && width>=16.0;
    float lat_fade=has_edges ? (1.0-smoothstep(0.18,0.58,px/max(width*0.14,1.0)))*far_fade : 0.0;
    if(f1+f2+f3+lat_fade<0.0001)return broad_normal;
    vec3 g1=f1>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*ground)/140.0+vec2(11.2,5.8)) : vec3(0.5,0.0,0.0);
    vec3 g2=f2>0.001 ? tactical_hill_vnoise((TACTICAL_ROT2*ground)/58.0+vec2(19.7,13.4)) : vec3(0.5,0.0,0.0);
    vec3 g3=f3>0.001 ? tactical_hill_vnoise((TACTICAL_ROT3*ground)/24.0+vec2(31.5,21.9)) : vec3(0.5,0.0,0.0);
    vec2 grad=(g1.yz*TACTICAL_ROT1)*0.09*f1+(g2.yz*TACTICAL_ROT2)*0.12*f2+(g3.yz*TACTICAL_ROT3)*0.10*f3;
    // Recover world-space cross-road unit vector from screen-space Jacobian of (ground, edges.x).
    if(has_edges && lat_fade>0.0001) {
        float det=dx.x*dy.y-dx.y*dy.x;
        float scale=length(dx)*length(dy);
        if(scale>0.000001 && abs(det)>scale*0.0005) {
            vec2 across_raw=vec2(edge_d.x*dy.y-edge_d.y*dx.y,dx.x*edge_d.y-dy.x*edge_d.x)/det;
            float alen=length(across_raw);
            if(alen>0.0001) {
                vec2 across=across_raw/alen;
                float u=clamp(edges.x/width,0.0,1.0);
                // Parabolic crown height h(u) ~ -(u-0.5)^2 -> outward slope dh/du ~ -2*(u-0.5),
                // so normal tilts slightly outward toward each verge (real rural road camber!).
                float camber=-(u-0.5)*0.36*lat_fade;
                // Subtle concave wheel-rut depressions at u=0.27 and u=0.73.
                float rut_l=((u-0.27)/0.085)*exp(-pow((u-0.27)/0.085,2.0));
                float rut_r=((u-0.73)/0.085)*exp(-pow((u-0.73)/0.085,2.0));
                float ruts=(rut_l+rut_r)*0.105*lat_fade;
                // Crumbled tarmac step-down lip slope where asphalt meets the gravel verge,
                // fading cleanly to flat meadow normal before the polygon edge (d_edge == 0).
                float d_edge=min(edges.x,edges.y);
                float side_sign=edges.x<edges.y ? 1.0 : -1.0;
                float lip_base=min(width*0.115,52.0);
                float lip_dist=lip_base*(1.0+(g1.x-0.5)*0.44*f1+(g2.x-0.5)*0.32*f2);
                float lip_bevel=exp(-pow((d_edge-lip_dist)/max(4.0+spx*0.25,2.2),2.0))*0.28*side_sign*lat_fade;
                float road_zone=smoothstep(lip_base*0.35,lip_base*0.72,d_edge);
                grad-=across*((camber+ruts)*road_zone+lip_bevel);
                grad*=road_zone;
            }
        }
    }
    vec3 perturb=vec3(grad.x,grad.y,0.0);
    perturb-=face*dot(face,perturb);
    float plen=length(perturb);
    if(plen>0.34)perturb*=0.34/plen;
    return normalize(broad_normal-perturb);
}

// 6-octave animated European Fulda river water with seamless organic riverbank
// margins: Nyquist-gated cross-ripples, translucent sandy-silt shallows & caustics,
// wet cobble/loam shoreline lip, and exact meadow blend weight (bank_meadow) so
// straight river polygon edges dissolve completely across all distances.
// Returns vec4(water_or_bank_rgb, bank_meadow_blend).
vec4 tactical_water_highres(vec2 water,vec2 bank_edges,vec2 footprint,vec3 face,vec3 eye,float broad,float fine,float eye_pixel,float distance,float gain) {
    float px=max(distance*max(eye_pixel,0.0004),0.5);
    float spx=max(px,min(max(footprint.x,footprint.y),px*3.8)*0.40);
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/24000.0,2.0));
    float f0=tactical_hill_oct_fade(spx,340.0,far_fade);
    float f1=tactical_hill_oct_fade(spx,160.0,far_fade);
    float f2=tactical_hill_oct_fade(spx,76.0,far_fade);
    float f3=tactical_hill_oct_fade(spx,36.0,far_fade);
    float f4=tactical_hill_oct_fade(spx,17.0,far_fade);
    float f5=tactical_hill_oct_fade(spx,8.5,far_fade);
    bool lake_corner=bank_edges.x<=-0.5 && bank_edges.y<=-0.5;
    float width=lake_corner ? 1400.0 : (bank_edges.x+bank_edges.y);
    bool has_banks=lake_corner || (bank_edges.x>=0.0 && bank_edges.y>=0.0 && width>=32.0);
    float d_edge=lake_corner ? min(max(-bank_edges.x-1.0,0.0),max(-bank_edges.y-1.0,0.0)) : (has_banks ? min(bank_edges.x,bank_edges.y) : 1e6);
    float shore_base=has_banks ? min(width*0.145,118.0) : 0.0;
    float b0=0.5,b1=0.5,b2=0.5,b3=0.5;
    float shore_dist=0.0,d_water=1e6,detail_fade=0.0,bank_meadow=0.0,grass_reach=0.0;
    bool in_bank_band=has_banks && d_edge<shore_base*1.75+165.0;
    if(in_bank_band) {
        b0=tactical_hill_vnoise(water/240.0+vec2(6.3,14.7)).x;
        b1=tactical_hill_vnoise((TACTICAL_ROT1*water)/92.0+vec2(19.2,4.1)).x;
        b2=f2>0.001 ? tactical_hill_vnoise((TACTICAL_ROT2*water)/34.0+vec2(37.6,23.8)).x : 0.5;
        float shore_warp=1.0+(b0-0.5)*0.58+(b1-0.5)*0.34*max(f0,f1)+(b2-0.5)*0.16*f2;
        shore_dist=shore_base*shore_warp;
        d_water=d_edge-shore_dist;
        detail_fade=(1.0-smoothstep(0.18,0.62,px/max(width*0.14,1.0)))*far_fade;
        float shelf_w=mix(14.0,32.0,b1)*mix(0.65,1.0,detail_fade);
        grass_reach=max(shore_dist-shelf_w,shore_base*0.28);
        float grass_aa=max(4.5,spx*0.48);
        bank_meadow=1.0-smoothstep(grass_reach-grass_aa,grass_reach+grass_aa,d_edge);
        // Pure-meadow outer margin: skip all 6 water wave octaves & sky reflections!
        if(bank_meadow>=0.999)return vec4(0.0,0.0,0.0,1.0);
        b3=f3>0.001 ? tactical_hill_vnoise((TACTICAL_ROT3*water)/13.0+vec2(53.1,41.4)).x : 0.5;
    }
    float ph=tactical_water_phase;
    // Two opposing river-current drift directions create living cross-chop.
    vec2 drift_a=vec2(26.0,-18.0)*ph;
    vec2 drift_b=vec2(-19.0,-24.0)*ph;
    vec2 drift_c=vec2(14.0,22.0)*ph;
    vec3 w0=f0>0.001 ? tactical_hill_vnoise((water+drift_a)/340.0+vec2(2.1,6.4)) : vec3(0.5,0.0,0.0);
    vec3 w1=f1>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*(water+drift_b))/160.0+vec2(9.3,3.7)) : vec3(0.5,0.0,0.0);
    vec3 w2=f2>0.001 ? tactical_hill_vnoise((TACTICAL_ROT2*(water+drift_a*1.35))/76.0+vec2(17.5,11.2)) : vec3(0.5,0.0,0.0);
    vec3 w3=f3>0.001 ? tactical_hill_vnoise((TACTICAL_ROT3*(water+drift_c*1.65))/36.0+vec2(29.8,19.4)) : vec3(0.5,0.0,0.0);
    vec3 w4=f4>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*(water+drift_b*2.10))/17.0+vec2(44.2,27.9)) : vec3(0.5,0.0,0.0);
    vec3 w5=f5>0.001 ? tactical_hill_vnoise((TACTICAL_ROT2*(water+drift_a*2.65))/8.5+vec2(61.7,39.3)) : vec3(0.5,0.0,0.0);
    // Broad drifting cat's-paw wind-gust patches: calm glassy pools mirror the alpine
    // sky & clouds while neighbouring breeze-ruffled patches dance with tight ripples.
    float gust_n=f0>0.001 ? tactical_hill_vnoise((TACTICAL_ROT1*(water+drift_a*0.55))/420.0+vec2(14.6,27.3)).x : 0.5;
    float gust=smoothstep(0.28,0.78,gust_n);
    float fine_gust=mix(0.42,1.38,gust);
    vec2 grad=w0.yz*0.085*f0+(w1.yz*TACTICAL_ROT1)*0.115*f1+(w2.yz*TACTICAL_ROT2)*(0.130*mix(0.65,1.22,gust))*f2
             +((w3.yz*TACTICAL_ROT3)*0.115*f3+(w4.yz*TACTICAL_ROT1)*0.095*f4+(w5.yz*TACTICAL_ROT2)*0.065*f5)*fine_gust;
    vec3 normal=normalize(face+vec3(-grad*1.85,0.0));
    float facing=clamp(dot(normal,eye),0.0,1.0);
    float rough=clamp(0.20+(1.0-gain)*0.48+gust*0.14,0.10,0.56);
    vec3 refl_ray=reflect(-eye,normal);
    refl_ray.z=max(refl_ray.z,0.03);
    vec3 sky_refl=tactical_sky_colour(normalize(refl_ray));
    vec3 sun=normalize(vec3(-0.58,0.34,0.74));
    float sun_align=pow(max(dot(normalize(refl_ray),sun),0.0),3.0);
    float tree_refl=smoothstep(0.0,0.038,refl_ray.z)*(1.0-smoothstep(0.038,0.135,refl_ray.z));
    sky_refl=mix(sky_refl,vec3(0.24,0.36,0.23),tree_refl*0.44*(1.0-rough*0.45));
    sky_refl=mix(sky_refl,vec3(0.38,0.65,0.88),smoothstep(0.08,0.52,refl_ray.z)*0.28*(1.0-gust*0.25));
    sky_refl+=vec3(0.18,0.155,0.10)*sun_align*(1.0-rough*0.65);
    float fresnel=tactical_optical_fresnel(facing,0.045,0.90)*(1.0-rough*0.16);
    // Translucent shallow Fulda river bed: deep teal-emerald channel vs warm olive-silt shoals.
    float current=clamp(w0.x*0.52+w1.x*0.32+w2.x*0.16,0.0,1.0);
    vec3 deep_col=vec3(0.080,0.200,0.228);
    vec3 shoal_col=vec3(0.175,0.265,0.215);
    vec3 body=mix(deep_col,shoal_col,clamp(current*0.72+broad*1.25,0.0,1.0));
    body*=0.94+0.12*w1.x*f1+0.06*w2.x*f2+fine*0.03;
    float crest=smoothstep(0.50,0.86,w2.x*0.55+w3.x*0.45)*max(f2,f3)*fine_gust;
    float trough=smoothstep(0.46,0.14,w1.x*0.55+w2.x*0.45)*max(f1,f2);
    vec3 colour=mix(body,sky_refl,clamp(fresnel,0.06,0.90));
    colour+=vec3(0.042,0.060,0.056)*crest-vec3(0.018,0.028,0.026)*trough;
    // Crisp band-limited sunlit sparkle glints dancing along wind-ruffled ripple facets.
    vec3 sum=sun+eye;
    vec3 halfway=sum/max(length(sum),0.0001);
    float ndh=max(dot(normal,halfway),0.0);
    float ndl=max(dot(normal,sun),0.0);
    float glint_fade=tactical_glint_fade(distance,eye_pixel)*max(f1,f2);
    float broad_spec=pow(ndh,28.0)*0.12*ndl*glint_fade;
    float crisp_spark=pow(ndh,140.0)*0.40*ndl*glint_fade*max(f2,f3)*(0.55+0.65*gust);
    colour+=vec3(1.0,0.96,0.84)*(broad_spec+crisp_spark);
    // Subtle mid-channel drifting current foam filaments in deeper central water.
    if(has_banks && d_edge>shore_base*1.55 && max(f1,f2)>0.001) {
        float mid_chan=smoothstep(shore_base*1.55,shore_base*2.55,d_edge);
        float foam_n=tactical_hill_vnoise(vec2((water.x+drift_a.x*1.2)/150.0,(water.y+drift_a.y*1.2)/36.0)+vec2(8.7,19.1)).x;
        float foam_streak=smoothstep(0.76,0.95,foam_n)*smoothstep(0.55,0.88,w2.x)*mid_chan*max(f1,f2);
        colour=mix(colour,vec3(0.78,0.85,0.86),foam_streak*0.24);
    }
    if(in_bank_band) {
        // Translucent warm sandy-silt riverbed shallows + submerged cobbles + caustics.
        float shallow=(1.0-smoothstep(0.0,145.0,max(d_water,0.0)))*smoothstep(-8.0,14.0,d_water);
        if(shallow>0.001) {
            vec3 silt_bed=mix(vec3(0.24,0.29,0.19),vec3(0.44,0.40,0.25),clamp(b1*0.55+b2*0.45,0.0,1.0));
            float bed_stone=smoothstep(0.58,0.88,b2*0.45+b3*0.55)*max(f2,f3);
            silt_bed=mix(silt_bed,vec3(0.14,0.20,0.14),bed_stone*0.44);
            silt_bed*=1.0+(b2-0.5)*0.18*f2+(b3-0.5)*0.14*f3;
            if(max(f2,f3)>0.001) {
                float caust_a=1.0-abs(2.0*tactical_hill_vnoise((water+drift_a*0.9)/34.0+vec2(12.1,5.3)).x-1.0);
                float caust_b=1.0-abs(2.0*tactical_hill_vnoise((TACTICAL_ROT1*(water+drift_b*0.9))/28.0+vec2(29.4,17.8)).x-1.0);
                float caustics=pow(clamp(caust_a*caust_b,0.0,1.0),2.4)*max(f2,f3)*shallow;
                silt_bed+=vec3(0.36,0.38,0.22)*caustics;
            }
            colour=mix(colour,mix(silt_bed,sky_refl,clamp(fresnel*0.42,0.05,0.40)),shallow*0.72);
        }
        // Gentle animated shoreline water-lap shimmer & soft bank-overhang shadow.
        float lap_wave=sin(d_water*0.24-ph*2.2+b1*4.5)*0.5+0.5;
        float lap=exp(-pow((d_water-9.0)/max(10.0+spx*0.30,4.2),2.0))*(0.45+0.55*lap_wave)*detail_fade;
        colour=mix(colour,mix(vec3(0.72,0.80,0.78),sky_refl+vec3(0.20),0.48),lap*0.46);
        float bank_shadow=exp(-pow(max(d_water,0.0)/max(16.0+spx*0.35,5.5),2.0))*smoothstep(-3.0,7.0,d_water);
        colour*=1.0-bank_shadow*0.20;
        // Warm sunlit Fulda loam & river-cobble shoreline shelf with damp waterline darkening.
        vec3 cobble=mix(vec3(0.31,0.285,0.205),vec3(0.51,0.470,0.350),clamp(b1*0.46+b2*0.34+b3*0.20,0.0,1.0));
        cobble*=1.0+(b2-0.5)*0.22*f2+(b3-0.5)*0.22*f3;
        float damp=smoothstep(-24.0,-1.0,d_water);
        cobble*=mix(1.0,0.76,damp);
        float water_aa=max(4.5,spx*0.42);
        float water_mask=smoothstep(-water_aa,water_aa,d_water);
        colour=mix(cobble,colour,water_mask);
        // Scattered stray riverbank grass tufts poking through the outer cobble shelf.
        float stray_tuft=smoothstep(0.64,0.88,b1*0.45+b2*0.55)*(1.0-water_mask)*smoothstep(shore_dist,grass_reach,d_edge)*detail_fade;
        bank_meadow=clamp(bank_meadow+stray_tuft*0.55,0.0,1.0);
    }
    return vec4(clamp(colour,vec3(0.04),vec3(0.96)),bank_meadow);
}

