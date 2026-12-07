// Colour-only finishes shared by source sprites and snapshot-derived puffs.
// All inputs come from existing coverage, source phase and two noise fields.
// No opacity, geometry, clock, texture lookup or simulated light lives here.
vec3 tactical_plume_finish(vec2 q, float coarse, float detail, float density, float filtered, float kind) {
    float dome=sqrt(max(1.0-clamp(dot(q,q),0.0,1.0),0.0));
    // Strong sunlit upper-left billowing shoulders vs cool shadowed Fulda sky undersides.
    float crown=clamp(0.52-q.y*0.44-q.x*0.30,0.0,1.0);
    float billow=coarse*0.65+detail*0.35;
    float fold=(coarse-0.5)*(0.42+0.26*dome);
    float pocket=smoothstep(0.18,0.78,billow);
    float grain=(detail-0.5)*0.19*filtered;
    float light=clamp(0.10+dome*0.26+crown*0.44+fold+grain,0.0,1.0);
    float core=clamp(density,0.0,1.0);
    // Mie forward-scattered sunlit silver-cream cloud rims on thinner billowing edges.
    float rim=pow(1.0-core*0.75,1.8)*smoothstep(0.20,0.82,crown+fold*0.45);
    vec3 shadow_col=vec3(0.22,0.285,0.365);
    vec3 mid_col=vec3(0.64,0.67,0.655);
    vec3 lit_col=vec3(0.955,0.945,0.89);
    vec3 colour=mix(shadow_col,mid_col,smoothstep(0.05,0.52,light));
    colour=mix(colour,lit_col,smoothstep(0.42,0.92,light));
    colour*=mix(0.84,1.06,pocket);
    colour*=1.0-core*(0.16+0.18*(1.0-crown));
    colour=mix(colour,vec3(0.98,0.965,0.905),rim*0.54);
    if(kind>0.5 && kind<1.5) {
        // Dense dark-oil diesel plumes with warm sunlit ochre-ash crests & soot hollows.
        colour=mix(vec3(0.052,0.062,0.084),vec3(0.56,0.535,0.475),light);
        colour*=1.0-core*(0.19+0.18*(1.0-crown));
        colour+=vec3(0.078,0.042,0.012)*(billow-0.40)*core;
        colour=mix(colour,vec3(0.68,0.645,0.57),rim*0.44);
    }
    return clamp(colour,vec3(0.04),vec3(0.96));
}

vec3 tactical_hot_finish(vec2 q, float coarse, float detail, float filtered, float motor) {
    float radius=clamp(length(q),0.0,1.0);
    float turb=(coarse-0.5)*0.28+(detail-0.5)*0.16*filtered;
    float warmth=clamp(1.0-radius+turb*(1.0-radius*0.58),0.0,1.0);
    float heat=warmth>0.0 ? pow(warmth,mix(1.32,1.95,clamp(motor,0.0,1.0))) : 0.0;
    // True blackbody flame spectrum: charred crimson rim -> molten orange -> white-hot plasma.
    vec3 colour=mix(vec3(0.20,0.04,0.018),vec3(0.98,0.30,0.03),smoothstep(0.0,0.34,heat));
    colour=mix(colour,vec3(1.0,0.74,0.16),smoothstep(0.22,0.64,heat));
    colour=mix(colour,vec3(1.0,0.99,0.88),smoothstep(0.58,0.93,heat));
    float pockets=smoothstep(0.54,0.88,detail)*smoothstep(0.32,0.82,heat)*filtered;
    colour=mix(colour,vec3(1.0,0.94,0.62),pockets*0.28);
    colour*=0.90+coarse*0.12+(detail-0.5)*0.08*filtered*heat;
    return clamp(colour,vec3(0.0),vec3(1.0));
}

// Only registered impact donors 0 and 1 call this. The original bitmap owns
// phase selection and duration; there is no independent explosion timeline.
vec3 tactical_impact_phase(vec3 colour,vec2 q,float phase) {
    float radius=length(q);
    float core=1.0-smoothstep(0.08,0.58,radius);
    float mid=smoothstep(0.18,0.68,radius)*(1.0-smoothstep(0.58,0.98,radius));
    float shoulder=smoothstep(0.38,0.96,radius);
    // Replace flat comic-red outer splat with incandescent orange-gold fire curling into hot soot.
    float red_splat=smoothstep(0.18,0.52,colour.r-colour.g)*smoothstep(0.10,0.45,colour.r-colour.b);
    vec3 pyro=mix(vec3(0.16,0.11,0.09),vec3(0.96,0.34,0.04),1.0-smoothstep(0.35,0.92,radius));
    pyro=mix(pyro,vec3(1.0,0.74,0.18),mid*0.65);
    vec3 sculpted=mix(colour,pyro,red_splat*0.76);
    vec3 flash=mix(sculpted,vec3(1.0,0.98,0.86),core*0.44);
    vec3 cooling=sculpted*vec3(0.98,0.82,0.66);
    cooling=mix(cooling,vec3(0.16,0.155,0.15),shoulder*0.52);
    return clamp(mix(flash,cooling,clamp(phase,0.0,1.0)),vec3(0.0),vec3(1.0));
}
