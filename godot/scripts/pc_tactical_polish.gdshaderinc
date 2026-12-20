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
        float tier_under=(1.0-smoothstep(-0.88,0.10,tier_phase))*f1*(0.45+0.55*lower);
        // Directional upper-left sun kisses outer bough tips; interior crevices & core deepen.
        float sun_side=clamp(1.18-uv.x*1.12,0.10,1.0);
        float outer_edge=smoothstep(0.14,0.44,abs(uv.x-0.50));
        float inner_core=(1.0-outer_edge)*smoothstep(0.18,0.72,uv.y)*resolved;
        float tip=smoothstep(0.40,0.82,b1*0.52+b2*0.48)*f1*(0.38+0.62*upper)*sun_side*(0.76+0.24*tier_lit);
        float cavity=(1.0-smoothstep(0.12,0.46,b1*0.58+b2*0.42))*f1*(0.52+0.48*lower);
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
        float fissure=(1.0-smoothstep(0.12,0.42,ridge1*0.64+ridge2*0.36))*f1;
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

// Horizon band, rebuilt 2026-12-08. Every layer is a 1D silhouette over the
// azimuth "turn" (0..1, one revolution) with an analytic, footprint-wide edge.
// No 2D lattice is ever thresholded inside the band, so there are no cells to
// see. Ring lattices have an integer cell count, so the wrap at +/-pi is exact.
const vec3 TACTICAL_POLISH_SUN=vec3(-0.58,0.34,0.74);

// Periodic 1D value noise: x value 0..1, y derivative per turn.
vec2 tactical_polish_ring(float turn,float cells,float salt) {
    cells=floor(cells+0.5);
    float u=turn*cells;
    float i=floor(u);
    float f=u-i;
    float a=tactical_polish_hash(vec2(mod(i,cells),salt));
    float b=tactical_polish_hash(vec2(mod(i+1.0,cells),salt));
    return vec2(mix(a,b,f*f*(3.0-2.0*f)),(b-a)*6.0*f*(1.0-f)*cells);
}

// Three-octave ring profile (0..1) and its slope. Octaves narrower than about
// five pixels converge to their mean, so the silhouette never crawls.
vec2 tactical_polish_ridge(float turn,float pixel_turn,float cells,float salt) {
    vec2 r=tactical_polish_ring(turn,cells,salt)*0.55;
    float w=1.0-smoothstep(0.06,0.20,pixel_turn*cells*2.6);
    r+=mix(vec2(0.5,0.0),tactical_polish_ring(turn,cells*2.6+1.0,salt+3.0),w)*0.29;
    w=1.0-smoothstep(0.06,0.20,pixel_turn*cells*6.9);
    r+=mix(vec2(0.5,0.0),tactical_polish_ring(turn,cells*6.9+1.0,salt+7.0),w)*0.16;
    return r;
}

// Pixel coverage below a profile, from its total screen-space derivative.
float tactical_polish_below(float elevation,float line,float slope_turn,vec4 footprint) {
    vec2 grad=footprint.zw-slope_turn*footprint.xy*(1.0/96.0);
    float width=max(abs(grad.x)+abs(grad.y),0.00002)*0.75;
    return 1.0-smoothstep(line-width,line+width,elevation);
}

// One rank of distant crowns on a periodic lattice: broadleaf domes and
// conifer spires around a mean crown line `top`. Returns the crown line, its
// slope per turn, the winning crown's sun response and its per-crown tone.
// Crowns narrower than about three pixels flatten to the mean line.
vec4 tactical_polish_crowns(float turn,float elevation,float top,float slope,float cells,
        float spires,float salt,float pixel_turn,vec3 right,vec3 view) {
    float resolved=smoothstep(2.5,6.0,1.0/max(pixel_turn*cells,0.000001));
    float lumped=smoothstep(2.5,6.0,1.0/max(pixel_turn*cells*3.0,0.000001));
    float u=turn*cells;
    float floor_line=top*0.80;
    vec4 best=vec4(floor_line,slope*0.80,0.0,0.5);
    float best_y=-1.0;float best_s=0.0;float best_spire=0.0;
    for(int j=-1;j<=1;j++) {
        float c=floor(u)+float(j);
        float cm=mod(c,cells);
        float h1=tactical_polish_hash(vec2(cm,salt));
        float h2=tactical_polish_hash(vec2(cm,salt+11.0));
        float h3=tactical_polish_hash(vec2(cm,salt+23.0));
        float spire=step(h3,spires);
        float radius=mix(mix(0.80,1.35,h2),mix(0.42,0.60,h2),spire);
        float s=(u-(c+0.5+(h1-0.5)*0.70))/radius;
        if(abs(s)>=1.0)continue;
        // Each crown rises from the shared canopy floor and meets it again at
        // its edges: elliptical broadleaf domes with two or three irregular
        // sub-lumps, or narrow conifer spires.
        float rise=mix(mix(0.16,0.46,h1*0.6+h3*0.4),mix(0.40,0.66,h2),spire)*resolved;
        float q=sqrt(max(1.0-s*s,0.0));
        float phase=9.42477796*s+h1*6.28318530718;
        float lump=(1.0-spire)*0.16*lumped;
        float profile=mix(q*(1.0+lump*sin(phase)),1.0-abs(s),spire);
        float d_profile=mix(-s/max(q,0.08)*(1.0+lump*sin(phase))+q*lump*9.42477796*cos(phase),-sign(s),spire);
        float line=top*(0.80+rise*profile);
        if(line<=best.x)continue;
        best=vec4(line,slope*(0.80+rise*profile)+top*rise*d_profile*cells/radius,0.0,mix(0.30+h2*0.50,0.18+h1*0.20,spire));
        best_y=(elevation-floor_line)/max(line-floor_line,0.00001);
        best_s=s;best_spire=spire;
    }
    // Implied crown normal in (along-turn, up, toward-eye) terms, lit by the
    // fixed source-world sun. Below the crowns the shared canopy body faces
    // the eye, with a tone that varies only smoothly along the horizon, so
    // neighbouring crowns never meet in a vertical seam.
    float crown_part=smoothstep(0.15,0.75,best_y);
    float t=clamp(best_y*2.0-1.0,-1.0,1.0);
    vec3 dome=best_spire>0.5 ? vec3(best_s*0.72,0.42,0.55) : vec3(best_s,t,sqrt(max(1.0-best_s*best_s-t*t,0.04)));
    vec3 n=mix(vec3(0.0,-0.10,1.0),dome,crown_part);
    vec3 world=normalize(right*n.x+vec3(0.0,0.0,n.y)-view*n.z);
    float sun=max(dot(world,TACTICAL_POLISH_SUN),0.0);
    best.z=mix(0.45,mix(0.45,sun,0.80),resolved);
    best.w=mix(tactical_polish_ring(turn,cells*0.31,salt+5.0).x,best.w,crown_part*resolved);
    return best;
}

// Shared crown colour: per-crown species tone, sun and sky fill, interior
// shade toward the canopy floor, then aerial perspective to the sky behind.
vec3 tactical_polish_canopy_colour(vec4 crown,float depth_in,float haze,vec3 air) {
    vec3 oak=vec3(0.272,0.326,0.160);
    vec3 beech=vec3(0.326,0.348,0.150);
    vec3 spruce=vec3(0.188,0.246,0.172);
    vec3 tone=crown.w<0.40 ? mix(spruce,oak,crown.w/0.40) : mix(oak,beech,(crown.w-0.40)/0.60);
    vec3 col=tone*(0.66+crown.z*0.80);
    col+=vec3(0.020,0.022,0.006)*crown.z*crown.z;
    col*=mix(0.70,1.0,depth_in);
    return mix(col,air,clamp(haze+(1.0-depth_in)*0.10,0.0,0.85));
}

// Broaden the valleys and peaks, then break up the skyline with two finer
// octaves. Keep the analytic slope for edge coverage separate from lighting.
vec2 tactical_hill_profile(float turn,float pixel_turn,float cells,float salt,out float slope) {
    vec2 ridge=tactical_polish_ridge(turn,pixel_turn,cells,salt);
    float t=clamp((ridge.x-0.16)/0.68,0.0,1.0);
    ridge=vec2(t*t*(3.0-2.0*t),ridge.y*6.0*t*(1.0-t)/0.68);
    slope=ridge.y;
    vec2 crest=tactical_polish_ring(turn,cells*17.0,salt+11.0);
    vec2 detail=tactical_polish_ring(turn,cells*39.0,salt+17.0);
    float w=1.0-smoothstep(0.10,0.36,pixel_turn*cells*39.0);
    return ridge*0.88+crest*0.08+mix(vec2(0.5,0.0),detail,w)*0.04;
}

// Independent ridges cross below the sky guard at 0.122. The woodland
// typically reaches 0.04, leaving the blue uplands visible above the trees.
vec3 tactical_polish_horizon_foothills(vec3 sky,vec3 air,float turn,float elevation,vec4 footprint,
        float pixel_turn,vec3 right,vec3 view) {
    if(elevation>=0.122)return sky;
    vec3 sun=TACTICAL_POLISH_SUN;
    // Blue uplands. Offset each lattice so the slopes don't all flatten at north.
    float slope;
    vec2 far=tactical_hill_profile(turn+0.037,pixel_turn,17.0,41.0,slope);
    float far_line=0.042+far.x*0.077;
    float far_cover=tactical_polish_below(elevation,far_line,far.y*0.077,footprint);
    if(far_cover>0.0) {
        float lit=dot(normalize(-view+vec3(0.0,0.0,0.55)-right*slope*0.018),sun)*0.5+0.5;
        vec3 ridge=mix(vec3(0.25,0.36,0.53),vec3(0.43,0.52,0.64),lit);
        ridge=mix(ridge,air,0.34+0.36*smoothstep(0.0,0.052,far_line-elevation));
        sky=mix(sky,ridge,far_cover);
    }
    // Cool wooded folds, with the lower slopes disappearing into valley haze.
    vec2 mid=tactical_hill_profile(turn+0.013,pixel_turn,21.0,73.0,slope);
    float mid_line=0.028+mid.x*0.063;
    float mid_cover=tactical_polish_below(elevation,mid_line,mid.y*0.063,footprint);
    if(mid_cover>0.0) {
        float lit=dot(normalize(-view+vec3(0.0,0.0,0.60)-right*slope*0.016),sun);
        vec3 hill=mix(vec3(0.16,0.26,0.33),vec3(0.32,0.42,0.41),lit*0.5+0.5);
        hill=mix(hill,air,0.27+0.30*smoothstep(0.0,0.036,mid_line-elevation));
        sky=mix(sky,hill,mid_cover);
    }
    // A shorter, greener spur breaks up the gap between distant blue and trees.
    if(elevation<0.074) {
        vec2 spur=tactical_polish_ridge(turn+0.081,pixel_turn,29.0,113.0);
        float line=0.020+spur.x*0.050;
        float cover=tactical_polish_below(elevation,line,spur.y*0.050,footprint);
        float lit=dot(normalize(-view+vec3(0.0,0.0,0.65)-right*spur.y*0.012),sun);
        vec3 wood=mix(vec3(0.14,0.23,0.23),vec3(0.32,0.40,0.27),lit*0.5+0.5);
        wood=mix(wood,air,0.19+0.16*smoothstep(0.0,0.028,line-elevation));
        sky=mix(sky,wood,cover);
    }
    return sky;
}


// Single staggered rank of organically clustered Fulda Gap conifers (zero picket-fence
// uniformity: density tracks a 2pi-periodic woodland grove envelope, with varied heights,
// crown aspect ratios, horizontal mirror flips, grounded stems, and depth-rank aerial mist).
vec3 tactical_polish_horizon_pine_rank(vec3 colour,float angle,float elevation,vec4 footprint,
        sampler2D tree_tex,float count,float phase_shift,float seed_salt,float depth_bias,vec3 air) {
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
        float variant=tactical_polish_hash(vec2(cell,seed_salt+307.0));
        float rank=clamp(depth_bias*0.65+h4*0.35,0.0,1.0);
        float base_mist=smoothstep(0.32,0.88,tree_uv.y)*0.26;
        // Far-tree haze toward this sky's horizon air; retune here for the
        // Tactical conifer atlas (darker and cooler than the legacy image).
        float aerial=mix(0.06,0.34,rank)+base_mist;
        if(tactical_tree_atlas_ready) {
            // The Trees helper mirrors by variant and expects u to increase
            // to screen-right; lane increases with angle, so follow its sign.
            float side=footprint.x<0.0 ? -1.0 : 1.0;
            vec2 far_uv=vec2((x*side)/span+0.5,tree_uv.y);
            vec2 far_dx=vec2(abs(footprint.x)*scale/span,tree_dx.y);
            vec2 far_dy=vec2(footprint.y*scale*side/span,tree_dy.y);
            vec4 far=tactical_tree_far(tree_tex,far_uv,far_dx,far_dy,variant,normalize(vec3(-sin(angle),cos(angle),0.0)));
            float far_alpha=far.a*(1.0-smoothstep(0.118,0.132,elevation))*step(0.005,far_uv.x)*step(far_uv.x,0.995);
            // Distance haze toward a blue-grey air, not the pale horizon air,
            // and no base mist, so the far conifers read as a dark blue-green
            // band below the bright horizon (Trees lane split, 2026-12-09).
            vec3 far_haze=mix(air,vec3(0.42,0.52,0.60),0.5);
            float far_aerial=mix(0.12,0.30,rank);
            colour=mix(colour,mix(far.rgb,far_haze,far_aerial),far_alpha);
            return colour;
        }
        vec4 tree=tactical_tree_texel(tree_tex,tree_uv,tree_dx,tree_dy,variant);
        float alpha=smoothstep(0.38,0.76,tree.a)*(1.0-smoothstep(0.118,0.132,elevation));
        if(alpha>0.001) {
            vec3 base_fol=mix(tree.rgb,vec3(0.31,0.42,0.21),0.36);
            vec3 col=tactical_polish_crown(base_fol,tree_uv,h2,abs(tree_dx)+abs(tree_dy));
            float upper=1.0-smoothstep(0.05,0.78,tree_uv.y);
            float sun_rim=clamp((0.50-tree_uv.x*flip)*2.5,0.0,1.0)*upper;
            float shade_side=clamp((tree_uv.x*flip-0.46)*2.4,0.0,1.0);
            col*=mix(vec3(0.86,0.94,0.87),vec3(1.04,1.06,1.04),rank);
            col=mix(col,col*vec3(1.18,1.14,0.86)+vec3(0.028,0.032,0.008),sun_rim*(0.46-rank*0.18));
            col*=mix(vec3(1.0),vec3(0.80,0.90,1.03),shade_side*0.40);
            col=mix(col,mix(vec3(0.51,0.60,0.55),air,0.35),clamp(aerial,0.0,0.58));
            colour=mix(colour,clamp(col,vec3(0.07),vec3(0.85)),alpha);
        }
    }
    return colour;
}

// Woodland envelope along the horizon (x 0..1, y derivative per turn).
vec2 tactical_polish_woodland(float turn,float low,float high,float salt) {
    vec2 wood=tactical_polish_ring(turn,17.0,salt)*0.62+tactical_polish_ring(turn,43.0,salt+5.0)*0.38;
    // Ease-out: a full-height stand with a short tapering edge, not a mound.
    float raw=(wood.x-low)/(high-low);
    float t=clamp(raw,0.0,1.0);
    return vec2(t*(2.0-t),2.0*(1.0-t)/(high-low)*wood.y*step(0.0,raw)*step(raw,1.0));
}

// One forest rank: woodland envelope times a rolling mass, crowned by domes
// and spires, lit and hazed. Returns the composited colour.
vec3 tactical_polish_forest(vec3 colour,vec3 air,float turn,float elevation,vec4 footprint,float pixel_turn,
        vec3 right,vec3 view,vec2 envelope,float base,float amp,float cells,float spires,float salt,float haze) {
    if(envelope.x<=0.0)return colour;
    vec2 mass=tactical_polish_ridge(turn,pixel_turn,cells/37.0,salt);
    float body=base+mass.x*amp;
    float top=body*envelope.x;
    if(elevation>top*1.70+0.002)return colour;
    float slope=mass.y*amp*envelope.x+body*envelope.y;
    vec4 crown=tactical_polish_crowns(turn,elevation,top,slope,cells,spires,salt+101.0,pixel_turn,right,view);
    float cover=tactical_polish_below(elevation,crown.x,crown.y,footprint);
    if(cover<=0.0)return colour;
    vec3 col=tactical_polish_canopy_colour(crown,clamp(elevation/max(crown.x,0.0001),0.0,1.0),haze,air);
    return mix(colour,col,cover);
}

// Complete Tactical horizon band (strictly inside elevation < 0.14), back to
// front: hazy far crest, forested mid range, distant forest, back pine rank,
// near woodland in two crown rows, front pine rank, field-edge hedgerow and a
// thin ground mist at the source horizon. It is underpaint: original terrain
// and actors still draw over it, and its base stays light and continuous.
vec3 tactical_polish_horizon_vegetation_palette(vec3 colour,vec3 direction,float elevation,vec4 footprint,sampler2D tree_tex,float cobalt) {
    float angle=pc_atan2(direction.x,direction.y);
    float turn=angle*(1.0/6.28318530718)+0.5;
    vec2 around=vec2(sin(angle),cos(angle));
    vec3 right=vec3(around.y,around.x,0.0);
    vec3 view=vec3(around.x,-around.y,0.0);
    float pixel_turn=max(abs(footprint.x)+abs(footprint.y),0.001)/96.0;
    float top_guard=(1.0-smoothstep(0.122,0.138,elevation));
    vec3 air=tactical_sky_finish_palette(colour,view,0.0,cobalt);
    vec3 band=tactical_polish_horizon_foothills(colour,air,turn,elevation,footprint,pixel_turn,right,view);
    band=tactical_polish_forest(band,air,turn,elevation,footprint,pixel_turn,right,view,
        tactical_polish_woodland(turn,0.24,0.40,5.0),0.0160,0.0220,520.0,0.22,17.0,0.26);
    band=tactical_polish_horizon_pine_rank(band,angle,elevation,footprint,tree_tex,112.0,0.41,31.0,0.78,air);
    vec2 near=tactical_polish_woodland(turn,0.17,0.33,29.0);
    // Near woodland in three crown rows of different height, crown size and
    // extent, so stand edges and the canopy body show layered crowns.
    band=tactical_polish_forest(band,air,turn,elevation,footprint,pixel_turn,right,view,near,0.0250,0.0340,262.0,0.14,43.0,0.13);
    band=tactical_polish_forest(band,air,turn,elevation,footprint,pixel_turn,right,view,
        tactical_polish_woodland(turn,0.20,0.36,29.0),0.0175,0.0240,331.0,0.10,47.0,0.10);
    band=tactical_polish_forest(band,air,turn,elevation,footprint,pixel_turn,right,view,
        tactical_polish_woodland(turn,0.23,0.37,31.0),0.0105,0.0150,433.0,0.06,53.0,0.07);
    band=tactical_polish_horizon_pine_rank(band,angle,elevation,footprint,tree_tex,84.0,0.0,173.0,0.22,air);
    band=tactical_polish_forest(band,air,turn,elevation,footprint,pixel_turn,right,view,
        tactical_polish_woodland(turn,0.14,0.22,61.0),0.0060,0.0070,700.0,0.0,67.0,0.07);
    // Thin ground mist where the meadow meets the source horizon.
    // Foot of the band: a shadowed understorey just above the ground line,
    // then a varied green field-edge hedgerow meeting the source horizon and
    // a thin mist, so the woods sit on the meadow instead of on a flat strip.
    vec2 edge_n=tactical_polish_ring(turn,61.0,83.0)*0.6+tactical_polish_ring(turn,157.0,89.0)*0.4;
    float foot=0.0030+0.0030*edge_n.x;
    float pixel_y=max(abs(footprint.z)+abs(footprint.w),0.00002);
    float under=smoothstep(foot*0.6,foot*1.6,elevation)*(1.0-smoothstep(foot*1.6,foot*4.5,elevation));
    band*=1.0-under*0.22;
    float field=1.0-smoothstep(foot-pixel_y,foot+pixel_y,elevation);
    vec2 tone=tactical_polish_ring(turn,241.0,97.0)*0.65+tactical_polish_ring(turn,89.0,101.0)*0.35;
    vec3 meadow_edge=mix(vec3(0.27,0.35,0.18),vec3(0.44,0.48,0.23),smoothstep(0.25,0.75,tone.x));
    band=mix(band,mix(meadow_edge,air,0.18),field*0.90);
    float veil=pow(1.0-smoothstep(0.0,foot*1.3,elevation),2.0);
    band=mix(band,air,veil*0.14);
    return mix(colour,clamp(band,vec3(0.04),vec3(0.96)),top_guard);
}
vec3 tactical_polish_horizon_vegetation(vec3 colour,vec3 direction,float elevation,vec4 footprint,sampler2D tree_tex) {
    return tactical_polish_horizon_vegetation_palette(colour,direction,elevation,footprint,tree_tex,tactical_sky_cobalt);
}

const mat2 TACTICAL_SKY_ROT1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
const mat2 TACTICAL_SKY_ROT2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));

// Broad cumulus density on the cloud layer: a coverage octave that groups
// clouds into fields and clear gaps, then one warped body octave.
float tactical_polish_cumulus_broad(vec2 q,out vec2 warped) {
    float cover=tactical_polish_noise(q*0.23+vec2(3.7,8.1));
    float warp=tactical_polish_noise(TACTICAL_SKY_ROT2*q*0.61+vec2(12.3,4.4));
    warped=q+(vec2(cover,warp)-0.5)*0.35;
    return (cover-0.5)*0.70+(tactical_polish_noise(warped+vec2(1.3,7.9))-0.5)*0.50;
}

// Full density: the broad field plus up to four rotated billow octaves.
// Octaves finer than the footprint converge to their mean and are skipped,
// so distant and near-horizon cloud costs fewer reads; clear sky skips them.
float tactical_polish_cumulus(vec2 q,float footprint,float threshold,out float broad) {
    vec2 x;
    broad=tactical_polish_cumulus_broad(q,x);
    float sum=broad;
    if(sum+0.25<threshold)return sum;
    float amp=0.15;float freq=2.03;
    x=TACTICAL_SKY_ROT1*x*2.03+vec2(5.1,2.3);
    for(int i=0;i<4;i++) {
        float w=(1.0-smoothstep(0.10,0.42,footprint*freq))*(i<3 ? 1.0 : 0.6);
        if(w<=0.0)break;
        sum+=(abs(tactical_polish_noise(x)-0.5)*2.0-0.35)*amp*w;
        x=TACTICAL_SKY_ROT1*x*2.07+vec2(17.3,9.1);
        amp*=0.5;freq*=2.07;
    }
    return sum;
}

// Tactical sky clouds, in world-direction angular space (turning changes the
// view, translation never moves them, no clock). Fair-weather cumulus are a
// slab above a flat base: three samples up through the slab give flat shaded
// bases, domed sunlit tops and perspective that shrinks, flattens and crowds
// them toward the horizon, where they fade into the haze. Billow crests catch
// light and creases shade, from the fine density alone. The angular pixel is
// estimated from the source focal length (at least four screen pixels per
// source pixel), so all detail is band-limited without screen derivatives;
// reflections use the same field. Neutral colours: the final grade warms
// highlights, so cloud mid-tones are kept slightly cool.
vec3 tactical_polish_sky_clouds_palette(vec3 colour,vec3 world_direction,float cobalt) {
    vec3 d=world_direction/max(length(world_direction),0.0001);
    float h=max(d.z,0.0);
    float horizon_fade=smoothstep(0.010,0.070,h);
    if(horizon_fade<=0.0)return colour;
    vec3 cloud_lit;vec3 cloud_shade;float threshold;float scale;
    tactical_cloud_palette(cobalt,cloud_lit,cloud_shade,threshold,scale);
    vec3 sun=normalize(vec3(-0.58,0.34,0.74));
    float mu=dot(d,sun);
    // Clear air around the sun's own direction: a multiplier on the density
    // after it is evaluated, so the shared field (and the ground shadow that
    // mirrors it) is unchanged. Clouds thin along their own contours rather
    // than through a round hole: clear inside ~4 degrees, full cover by 14.
    float sun_clear=smoothstep(2.0,14.0,degrees(acos(clamp(mu,-1.0,1.0))));
    if(sun_clear<=0.0)return colour;
    float pixel=1.0/max(source_focal_pixels*4.0,1.0);
    float lift=h+0.090;
    vec2 q=d.xy/lift*scale;
    float footprint=pixel*scale/(lift*lift)*0.75;
    vec2 outward=d.xy/max(length(d.xy),0.0001);
    float spread=min(0.42*length(q),0.85);
    float distant=1.0-smoothstep(0.02,0.26,h);
    float back=max(mu,0.0);
    float trans=1.0;vec3 acc=vec3(0.0);
    float sunlit=-1.0;
    for(int i=0;i<3;i++) {
        float v=float(i)*0.5;
        vec2 qt=q+outward*spread*v;
        float here;
        float density=tactical_polish_cumulus(qt,footprint*(1.0+v*0.42),threshold,here);
        density*=sun_clear;
        float tau=(density-threshold)/0.17;
        float floor_tau=v*0.9;
        float soft=0.55+v*0.35+footprint*4.0;
        float a=smoothstep(floor_tau,floor_tau+soft,tau)*horizon_fade*(1.0-distant*0.30);
        if(a<=0.0)continue;
        // Sun side, probed once per pixel: the broad density falls away
        // toward the sun on lit flanks.
        if(sunlit<0.0) {
            vec2 unused;
            float toward=tactical_polish_cumulus_broad(qt+normalize(sun.xy)*0.35,unused);
            sunlit=clamp(0.5+(here-toward)*3.2,0.0,1.0);
        }
        float edge=1.0-smoothstep(floor_tau,floor_tau+0.50,tau);
        float inside=clamp(tau-floor_tau,0.0,1.0);
        float rise=clamp(v*0.30+sunlit*0.55+inside*0.30+0.02,0.0,1.0);
        vec3 c=mix(cloud_shade,cloud_lit,rise);
        c=mix(c,vec3(0.80,0.83,0.88),edge*(1.0-v)*0.30);
        // Flat underside slightly darker; billow crests lighter, creases darker.
        c*=1.0-(1.0-v)*(0.06+inside*0.14);
        c*=0.955+0.09*smoothstep(-0.05,0.05,density-here*sun_clear);
        c*=1.0-0.12*back*back*(1.0-edge);
        c+=vec3(0.075,0.075,0.070)*edge*back*back*back;
        c=mix(c,colour,distant*0.65);
        a=min(a,0.97);
        acc+=trans*a*c;trans*=1.0-a;
        if(trans<0.03)break;
    }
    return clamp(acc+trans*colour,vec3(0.0),vec3(1.0));
}
vec3 tactical_polish_sky_clouds(vec3 colour,vec3 lit,vec3 world_direction,float height,vec2 p,float shape,float cloud) {
    return tactical_polish_sky_clouds_palette(colour,world_direction,tactical_sky_cobalt);
}
