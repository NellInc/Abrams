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
    // Exact orthonormal 3-4-5 rotations break up any axis-aligned lattice across octaves.
    mat2 rot1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
    mat2 rot2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
    mat2 rot3=mat2(vec2(-0.352,0.936),vec2(-0.936,-0.352));
    // Two-scale organic domain warp for natural geological flow.
    vec2 w0=vec2(tactical_hill_vnoise(sp/540.0+vec2(4.7,11.3)).x,
                 tactical_hill_vnoise(sp/540.0+vec2(19.1,3.4)).x)-0.5;
    vec2 w1=vec2(tactical_hill_vnoise((rot1*sp)/220.0+vec2(7.2,14.8)).x,
                 tactical_hill_vnoise((rot1*sp)/220.0+vec2(23.5,6.1)).x)-0.5;
    vec2 sw=sp+w0*135.0*f0+w1*36.0*f1;
    vec2 sw1=rot1*sw;
    vec2 sw2=rot2*sw;
    vec2 sw3=rot3*sw;
    float n0=tactical_hill_vnoise(sw/720.0+vec2(1.2,5.8)).x;
    float n1=tactical_hill_vnoise(sw1/310.0+vec2(8.3,2.9)).x;
    float n2=tactical_hill_vnoise(sw2/135.0+vec2(15.6,9.4)).x;
    float n3=tactical_hill_vnoise(sw3/58.0+vec2(27.1,14.2)).x;
    float n4=tactical_hill_vnoise(sw1/24.0+vec2(41.7,23.5)).x;
    float n5=tactical_hill_vnoise(sw2/10.0+vec2(63.2,37.8)).x;
    // Sharp ridged rock crags (faceted limestone/shale ledges & dark fracture crevices).
    float r0=1.0-abs(2.0*n0-1.0);
    float r1=1.0-abs(2.0*n1-1.0);
    float r2=1.0-abs(2.0*n2-1.0);
    float r3=1.0-abs(2.0*n3-1.0);
    float r4=1.0-abs(2.0*n4-1.0);
    float ridge=(r0*r0*0.22*f0+r1*r1*0.30*f1+r2*r2*0.28*f2+r3*r3*0.14*f3+r4*r4*0.06*f4);
    // Crisp horizontal sedimentary micro-bedding ledges (compressed along Z).
    float bed1=tactical_hill_vnoise(vec2(sw.x/380.0,sw.y/68.0)+vec2(3.1,7.4)).x;
    float bed2=tactical_hill_vnoise(vec2(sw.x/165.0,sw.y/28.0)+vec2(12.4,5.2)).x;
    float micro_bed=(bed1-0.5)*0.26*f1+(bed2-0.5)*0.24*f2;
    // Organic meandering rainwater erosion rills & rock fissures (gently warped along Z).
    vec2 rill_p=vec2(sw.x+sin(sw.y/170.0+n0*3.2)*26.0,sw.y);
    float crack1=tactical_hill_vnoise(vec2(rill_p.x/115.0,rill_p.y/460.0)+vec2(6.8,19.2)).x;
    float crack2=tactical_hill_vnoise(vec2(rill_p.x/52.0,rill_p.y/210.0)+vec2(22.1,9.7)).x;
    float crack=smoothstep(0.64,0.94,1.0-abs(2.0*crack1-1.0))*0.20*steep*f1+smoothstep(0.66,0.95,1.0-abs(2.0*crack2-1.0))*0.16*steep*f2;
    // Crisp high-frequency rock-scree & mineral speckle down to 10u/px.
    float grit=(n2-0.5)*0.26*f2+(n3-0.5)*0.24*f3+(n4-0.5)*0.20*f4+(n5-0.5)*0.16*f5;
    // Layer craggy stone outcrops, deep fracture seams, micro-bedding, and fine grit.
    vec3 crag_stone=mix(vec3(0.34,0.325,0.28),vec3(0.58,0.55,0.47),clamp(n1*0.42+n2*0.38+n3*0.20,0.0,1.0));
    float crag_mask=smoothstep(0.28,0.68,ridge)*(0.28+0.44*steep);
    earth=mix(earth,crag_stone,crag_mask);
    float crevice_in=mix(1.0,r1*0.46+r2*0.54,max(f1,f2));
    float crevice=smoothstep(0.32,0.08,crevice_in)*(0.25+0.22*steep);
    earth*=1.0-crevice-crack;
    earth*=1.0+micro_bed*(0.68+0.68*steep)+grit;
    // Crisp clumped olive-green shrub & dry grass tufts breaking up smooth scrub edges.
    float tuft=smoothstep(0.46,0.78,n1*0.36+n2*0.42+n3*0.22)*max(f1,f2);
    float veg_w=clamp(gentle*0.56+foot*(0.52-0.14*steep),0.0,0.66)*(1.0-crag_mask*0.75);
    vec3 tuft_col=mix(vec3(0.18,0.240,0.115),vec3(0.32,0.375,0.175),clamp(n2*0.65+n3*0.35,0.0,1.0));
    earth=mix(earth,tuft_col,tuft*veg_w);
    return clamp(earth,vec3(0.08),vec3(0.72));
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
    mat2 rot1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
    mat2 rot2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
    mat2 rot3=mat2(vec2(-0.352,0.936),vec2(-0.936,-0.352));
    vec2 w0=vec2(tactical_hill_vnoise(sp/540.0+vec2(4.7,11.3)).x,
                 tactical_hill_vnoise(sp/540.0+vec2(19.1,3.4)).x)-0.5;
    vec2 w1=vec2(tactical_hill_vnoise((rot1*sp)/220.0+vec2(7.2,14.8)).x,
                 tactical_hill_vnoise((rot1*sp)/220.0+vec2(23.5,6.1)).x)-0.5;
    vec2 sw=sp+w0*135.0*f0+w1*36.0*f1;
    vec3 g0=tactical_hill_vnoise(sw/720.0+vec2(1.2,5.8));
    vec3 g1=tactical_hill_vnoise((rot1*sw)/310.0+vec2(8.3,2.9));
    vec3 g2=tactical_hill_vnoise((rot2*sw)/135.0+vec2(15.6,9.4));
    vec3 g3=tactical_hill_vnoise((rot3*sw)/58.0+vec2(27.1,14.2));
    // Chain-rule pull-back of rotated octave gradients (g.yz * R == transpose(R) * g.yz).
    vec2 dr0=g0.yz*(-sign(2.0*g0.x-1.0))*0.26*f0;
    vec2 dr1=(g1.yz*rot1)*(-sign(2.0*g1.x-1.0))*0.36*f1;
    vec2 dr2=(g2.yz*rot2)*(-sign(2.0*g2.x-1.0))*0.40*f2;
    vec2 dr3=(g3.yz*rot3)*(-sign(2.0*g3.x-1.0))*0.28*f3;
    // Horizontal sedimentary strata shelf relief + meandering downslope erosion gullies.
    vec3 gb1=tactical_hill_vnoise(vec2(sw.x/380.0,sw.y/68.0)+vec2(3.1,7.4));
    vec3 gb2=tactical_hill_vnoise(vec2(sw.x/165.0,sw.y/28.0)+vec2(12.4,5.2));
    vec2 rill_p=vec2(sw.x+sin(sw.y/170.0+g0.x*3.2)*26.0,sw.y);
    vec3 gc1=tactical_hill_vnoise(vec2(rill_p.x/115.0,rill_p.y/460.0)+vec2(6.8,19.2));
    vec2 d_bed=(vec2(gb1.y*0.04,gb1.z*0.32)*f1+vec2(gb2.y*0.04,gb2.z*0.28)*f2)*(0.55+0.45*steep);
    vec2 d_rill=vec2(gc1.y*0.24,gc1.z*0.03)*steep*f1;
    vec2 grad=(dr0+dr1+dr2+dr3)*(0.64+0.36*steep)+d_bed+d_rill;
    vec3 perturb=t_u*grad.x+t_v*grad.y;
    perturb-=face*dot(face,perturb);
    float plen=length(perturb);
    if(plen>0.54)perturb*=0.54/plen;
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
    float roughness=clamp(0.82-(gain-1.0)*1.6,0.58,0.96);
    float power=mix(8.0,20.0,1.0-roughness);
    float blur=eye_pixel*power*0.5;
    float grazing_term=1.0-clamp(abs(dot(normal,eye)),0.0,1.0);
    float grazing=grazing_term*grazing_term*grazing_term;
    float range=distance/8000.0;
    float ndoth=max(dot(normal,normalize(half_vector)),0.0);
    float light=ndoth>0.0 ? pow(ndoth,power) : 0.0;
    light*=max(dot(normal,sun),0.0)*(0.35+0.65*grazing);
    light*=0.018/((1.0+blur*blur)*(1.0+range*range));
    return base+vec3(0.89,0.87,0.79)*light;
}

// 5-octave orthonormal weathered asphalt aggregate, hairline tar cracks, subtle
// twin wheel-track wear lanes, and gravelly shoulder verges (Tactical-only).
vec3 tactical_road_highres(vec3 base,vec2 ground,vec2 edges,vec2 footprint,float distance,float eye_pixel) {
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
    if(f0+f1+f2+f3+f4+lat_fade<0.0001)return base;
    mat2 rot1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
    mat2 rot2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
    mat2 rot3=mat2(vec2(-0.352,0.936),vec2(-0.936,-0.352));
    vec2 g1=rot1*ground;
    vec2 g2=rot2*ground;
    vec2 g3=rot3*ground;
    float n0=tactical_hill_vnoise(ground/320.0+vec2(3.4,7.1)).x;
    float n1=tactical_hill_vnoise(g1/140.0+vec2(11.2,5.8)).x;
    float n2=tactical_hill_vnoise(g2/58.0+vec2(19.7,13.4)).x;
    float n3=tactical_hill_vnoise(g3/24.0+vec2(31.5,21.9)).x;
    float n4=tactical_hill_vnoise(g1/9.0+vec2(47.3,29.1)).x;
    // Weathered tarmac patches + crushed aggregate grit down to 9u/px.
    float patch_mod=(n0-0.5)*0.15*f0+(n1-0.5)*0.13*f1;
    float aggregate=(n2-0.5)*0.16*f2+(n3-0.5)*0.15*f3+(n4-0.5)*0.14*f4;
    // Subtle dark tar-sealed hairline cracks in worn rural tarmac.
    float r2=1.0-abs(2.0*n2-1.0);
    float r3=1.0-abs(2.0*n3-1.0);
    float crack=smoothstep(0.86,0.985,r2)*0.14*f2+smoothstep(0.88,0.99,r3)*0.11*f3;
    vec3 col=base*(1.0+patch_mod+aggregate-crack);
    // Subtle warm-grey stone vs darker bitumen tint separation.
    col=mix(col,col*vec3(1.03,1.015,0.97),smoothstep(0.45,0.82,n1)*0.45*f1);
    if(has_edges && lat_fade>0.0001) {
        float u=clamp(edges.x/width,0.0,1.0);
        float u_w=u+(n0-0.5)*0.032*f0;
        float t_left=exp(-pow((u_w-0.27)/0.105,2.0));
        float t_right=exp(-pow((u_w-0.73)/0.105,2.0));
        float tracks=clamp(t_left+t_right,0.0,1.0)*lat_fade;
        float crown=exp(-pow((u_w-0.50)/0.115,2.0))*lat_fade;
        // Twin darker armoured/truck wheel ruts + faint dusty central crown strip.
        col*=1.0-tracks*(0.11+0.03*(n1-0.5)*f1)+crown*0.055;
        col=mix(col,col*vec3(1.045,1.025,0.96),crown*0.40);
        // Organic dusty gravel/earth verge inside the outer road edges.
        float band=min(width*0.155,76.0);
        float d_edge=min(edges.x,edges.y);
        float edge_warp=1.0+(n1-0.5)*0.55*f1+(n2-0.5)*0.30*f2;
        float shoulder=(1.0-smoothstep(band*0.18,band*edge_warp,d_edge))*lat_fade;
        vec3 gravel=mix(vec3(0.35,0.34,0.265),vec3(0.46,0.44,0.345),clamp(n2*0.6+n3*0.4,0.0,1.0));
        gravel*=1.0+(n3-0.5)*0.20*f3+(n4-0.5)*0.16*f4;
        col=mix(col,gravel,shoulder*0.68);
    }
    return clamp(col,vec3(0.06),vec3(0.78));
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
    if(f0+f1+f2+f3+f4<0.0001)return base;
    mat2 rot1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
    mat2 rot2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
    mat2 rot3=mat2(vec2(-0.352,0.936),vec2(-0.936,-0.352));
    vec2 w0=vec2(tactical_hill_vnoise(ground/460.0+vec2(2.3,9.7)).x,
                 tactical_hill_vnoise(ground/460.0+vec2(17.4,4.2)).x)-0.5;
    vec2 gw=ground+w0*95.0*f0;
    float n0=tactical_hill_vnoise(gw/680.0+vec2(5.1,1.9)).x;
    float n1=tactical_hill_vnoise((rot1*gw)/290.0+vec2(12.8,6.3)).x;
    float n2=tactical_hill_vnoise((rot2*gw)/125.0+vec2(24.1,15.7)).x;
    float n3=tactical_hill_vnoise((rot3*gw)/52.0+vec2(39.4,27.2)).x;
    float n4=tactical_hill_vnoise((rot1*gw)/20.0+vec2(55.6,38.9)).x;
    // Broad pasture damp-hollow green vs sunlit golden-ochre dry meadow patches.
    float pasture=clamp(n0*0.56+n1*0.44,0.0,1.0);
    float dry=smoothstep(0.48,0.82,pasture)*max(f0,f1);
    float lush=smoothstep(0.50,0.18,pasture)*max(f0,f1);
    vec3 col=base;
    float slope_boost=hill_slope ? 1.32 : 1.0;
    col=mix(col,col*vec3(1.11,1.045,0.83),dry*0.52*slope_boost);
    col=mix(col,col*vec3(0.85,0.955,0.82),lush*0.48*slope_boost);
    // Crisp mid-scale turf clumps & shadowed soil/thatch pockets between tufts.
    float r2=1.0-abs(2.0*n2-1.0);
    float r3=1.0-abs(2.0*n3-1.0);
    float clump=(r2*r2-0.35)*0.16*f2+(r3*r3-0.35)*0.15*f3;
    float micro=(n2-0.5)*0.14*f2+(n3-0.5)*0.15*f3+(n4-0.5)*0.14*f4;
    float thatch=smoothstep(0.30,0.08,mix(1.0,n2*0.55+n3*0.45,max(f2,f3)))*(hill_slope ? 0.16 : 0.12);
    col*=1.0+(clump+micro)*slope_boost-thatch;
    return clamp(col,vec3(0.06),vec3(0.78));
}

// Restrained outdoor weathering & ground-contact AO tint for Tactical buildings,
// hangars, and farmhouses (walls <=20.4, corrugated/flat roofs <=20.45, pitched >20.45).
vec3 tactical_structure_weathering_tint(vec2 source,vec2 footprint,float kind,float distance,float eye_pixel) {
    float px=max(distance*max(eye_pixel,0.0004),0.5);
    float spx=max(px,min(max(footprint.x,footprint.y),px*3.5)*0.45);
    float far_fade=1.0/(1.0+pow(max(distance,0.0)/20000.0,2.0));
    float f0=tactical_hill_oct_fade(spx,160.0,far_fade);
    float f1=tactical_hill_oct_fade(spx,64.0,far_fade);
    float f2=tactical_hill_oct_fade(spx,24.0,far_fade);
    if(f0+f1+f2<0.0001 && far_fade<0.001)return vec3(1.0);
    mat2 rot1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
    float n0=tactical_hill_vnoise(source/160.0+vec2(4.2,8.7)).x;
    float n1=tactical_hill_vnoise((rot1*source)/64.0+vec2(14.3,5.1)).x;
    float n2=tactical_hill_vnoise(source/24.0+vec2(29.1,17.4)).x;
    vec3 tint=vec3(1.0);
    if(kind<=20.4) {
        // Deep ground-contact AO + soil-splash zone where walls meet the meadow (source.y near 0).
        float splash_h=46.0*(0.80+0.40*n0);
        float base_ao=(1.0-smoothstep(0.0,splash_h,max(source.y,0.0)))*far_fade;
        float tight_ao=(1.0-smoothstep(0.0,14.0,max(source.y,0.0)))*far_fade;
        tint*=1.0-base_ao*0.14-tight_ao*0.14;
        // Subtle warm earth/mud splash tint near base contact line.
        tint=mix(tint,tint*vec3(0.95,0.94,0.84),base_ao*0.55);
        // Subtle vertical corrugated-panel/rain-runoff streaks along siding & plaster walls.
        float rib_fade=tactical_hill_oct_fade(max(footprint.x,px),14.0,far_fade);
        float rib=sin(source.x*(6.2831853/14.0))*0.042*rib_fade;
        float streak_n=tactical_hill_vnoise(vec2(source.x/26.0,source.y/150.0)+vec2(6.5,2.3)).x;
        float streak=smoothstep(0.54,0.88,streak_n)*0.095*f1;
        float micro=(n1-0.5)*0.09*f1+(n2-0.5)*0.08*f2;
        tint*=1.0+rib-streak+micro;
    } else if(kind<=20.45) {
        // Corrugated / flat industrial roofs (hangars, sheds): crisp rib shading + oxidized patina.
        float rib_fade=tactical_hill_oct_fade(max(footprint.x,px),16.0,far_fade);
        float rib=sin(source.x*(6.2831853/16.0))*0.055*rib_fade;
        float patina=(n0-0.5)*0.12*f0+(n1-0.5)*0.11*f1+(n2-0.5)*0.08*f2;
        float stain=smoothstep(0.56,0.88,n0*0.55+n1*0.45)*0.09*max(f0,f1);
        tint*=1.0+rib+patina-stain;
        tint=mix(tint,tint*vec3(1.03,0.995,0.94),stain*1.2);
    } else {
        // Pitched tiled roofs (farm, village): subtle aged moss/soot patina + per-course variation.
        float patina=(n0-0.5)*0.11*f0+(n1-0.5)*0.10*f1+(n2-0.5)*0.07*f2;
        float moss=smoothstep(0.58,0.88,n0*0.5+n1*0.5)*0.10*max(f0,f1);
        tint*=1.0+patina-moss*0.55;
        tint=mix(tint,tint*vec3(0.92,0.99,0.88),moss*0.75);
    }
    return clamp(tint,vec3(0.62),vec3(1.16));
}

