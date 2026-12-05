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

// One source-stable canopy palette for the nearby authored sprite and distant
// woodland. Broad tint only, with supplied pre-discard derivative filtering.
vec3 tactical_polish_crown(vec3 colour,vec2 uv,float seed,vec2 footprint) {
    if(!(seed>=0.0 && seed<=1.0) || !(dot(footprint,footprint)>=0.0))return colour;
    float resolved=1.0/(1.0+dot(footprint,footprint)*36.0);
    float shade=(seed-0.5)*resolved;
    float lower=smoothstep(0.48,0.805,uv.y)*resolved;
    return colour*(vec3(1.0)+vec3(0.045,0.018,-0.028)*shade)+vec3(0.003,0.005,0.001)*lower;
}
vec3 tactical_polish_collar(vec3 bark,vec2 uv,vec2 footprint) {
    float resolved=1.0/(1.0+dot(footprint,footprint)*64.0);
    // A broad lift of the existing upper stem, no extra trunk or canopy area.
    float collar=(1.0-smoothstep(0.805,0.88,uv.y))*resolved;
    return bark+vec3(0.008,0.010,0.006)*collar;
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

// Sin-free quintic noise for Nyquist-filtered distant treeline crown detail.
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

// Multi-scale sunlit canopy crown clusters, shaded foliage pockets, and conifer/
// broadleaf species tint along the distant horizon treeline (colour-only).
// 1 rad azimuth == 96/(2*pi) ~= 15.28 lanes, so frequencies are matched to
// slightly upright crown domes instead of horizontal streaks.
vec3 tactical_polish_horizon_hedge(vec3 colour,float lane,float elevation,float top,float pixel_x,float pixel_y) {
    float f1=1.0-smoothstep(0.22,0.72,max(pixel_x*6.5,pixel_y*85.0));
    float f2=1.0-smoothstep(0.22,0.72,max(pixel_x*15.5,pixel_y*220.0));
    float f3=1.0-smoothstep(0.22,0.72,max(pixel_x*31.0,pixel_y*440.0));
    if(f1+f2+f3<0.0001)return colour;
    float c1=tactical_polish_noise(vec2(lane*6.5,elevation*85.0)+vec2(4.1,9.3));
    float c2=tactical_polish_noise(vec2(lane*15.5+c1*0.35,elevation*220.0)+vec2(13.7,2.8));
    float c3=tactical_polish_noise(vec2(lane*31.0,elevation*440.0)+vec2(27.4,18.1));
    float species=tactical_polish_noise(vec2(lane*0.75,1.7));
    // Crown domes catch directional upper-left sun; shadowed crevices sit between crowns.
    float sunlit=smoothstep(0.42,0.80,c1*0.52+c2*0.48)*(0.38+0.62*top)*max(f1,f2);
    float pocket=smoothstep(0.40,0.12,c1*0.48+c2*0.52)*(1.0-top*0.42)*max(f1,f2);
    float leaf_grain=(c2-0.5)*0.18*f2+(c3-0.5)*0.16*f3;
    vec3 res=colour;
    // Pine vs warm deciduous olive stand variation along the treeline.
    res*=mix(vec3(0.89,0.97,0.94),vec3(1.08,1.03,0.89),species*f1);
    res=mix(res,vec3(0.47,0.57,0.31),sunlit*0.46);
    res*=1.0-pocket*0.38+leaf_grain;
    // Subtle atmospheric blend near the crown crest so it sits naturally at the horizon.
    res=mix(res,vec3(0.55,0.63,0.55),0.04+top*0.05);
    return clamp(res,vec3(0.08),vec3(0.80));
}

// Adds 3rd and 4th wispy high-altitude cloud detail octaves + delicate cirrus
// feathering onto the existing coherent Tactical sky (zero horizon aliasing).
vec3 tactical_polish_sky_clouds(vec3 colour,vec3 lit,vec3 world_direction,float height,vec2 p,float shape,float cloud) {
    float h_fade=smoothstep(0.045,0.20,height);
    if(h_fade<0.001)return mix(colour,lit,cloud*0.40);
    mat2 rot1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
    mat2 rot2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
    float c3=tactical_polish_noise((rot1*p)*4.6+vec2(11.4,6.2));
    float c4=tactical_polish_noise((rot2*p)*9.6+vec2(23.1,14.8));
    // Feather cumulus edges with fine wind-drawn billow detail.
    float wisp_shape=shape+(c3-0.5)*0.15+(c4-0.5)*0.075;
    float wisp_cloud=smoothstep(0.555,0.725,wisp_shape)*h_fade;
    float sunward=max(dot(normalize(world_direction),normalize(vec3(-0.58,0.34,0.74))),0.0);
    // Warm sunlit silver-cream cloud tops vs cool soft shaded undersides.
    float rim=smoothstep(0.54,0.66,wisp_shape)*(1.0-smoothstep(0.67,0.80,wisp_shape));
    vec3 wisp_lit=lit*(0.965+c3*0.065+c4*0.035);
    wisp_lit+=vec3(0.038,0.036,0.028)*rim*(0.45+0.55*sunward);
    vec3 sky=mix(colour,clamp(wisp_lit,vec3(0.0),vec3(1.0)),wisp_cloud*0.44);
    // Delicate sheared high-altitude cirrus veil well above the horizon.
    vec2 cp=vec2(p.x*2.4+p.y*0.85,p.y*5.8)+(vec2(c3,c4)-0.5)*0.65;
    float streak=tactical_polish_noise(cp)*0.65+tactical_polish_noise(cp*2.15+vec2(5.2,9.1))*0.35;
    float cirrus=smoothstep(0.60,0.84,streak)*smoothstep(0.09,0.34,height)*(1.0-wisp_cloud*0.65);
    vec3 cirrus_col=mix(vec3(0.84,0.88,0.90),vec3(0.95,0.94,0.88),sunward);
    return mix(sky,cirrus_col,cirrus*0.18);
}
