shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, depth_test_disabled, fog_disabled;
uniform vec4 heat=vec4(0.);
uniform float evening=0.;
uniform float mist=0.;
uniform sampler2D opaque_air : hint_screen_texture,filter_linear,repeat_disable;
varying vec3 column;
void vertex(){
    POSITION=vec4(VERTEX.xy,1.,1.);
    vec4 clip=PROJECTION_MATRIX*VIEW_MATRIX*vec4(heat.xyz,1.);
    column=clip.w>0.3 && heat.w>0.0 ? vec3(clip.xy/clip.w*0.5+0.5,min(0.33,PROJECTION_MATRIX[1][1]*1.1/clip.w)) : vec3(0.);
}
void fragment(){
    vec2 uv=SCREEN_UV;
    float blend=0.;
    if(column.z>0.){
        vec2 d=(uv-column.xy)/column.z;
        d.x*=VIEWPORT_SIZE.x/VIEWPORT_SIZE.y;
        blend=0.36*(1.-smoothstep(0.1,1.,length(d)));
    }
    float wave=sin(uv.y*198.+heat.w*9.)+0.7*sin(uv.y*316.-heat.w*7.+uv.x*47.);
    vec3 air=texture(opaque_air,uv+vec2(0.003*wave,0.)).rgb;
    float horizon=1.-smoothstep(0.,0.34,abs(uv.y-0.5));
    float fog=mist*horizon*horizon;
    vec3 wash=mix(vec3(0.77,0.775,0.76),vec3(1.,0.60,0.35),evening);
    float weight=fog+evening*0.27;
    ALPHA=weight+(1.-weight)*blend;
    ALBEDO=(mix(air,vec3(0.),weight)*blend+wash*fog+vec3(0.11,0.085,0.17)*evening*0.27)/max(ALPHA,0.0001);
}
