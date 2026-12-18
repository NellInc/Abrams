shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
#include "res://scripts/pc_shader_math.gdshaderinc"
#include "res://scripts/vehicle_breakup.gdshaderinc"

uniform int ground_type=0;
uniform float age=0.0;
uniform float variation=0.0;

void fragment() {
    vec2 p=UV*2.0-1.0;
    float r=length(p);
    float coarse=efx_fbm4(p*7.5+variation);
    float grain=efx_qnoise(p*74.0+variation);
    float d=length(p*vec2(1.14,0.92))+0.21*(coarse-0.5)+0.052*(grain-0.5);
    float ash=(1.0-smoothstep(0.15,0.42,d))*(0.83-0.33*coarse+0.12*grain);
    vec3 base=ground_type==1 ? vec3(.065,.069,.076) : ground_type==2 ? vec3(.103,.064,.035) : vec3(.047,.033,.027);
    if(ground_type==3)base=mix(base,vec3(.54,.61,.65),smoothstep(.12,.38,d));
    float churn=(1.-smoothstep(.31,.57,d))*(.23+.27*grain)*smoothstep(.16,.32,d);
    vec4 layer=vec4(base*(.68+.75*grain),max(ash,churn));
    if(age<1.5) {
        float front=0.12+0.74*(1.0-exp(-3.1*age));
        float ring=1.0-smoothstep(0.014,0.21,abs(r-front+0.16*(coarse-0.5)));
        float dust=ring*coarse*(1.0-smoothstep(0.23,1.42,age));
        layer=over(vec4(vec3(0.72,0.57,0.39),dust),layer);
        float pulse=0.76*exp(-age*5.0)+0.18*exp(-abs(age-0.24)*16.0);
        float light=pulse*(1.0-smoothstep(0.10,1.0,r));
        layer=over(vec4(mix(vec3(1.0,0.37,0.055),vec3(1.0,0.88,0.43),pulse),light),layer);
    }
    ALBEDO=OUTPUT_IS_SRGB ? layer.rgb : pow(layer.rgb,vec3(2.2));
    ALPHA=layer.a*(1.0-smoothstep(0.90,1.0,r));
}
