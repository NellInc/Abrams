// Explicit presentation clocks keep both worlds still on pause.
uniform vec4 crushed=vec4(0.0);
uniform vec4 passing=vec4(0.0);
float field_standing(vec2 p){
    float blast=crushed.w*(1.-smoothstep(0.1,max(0.2,crushed.z),distance(p,crushed.xy)));
    float tyres=passing.w*(1.-smoothstep(0.1,max(0.2,passing.z),distance(p,passing.xy)));
    return 1.-0.88*max(blast,tyres);
}
float field_wind(vec2 at, float clock) {
    float gust=sin(clock*1.3+dot(at,vec2(0.09,0.05)))*0.5+0.5;
    return sin(clock*2.1+dot(at,vec2(0.43,0.31)))*(0.5+gust);
}
