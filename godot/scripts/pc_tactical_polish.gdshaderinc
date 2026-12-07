// Tactical variant only. Existing filtered atlas gain supplies material colour
// separation; never introduce a second grain field, seam, wear mask or sample.
// Family order is the incumbent realism_response order. Matte minerals get
// warmer pores, timber warmer fibres, rubber a quiet neutral response. Painted
// steel remains almost chromatically neutral and keeps its authored livery.
vec3 tactical_polish_colour_response(float family) {
    if(family>0.5 && family<1.5)return vec3(0.004,0.002,-0.003);
    if(family>1.5 && family<2.5)return vec3(0.016,0.003,-0.012);
    if(family>2.5 && family<3.5)return vec3(0.019,0.005,-0.014);
    if(family>3.5 && family<4.5)return vec3(0.022,0.003,-0.017);
    if(family>4.5 && family<5.5)return vec3(0.006,0.002,-0.005);
    if(family>5.5 && family<6.5)return vec3(-0.004,0.001,0.004);
    if(family>6.5 && family<7.5)return vec3(0.009,0.002,-0.007);
    return vec3(0.0);
}

// Caller admission must include Tactical, modern active, observed daylight,
// environment/surface variation, ready atlas, detail > 1, sampled/usable UVs
// and the existing source-model tags (excluding crew, courtyard and glass).
// Keep every fallback byte-for-byte at the input value. Reject degenerate
// UV charts; all derivatives are those captured before owner discard.
vec3 tactical_polish_finish_colour(vec3 base,vec3 face,float family,float gain,
        vec2 uv_dx,vec2 uv_dy,vec3 point_dx,vec3 point_dy,float distance,
        float eye_pixel,bool admitted) {
    if(!admitted || family<=0.5 || family>=7.5 || gain==1.0)return base;
    if(!(dot(face,face)>=0.00000001) || !(gain>=0.82 && gain<=1.18))return base;
    float uv_area=uv_dx.x*uv_dy.y-uv_dx.y*uv_dy.x;
    float uv_scale=length(uv_dx)*length(uv_dy);
    float point_area=dot(point_dx,cross(point_dy,face));
    float point_scale=length(point_dx)*length(point_dy)*length(face);
    if(!(uv_scale>=0.00000001 && point_scale>=0.00000001))return base;
    if(abs(uv_area)<uv_scale*0.0001 || abs(point_area)<point_scale*0.0001)return base;
    if(!(distance>=0.0 && eye_pixel>=0.0))return base;
    // The sampled gain already converges toward one as its detail resolves to
    // the atlas mean. This additional broad tail is continuous and never
    // resurrects hidden high-frequency detail or changes its mip selection.
    float range=max(distance,0.0)/12000.0;
    float angular=max(eye_pixel,0.0)*12.0;
    float resolved=1.0/(1.0+range*range+angular*angular);
    float grain=clamp((gain-1.0)/0.18,-1.0,1.0)*resolved;
    vec3 tint=vec3(1.0)+tactical_polish_colour_response(family)*grain;
    return base*(OUTPUT_IS_SRGB ? tint : pow(tint,vec3(2.2)));
}

// Sin-free quintic noise for Nyquist-filtered canopy, bark, treeline, and sky detail.
float tactical_polish_hash(vec2 p) {
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}
float tactical_polish_noise(vec2 p) {
    vec2 i=floor(p);
    vec2 f=fract(p);
    vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);
    float a=tactical_polish_hash(i);
    float b=tactical_polish_hash(i+vec2(1.0,0.0));
    float c=tactical_polish_hash(i+vec2(0.0,1.0));
    float d=tactical_polish_hash(i+vec2(1.0,1.0));
    return mix(mix(a,b,u.x),mix(c,d,u.x),u.y);
}

// One source-stable sculptural conifer canopy palette for nearby authored pine
// sprites and distant woodland. Central European forest species individuality
// (blue spruce, Norway spruce, Scots pine, warm olive conifer), multi-scale
// Nyquist-filtered bough depth, sunlit upper-left needle sprays, and shaded pockets.
vec3 tactical_polish_crown(vec3 colour,vec2 uv,float seed,vec2 footprint) {
    if(!(seed>=0.0 && seed<=1.0) || !(dot(footprint,footprint)>=0.0))return colour;
    float fp=max(footprint.x,footprint.y);
    float resolved=1.0/(1.0+dot(footprint,footprint)*36.0);
    float f1=(1.0-smoothstep(0.18,0.68,fp*20.0))*resolved;
    float f2=(1.0-smoothstep(0.18,0.68,fp*46.0))*resolved;
    float lower=smoothstep(0.46,0.805,uv.y)*resolved;
    // Natural European conifer stand variation keyed deterministically from seed.
    vec3 species_tint=seed<0.28 ? mix(vec3(0.84,0.96,1.02),vec3(0.93,1.04,0.94),seed/0.28)
        : seed<0.62 ? mix(vec3(0.93,1.04,0.94),vec3(1.06,1.03,0.86),(seed-0.28)/0.34)
        : mix(vec3(1.06,1.03,0.86),vec3(1.13,1.05,0.82),(seed-0.62)/0.38);
    vec3 col=colour*mix(vec3(1.0),species_tint,resolved*0.88);
    // Broad 3D conical cross-lighting: warm sunlit left/upper crown vs cool shaded right/lower core.
    float upper=1.0-smoothstep(0.05,0.79,uv.y);
    float cone_sun=clamp((0.52-uv.x)*2.4+upper*0.32,-1.0,1.0)*resolved;
    col*=mix(vec3(0.84,0.91,0.97),vec3(1.15,1.11,0.92),cone_sun*0.5+0.5);
    if(f1+f2>0.0001) {
        vec2 p=uv+vec2(seed*7.3,seed*3.9);
        float b1=tactical_polish_noise(p*vec2(20.0,26.0));
        float b2=tactical_polish_noise(p*vec2(46.0,62.0)+vec2(5.1,11.4));
        // Warped horizontal pine bough-whorl tiers: sunlit upper branch sprays cast
        // cool spruce-indigo self-shadows onto the shaded tier directly beneath.
        float tier_phase=sin(uv.y*34.0+(b1-0.5)*3.4+seed*6.28318);
        float tier_lit=smoothstep(-0.15,0.85,tier_phase)*f1;
        float tier_under=smoothstep(0.10,-0.88,tier_phase)*f1*(0.45+0.55*lower);
        // Directional upper-left sun kisses outer bough tips; interior crevices & core deepen.
        float sun_side=clamp(1.18-uv.x*1.12,0.10,1.0);
        float outer_edge=smoothstep(0.14,0.44,abs(uv.x-0.50));
        float inner_core=(1.0-outer_edge)*smoothstep(0.18,0.72,uv.y)*resolved;
        float tip=smoothstep(0.40,0.82,b1*0.52+b2*0.48)*f1*(0.38+0.62*upper)*sun_side*(0.76+0.24*tier_lit);
        float cavity=smoothstep(0.46,0.12,b1*0.58+b2*0.42)*f1*(0.52+0.48*lower);
        float needles=(b2-0.5)*0.25*f2;
        // Backlit translucent golden-olive outer pine needles on sunward left flank.
        float rim_frond=outer_edge*clamp((0.52-uv.x)*2.8,0.0,1.0)*(0.45+0.55*upper)*f1;
        col=mix(col,col*vec3(1.26,1.27,0.88)+vec3(0.038,0.048,0.012),tip*0.70);
        col+=vec3(0.042,0.050,0.014)*rim_frond*(0.50+0.50*b2);
        col*=1.0-cavity*0.38-tier_under*0.22-inner_core*0.14+needles;
        // Soft cool-spruce interior & underside bough shadow for deep 3D conifer volume.
        col=mix(col,col*vec3(0.75,0.88,0.98),clamp(cavity*0.46+tier_under*0.36+inner_core*0.28,0.0,0.72));
    }
    return clamp(col+vec3(0.003,0.005,0.001)*lower,vec3(0.04),vec3(0.88));
}

// Furrowed vertical conifer pine-bark grain, shaded canopy-overhang collar
// beneath the lowest boughs, and earthy root-flare contact AO at the meadow line.
// Trunk spans only ~0.08 in UV.x, so furrow frequencies are scaled to that narrow
// strip and strictly Nyquist-filtered by footprint.x so distant stems stay smooth.
vec3 tactical_polish_collar(vec3 bark,vec2 uv,vec2 footprint) {
    float resolved=1.0/(1.0+dot(footprint,footprint)*64.0);
    float f1=(1.0-smoothstep(0.18,0.68,max(footprint.x*165.0,footprint.y*34.0)))*resolved;
    float f2=(1.0-smoothstep(0.18,0.68,max(footprint.x*320.0,footprint.y*76.0)))*resolved;
    vec3 col=bark;
    // Cylindrical cross-lighting across the narrow trunk (sun left, cool shadow right).
    float cyl_sun=clamp((0.50-uv.x)*14.0,-1.0,1.0)*resolved;
    col*=mix(vec3(0.76,0.80,0.86),vec3(1.16,1.10,0.98),cyl_sun*0.5+0.5);
    if(f1+f2>0.0001) {
        // Deep vertical furrowed pine-bark plates + dark scaly inter-plate fissures.
        float warp=tactical_polish_noise(vec2(uv.x*70.0,uv.y*16.0)+vec2(3.2,7.1))-0.5;
        float ridge1=tactical_polish_noise(vec2((uv.x+warp*0.008)*165.0,uv.y*34.0)+vec2(1.7,4.3));
        float ridge2=tactical_polish_noise(vec2((uv.x+warp*0.005)*320.0,uv.y*76.0)+vec2(9.4,2.8));
        float fissure=smoothstep(0.42,0.12,ridge1*0.64+ridge2*0.36)*f1;
        float plate=smoothstep(0.48,0.84,ridge1*0.56+ridge2*0.44)*f1;
        // Warm weathered sun-baked red-cedar bark plates on left vs silvery-green forest lichen on shaded flank.
        float lichen=smoothstep(0.68,0.90,ridge2*0.6+ridge1*0.4)*clamp((uv.x-0.46)*16.0,0.0,1.0)*f1;
        vec3 plate_col=mix(col*vec3(1.26,1.06,0.85),col*vec3(1.06,1.09,1.02),ridge2*0.45);
        col=mix(col,plate_col,plate*0.66);
        col=mix(col,vec3(0.46,0.52,0.44),lichen*0.36);
        col*=1.0-fissure*0.54+(ridge2-0.5)*0.24*f2;
    }
    // Natural bough overhang shadow under the lowest pine tier (smooths the 0.805 seam).
    float overhang=(1.0-smoothstep(0.805,0.900,uv.y))*resolved;
    col*=1.0-overhang*0.42;
    // Grounding root-flare soil shadow + organic scalloped Fulda meadow grass collar
    // planting the trunk naturally into the turf instead of a flat geometric cut.
    float root_ao=smoothstep(0.895,0.995,uv.y)*resolved;
    col*=1.0-root_ao*0.36;
    float blade_n=tactical_polish_noise(vec2(uv.x*220.0,uv.y*28.0)+vec2(4.7,11.2));
    float tuft_top=0.946+0.026*(blade_n-0.5)+0.016*abs(uv.x-0.50)*10.0;
    float grass_collar=smoothstep(tuft_top-0.014,tuft_top+0.016,uv.y)*resolved;
    vec3 meadow_nest=mix(vec3(0.24,0.31,0.13),vec3(0.42,0.47,0.19),blade_n*0.65+clamp((0.52-uv.x)*8.0,0.0,1.0)*0.35);
    col=mix(col,meadow_nest,grass_collar*0.78);
    return clamp(col,vec3(0.04),vec3(0.75));
}
vec3 tactical_polish_road_edge(vec3 base,vec2 edges,vec2 dx,vec2 dy,float distance) {
    float width=edges.x+edges.y;
    if(!(edges.x>=0.0 && edges.y>=0.0 && width>=8.0 && distance>=0.0))return base;
    float footprint=max(length(dx),length(dy));
    float band=min(width*0.085,64.0);
    float resolved=1.0/(1.0+pow(footprint/max(band,1.0),2.0)+pow(distance/18000.0,2.0));
    float edge=1.0-smoothstep(0.0,band+footprint,min(edges.x,edges.y));
    // Dry shoulder tone remains strictly on the original road-owned face.
    return base*mix(vec3(1.0),vec3(1.038,1.026,1.012),edge*resolved);
}

// Three-tier layered distant misty Rhon / Fulda Gap mountain ridges rising behind
// the horizon treeline with analytic 3D directional ridge-slope sunlight & shadow
// (strictly inside elevation < 0.122 so upper sky remains completely untouched).
float tactical_polish_ridge_h(float angle,float freq,vec2 off,float amp) {
    vec2 a=vec2(sin(angle),cos(angle));
    return tactical_polish_noise(a*freq+off)*amp
        +tactical_polish_noise(a*(freq*2.35)+off*1.7+vec2(7.3,4.1))*(amp*0.42)
        +tactical_polish_noise(a*(freq*5.10)+off*2.3+vec2(15.2,9.8))*(amp*0.16);
}
vec3 tactical_polish_horizon_foothills(vec3 sky,vec3 direction,float elevation,float pixel_y) {
    if(elevation>=0.122)return sky;
    float angle=atan(direction.x,direction.y);
    float eps=0.018;
    float top_guard=smoothstep(0.122,0.104,elevation);
    // Tier 1 (farthest): high pale-blue alpine Rhon crest peeking softly through horizon haze.
    float h_peak=0.056+tactical_polish_ridge_h(angle,2.4,vec2(5.1,18.3),0.036);
    float h_peak_l=0.056+tactical_polish_ridge_h(angle-eps,2.4,vec2(5.1,18.3),0.036);
    float peak_slope=clamp((h_peak-h_peak_l)*34.0,-1.0,1.0);
    float peak_mask=(1.0-smoothstep(h_peak-pixel_y*1.5,h_peak+pixel_y*1.5,elevation))*top_guard;
    float peak_top=clamp(elevation/max(h_peak,0.001),0.0,1.0);
    // Tier 2 (mid-distant): rolling cerulean-slate Fulda ridge with clear sunlit vs shaded flanks.
    float h_far=0.040+tactical_polish_ridge_h(angle,3.2,vec2(11.4,6.8),0.032);
    float h_far_l=0.040+tactical_polish_ridge_h(angle-eps,3.2,vec2(11.4,6.8),0.032);
    float far_slope=clamp((h_far-h_far_l)*38.0,-1.0,1.0);
    float far_mask=(1.0-smoothstep(h_far-pixel_y*1.3,h_far+pixel_y*1.3,elevation))*top_guard;
    float far_top=clamp(elevation/max(h_far,0.001),0.0,1.0);
    // Tier 3 (nearest foothills): misty pine-wooded slopes directly behind the hedgerow.
    float h_mid=0.025+tactical_polish_ridge_h(angle,4.6,vec2(31.7,19.4),0.026);
    float h_mid_l=0.025+tactical_polish_ridge_h(angle-eps,4.6,vec2(31.7,19.4),0.026);
    float mid_slope=clamp((h_mid-h_mid_l)*42.0,-1.0,1.0);
    float mid_mask=(1.0-smoothstep(h_mid-pixel_y*1.1,h_mid+pixel_y*1.1,elevation))*top_guard;
    float mid_top=clamp(elevation/max(h_mid,0.001),0.0,1.0);
    // Directional sunlight along the shared Fulda sun azimuth.
    vec3 world=vec3(direction.x,-direction.y,direction.z);
    float sun_az=clamp(dot(normalize(world),normalize(vec3(-0.58,0.34,0.74)))*0.5+0.5,0.0,1.0);
    // Valley mist gently pools near the base of each successive ridge while distant
    // Rhon foothill slopes carry subtle dark-spruce forest vs sunlit meadow patchwork.
    vec3 mist=mix(sky,vec3(0.76,0.82,0.83),0.36);
    vec3 peak_col=mix(vec3(0.62,0.72,0.81),vec3(0.79,0.81,0.78),clamp(0.44+peak_slope*0.46+sun_az*0.22,0.0,1.0));
    peak_col=mix(peak_col,mist,0.40+(1.0-peak_top)*0.30);
    vec3 far_col=mix(vec3(0.52,0.63,0.74),vec3(0.73,0.76,0.70),clamp(0.44+far_slope*0.52+sun_az*0.24,0.0,1.0));
    far_col=mix(far_col,mist,0.25+(1.0-far_top)*0.32);
    float fh_patch=tactical_polish_noise(vec2(sin(angle)*18.0+cos(angle)*11.0,elevation*140.0)+vec2(9.4,4.2));
    vec3 mid_forest=mix(vec3(0.36,0.49,0.52),vec3(0.54,0.63,0.48),clamp(0.44+mid_slope*0.55+sun_az*0.22,0.0,1.0));
    vec3 mid_meadow=mix(vec3(0.46,0.56,0.52),vec3(0.66,0.70,0.54),clamp(0.46+mid_slope*0.52+sun_az*0.22,0.0,1.0));
    vec3 mid_col=mix(mid_forest,mid_meadow,smoothstep(0.38,0.74,fh_patch)*0.65);
    mid_col=mix(mid_col,mist,0.15+(1.0-mid_top)*0.32);
    vec3 res=mix(sky,peak_col,peak_mask*0.80);
    res=mix(res,far_col,far_mask*0.90);
    res=mix(res,mid_col,mid_mask*0.94);
    return res;
}

// Single staggered rank of organically clustered Fulda Gap conifers (zero picket-fence
// uniformity: density tracks a 2pi-periodic woodland grove envelope, with varied heights,
// crown aspect ratios, horizontal mirror flips, grounded stems, and depth-rank aerial mist).
vec3 tactical_polish_horizon_pine_rank(vec3 colour,float angle,float elevation,vec4 footprint,
        sampler2D tree_tex,float count,float phase_shift,float seed_salt,float depth_bias) {
    if(elevation>=0.132)return colour;
    float scale=count/96.0;
    float lane_r=angle*(count/6.28318530718)+phase_shift;
    float cell=mod(floor(lane_r),count);
    float angle_c=(cell+0.5-phase_shift)*(6.28318530718/count);
    vec2 ac=vec2(sin(angle_c),cos(angle_c));
    float grove_c=smoothstep(0.28,0.74,tactical_polish_noise(ac*3.6+vec2(4.2,11.7))*0.64
                                      +tactical_polish_noise(ac*8.8+vec2(19.3,6.4))*0.36);
    float presence=tactical_polish_hash(vec2(cell,seed_salt+17.0));
    // Dense overlapping pine copses inside woodland groves; open clearings stay serene.
    if(presence<mix(0.92,0.16,grove_c))return colour;
    float h1=tactical_polish_hash(vec2(cell,seed_salt+43.0));
    float h2=tactical_polish_hash(vec2(cell,seed_salt+89.0));
    float h3=tactical_polish_hash(vec2(cell,seed_salt+137.0));
    float h4=tactical_polish_hash(vec2(cell,seed_salt+193.0));
    float h5=tactical_polish_hash(vec2(cell,seed_salt+251.0));
    float center=mix(0.22,0.78,h1);
    float x=fract(lane_r)-center;
    float span=mix(0.60,0.96,h2);
    float crown_h=min(mix(0.034,0.088,h3)*mix(0.76,1.14,grove_c)*mix(1.06,0.88,depth_bias),0.106);
    float stem_h=mix(0.012,0.022,h4)*mix(1.0,0.78,depth_bias);
    float pixel_x=max((abs(footprint.x)+abs(footprint.y))*scale,0.001);
    float half_stem=max(0.021,pixel_x*0.55);
    float stem=(1.0-smoothstep(half_stem-pixel_x*0.35,half_stem+pixel_x*0.35,abs(x)));
    stem*=1.0-smoothstep(stem_h+crown_h*0.28,stem_h+crown_h*0.32,elevation);
    vec3 bark=mix(vec3(0.33,0.25,0.16),vec3(0.49,0.38,0.24),smoothstep(-half_stem,half_stem,-x));
    bark=mix(bark,vec3(0.49,0.55,0.48),mix(0.06,0.34,depth_bias));
    colour=mix(colour,bark,stem);
    float flip=h5>0.5 ? -1.0 : 1.0;
    vec2 tree_uv=vec2((x*flip)/span+0.5,0.805-(elevation-stem_h)/crown_h*0.80);
    if(tree_uv.x>0.005 && tree_uv.x<0.995 && tree_uv.y>0.005 && tree_uv.y<0.805) {
        vec2 tree_dx=vec2((footprint.x*scale*flip)/span,-footprint.z*0.80/crown_h);
        vec2 tree_dy=vec2((footprint.y*scale*flip)/span,-footprint.w*0.80/crown_h);
        vec4 tree=textureGrad(tree_tex,tree_uv,tree_dx,tree_dy);
        float alpha=smoothstep(0.38,0.76,tree.a)*smoothstep(0.132,0.118,elevation);
        if(alpha>0.001) {
            vec3 base_fol=mix(tree.rgb,vec3(0.31,0.42,0.21),0.36);
            vec3 col=tactical_polish_crown(base_fol,tree_uv,h2,abs(tree_dx)+abs(tree_dy));
            float upper=1.0-smoothstep(0.05,0.78,tree_uv.y);
            float sun_rim=clamp((0.50-tree_uv.x*flip)*2.5,0.0,1.0)*upper;
            float shade_side=clamp((tree_uv.x*flip-0.46)*2.4,0.0,1.0);
            float rank=clamp(depth_bias*0.65+h4*0.35,0.0,1.0);
            col*=mix(vec3(0.86,0.94,0.87),vec3(1.04,1.06,1.04),rank);
            col=mix(col,col*vec3(1.18,1.14,0.86)+vec3(0.028,0.032,0.008),sun_rim*(0.46-rank*0.18));
            col*=mix(vec3(1.0),vec3(0.80,0.90,1.03),shade_side*0.40);
            float base_mist=smoothstep(0.32,0.88,tree_uv.y)*0.26;
            float aerial=mix(0.06,0.34,rank)+base_mist;
            col=mix(col,vec3(0.51,0.60,0.55),clamp(aerial,0.0,0.58));
            colour=mix(colour,clamp(col,vec3(0.07),vec3(0.85)),alpha);
        }
    }
    return colour;
}

// Complete organic Fulda Gap woodland horizon (strictly inside elevation < 0.14):
// 3-tier Rhon mountains, 2-rank rolling oak/beech/birch woodland, 2-rank staggered
// clustered spruce/pine copses with open valley clearings, and soft morning valley
// mist dissolving the elevation==0 seam seamlessly into the distant meadow plain.
vec3 tactical_polish_horizon_vegetation(vec3 colour,vec3 direction,float elevation,vec4 footprint,sampler2D tree_tex) {
    float angle=atan(direction.x,direction.y);
    vec2 around=vec2(sin(angle),cos(angle));
    float lane=angle*(96.0/6.28318530718);
    float pixel_y=max(abs(footprint.z)+abs(footprint.w),0.00015);
    float pixel_x=max(abs(footprint.x)+abs(footprint.y),0.001);
    float top_guard=smoothstep(0.138,0.122,elevation);
    // 1. Three-tier misty Rhon mountain ridges behind the woodland.
    colour=tactical_polish_horizon_foothills(colour,direction,elevation,pixel_y);
    float grove=smoothstep(0.28,0.74,tactical_polish_noise(around*3.6+vec2(4.2,11.7))*0.64
                                    +tactical_polish_noise(around*8.8+vec2(19.3,6.4))*0.36);
    // 2. Distant hazy back-rank deciduous/spruce woodland ridge.
    float far_bank=tactical_polish_noise(around*7.5+vec2(29.1,13.4));
    float far_crown=tactical_polish_noise(around*42.0+vec2(7.3,18.9));
    float far_h=(0.017+far_bank*0.025+far_crown*0.009)*smoothstep(0.14,0.42,far_bank+grove*0.20);
    float far_mask=(1.0-smoothstep(far_h-pixel_y*1.2,far_h+pixel_y*1.2,elevation))*smoothstep(0.0005,0.0025,far_h)*top_guard;
    if(far_mask>0.001) {
        float ft=clamp(elevation/max(far_h,0.001),0.0,1.0);
        vec3 far_col=mix(vec3(0.32,0.43,0.34),vec3(0.46,0.55,0.42),ft);
        float fc=tactical_polish_noise(vec2(lane*5.2,elevation*75.0)+vec2(11.4,3.8));
        far_col*=0.90+fc*0.20;
        far_col=mix(far_col,vec3(0.54,0.63,0.58),0.26+(1.0-ft)*0.16);
        colour=mix(colour,far_col,far_mask);
    }
    // 3. Back-rank clustered horizon conifers peeking above the woodland ridge.
    colour=tactical_polish_horizon_pine_rank(colour,angle,elevation,footprint,tree_tex,112.0,0.41,31.0,0.78);
    // 4. Near rolling Central European oak, golden-beech, and silver-birch woodland.
    float bank=tactical_polish_noise(around*11.5+vec2(17.0,29.0));
    float dome=tactical_polish_noise(around*54.0+vec2(5.2,9.7));
    float leaf_d=1.0-smoothstep(0.25,0.80,pixel_x*(6.28318530718/96.0)*155.0);
    float leaves=mix(0.5,tactical_polish_noise(around*155.0+vec2(8.1,14.3)),leaf_d);
    float near_h=(0.012+bank*0.027+dome*0.011+leaves*0.006)*smoothstep(0.16,0.40,bank+grove*0.14);
    float near_mask=(1.0-smoothstep(near_h-pixel_y,near_h+pixel_y,elevation))*smoothstep(0.0005,0.002,near_h)*top_guard;
    if(near_mask>0.001) {
        float top=clamp(elevation/max(near_h,0.001),0.0,1.0);
        float f1=1.0-smoothstep(0.22,0.72,max(pixel_x*6.5,pixel_y*85.0));
        float f2=1.0-smoothstep(0.22,0.72,max(pixel_x*15.5,pixel_y*220.0));
        float f3=1.0-smoothstep(0.22,0.72,max(pixel_x*31.0,pixel_y*440.0));
        float c1=tactical_polish_noise(vec2(lane*6.5,elevation*85.0)+vec2(4.1,9.3));
        float c2=f2>0.001 ? tactical_polish_noise(vec2(lane*15.5+c1*0.35,elevation*220.0)+vec2(13.7,2.8)) : 0.5;
        float c3=f3>0.001 ? tactical_polish_noise(vec2(lane*31.0,elevation*440.0)+vec2(27.4,18.1)) : 0.5;
        float species=tactical_polish_noise(around*14.0+vec2(1.7,5.3));
        vec3 hedge_col=mix(vec3(0.24,0.34,0.19),vec3(0.45,0.55,0.29),top);
        hedge_col*=mix(vec3(0.85,0.95,0.96),vec3(1.12,1.06,0.85),species*f1);
        float beech=smoothstep(0.66,0.90,tactical_polish_noise(vec2(lane*2.4,elevation*32.0)+vec2(19.2,7.5)))*f1*top;
        float birch=smoothstep(0.76,0.94,tactical_polish_noise(vec2(lane*4.2,elevation*55.0)+vec2(41.8,13.2)))*max(f1,f2)*top;
        float sunlit=smoothstep(0.42,0.80,c1*0.52+c2*0.48)*(0.38+0.62*top)*max(f1,f2);
        float pocket=smoothstep(0.40,0.12,c1*0.48+c2*0.52)*(1.0-top*0.45)*max(f1,f2);
        hedge_col=mix(hedge_col,vec3(0.56,0.55,0.28),beech*0.42);
        hedge_col=mix(hedge_col,vec3(0.54,0.63,0.42),birch*0.32);
        hedge_col=mix(hedge_col,vec3(0.52,0.61,0.32),sunlit*0.50);
        hedge_col*=1.0-pocket*0.38+(c2-0.5)*0.16*f2+(c3-0.5)*0.14*f3;
        hedge_col=mix(hedge_col,vec3(0.54,0.62,0.55),0.10+top*0.08);
        colour=mix(colour,clamp(hedge_col,vec3(0.10),vec3(0.82)),near_mask);
    }
    // 5. Foreground staggered spruce/pine groves anchored naturally inside the woodland.
    colour=tactical_polish_horizon_pine_rank(colour,angle,elevation,footprint,tree_tex,84.0,0.0,173.0,0.22);
    // 6. Crisp morning Fulda valley-mist feather right at the elevation==0 horizon seam
    // so distant woodland grows cleanly out of the misty plain without an airbrushed band.
    float mist_h=0.0048+0.0022*tactical_polish_noise(around*9.0+vec2(11.3,23.7));
    float veil=pow(1.0-smoothstep(0.0,mist_h,elevation),1.80);
    vec3 plain_mist=vec3(0.540,0.598,0.495);
    colour=mix(colour,plain_mist,veil*0.86);
    return clamp(colour,vec3(0.06),vec3(0.96));
}

const mat2 TACTICAL_SKY_ROT1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
const mat2 TACTICAL_SKY_ROT2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));

// Adds 3rd and 4th wispy high-altitude cloud detail octaves, directional
// sunlit-crest / cool-belly self-shadowing, and delicate cirrus feathering.
vec3 tactical_polish_sky_clouds(vec3 colour,vec3 lit,vec3 world_direction,float height,vec2 p,float shape,float cloud) {
    float h_fade=smoothstep(0.040,0.19,height);
    if(h_fade<0.001)return mix(colour,lit,cloud*0.40);
    float c3=tactical_polish_noise((TACTICAL_SKY_ROT1*p)*4.6+vec2(11.4,6.2));
    float c4=tactical_polish_noise((TACTICAL_SKY_ROT2*p)*9.6+vec2(23.1,14.8));
    float c5=tactical_polish_noise((TACTICAL_SKY_ROT1*p)*18.5+vec2(37.4,29.1));
    // Feather cumulus edges with fine 5-octave wind-drawn billow detail.
    float wisp_shape=shape+(c3-0.5)*0.165+(c4-0.5)*0.085+(c5-0.5)*0.042;
    float wisp_cloud=smoothstep(0.542,0.718,wisp_shape)*h_fade;
    float sunward=max(dot(normalize(world_direction),normalize(vec3(-0.58,0.34,0.74))),0.0);
    // Directional light-marching offset approximates sunlit billow tops vs cool cloud bases.
    vec2 sun_off=vec2(-0.14,0.09);
    float c3_sun=tactical_polish_noise((TACTICAL_SKY_ROT1*(p+sun_off))*4.6+vec2(11.4,6.2));
    float billow_light=clamp(0.5+(c3-c3_sun)*1.72+(c4-0.5)*0.34+(c5-0.5)*0.16,0.0,1.0);
    float dense_belly=smoothstep(0.60,0.84,wisp_shape)*(1.0-billow_light*0.68);
    float rim=smoothstep(0.520,0.645,wisp_shape)*(1.0-smoothstep(0.655,0.79,wisp_shape));
    vec3 crest_col=lit*(1.01+billow_light*0.12+c4*0.038+c5*0.020)+vec3(0.084,0.078,0.056)*rim*(0.48+0.52*sunward);
    // Warm golden-white forward-scatter & sunward silver-lining bloom on backlit cumulus fringes.
    crest_col+=vec3(0.080,0.072,0.052)*rim*pow(sunward,2.0);
    vec3 belly_col=lit*vec3(0.75,0.825,0.935);
    vec3 wisp_lit=mix(crest_col,belly_col,dense_belly*0.60);
    vec3 sky=mix(colour,clamp(wisp_lit,vec3(0.0),vec3(1.0)),wisp_cloud*0.56);
    // Delicate sheared high-altitude cirrus veil well above the horizon.
    vec2 cp=vec2(p.x*2.4+p.y*0.85,p.y*5.8)+(vec2(c3,c4)-0.5)*0.70;
    float streak=tactical_polish_noise(cp)*0.64+tactical_polish_noise(cp*2.15+vec2(5.2,9.1))*0.36;
    float cirrus=smoothstep(0.58,0.83,streak)*smoothstep(0.08,0.32,height)*(1.0-wisp_cloud*0.65);
    vec3 cirrus_col=mix(vec3(0.85,0.89,0.92),vec3(0.97,0.955,0.89),sunward);
    return mix(sky,cirrus_col,cirrus*0.21);
}
