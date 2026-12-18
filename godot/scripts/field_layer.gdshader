shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_never,fog_disabled;
#include "res://scripts/pc_shader_math.gdshaderinc"
#include "res://scripts/vehicle_breakup.gdshaderinc"
void fragment(){
    vec2 q=UV*2.0-1.0;
    float a=COLOR.a;
    vec3 rgb=COLOR.rgb;
    if(UV2.x>1.5){
        float edge=abs(q.x)+0.27*efx_qnoise(q*9.0);
        a*=1.0-smoothstep(0.65,1.04,edge);
        rgb*=0.76+0.38*smoothstep(0.0,0.45,abs(sin(q.y*6.28+abs(q.x))));
    }else if(UV2.x>0.5){
        float f=efx_fbm4(q*2.3+UV2.y);
        a*=max(0.0,1.0-dot(q,q))*(0.2+f)*(1.0-smoothstep(0.56,1.0,length(q)+0.43*(f-0.45)));
        rgb*=0.80+0.38*f;
    }
    ALBEDO=OUTPUT_IS_SRGB ? rgb : pow(rgb,vec3(2.2));
    ALPHA=a;
}
