shader_type spatial;
render_mode unshaded,cull_disabled;
uniform sampler2D paint : source_color,filter_linear_mipmap_anisotropic,repeat_disable;
uniform float scratch_seed;
varying vec3 local_point;
void vertex() {
    local_point=VERTEX;
}
void fragment() {
    // Derivatives keep both faces of the original thin sheet metal readable.
    vec3 normal=normalize(cross(dFdx(VERTEX),dFdy(VERTEX)));
    if(dot(normal,VIEW)<0.0)normal=-normal;
    vec3 light=normalize(vec3(-0.45,0.82,0.36));
    float diffuse=max(0.0,dot(normal,light));
    float glint=pow(max(0.0,dot(normal,normalize(light+VIEW))),12.0);
    vec3 pigment=texture(paint,UV).rgb;
    if(!OUTPUT_IS_SRGB)pigment=pow(pigment,vec3(1.0/2.2));
    vec3 p=local_point;
    float streak=sin(p.x*0.69+p.y*0.36+scratch_seed)+sin(p.z*1.9-p.y*0.75);
    float grain=sin(p.x*3.1-p.z*2.8)*sin(p.y*2.3+p.x*0.7);
    float soot=smoothstep(0.28,1.85,streak+0.42*grain);
    vec3 colour=pigment*(0.67+0.47*diffuse)*(1.0-0.66*soot);
    colour+=vec3(0.11,0.096,0.079)*(0.45+diffuse)+vec3(0.30,0.25,0.19)*glint;
    ALBEDO=OUTPUT_IS_SRGB ? colour : pow(colour,vec3(2.2));
}
