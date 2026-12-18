shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
#include "res://scripts/pc_shader_math.gdshaderinc"
#include "res://scripts/vehicle_breakup.gdshaderinc"

uniform float age=0.0;
uniform float variation=0.0;
uniform bool quiet=false;
uniform bool airborne=false;
uniform bool trail=false;
uniform float drift=0.0;
uniform bool landing=false;
uniform bool vent=false;

void vertex() {
    VERTEX*=length(MODEL_MATRIX[0].xyz);
    MODELVIEW_MATRIX=VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0],INV_VIEW_MATRIX[1],INV_VIEW_MATRIX[2],MODEL_MATRIX[3]);
    // Project the near face of the initial fireball in front of the mesh.
    // Scale along the same view rays to keep its footprint fixed.
    if(airborne && !trail && age<0.33) {
        float push=0.62*length(MODEL_MATRIX[0].xyz)*630.0*(1.0-smoothstep(0.06,0.33,age));
        float ratio=max(0.12,1.0-push/max(0.01,-MODELVIEW_MATRIX[3].z));
        MODELVIEW_MATRIX[3].xyz*=ratio;
        VERTEX*=ratio;
    }
    if(!quiet && !airborne && !landing && !vent && age<0.42) {
        float push=7.4*(1.0-smoothstep(0.14,0.42,age));
        float f=max(0.08,1.0-push/max(0.01,-MODELVIEW_MATRIX[3].z));
        MODELVIEW_MATRIX[3].xyz*=f;
        VERTEX*=f;
    }
}

void fragment() {
    vec2 q=UV*2.0-1.0;
    vec2 down=vec2(0.0,1.0);
    float pixel=max(length(dFdx(q)),length(dFdy(q)));
    float t=quiet ? max(0.8,age) : age;
    vec4 layer=vec4(0.0);
    if (vent) {
        float h=-q.y;
        float wind=sin(variation*21.0+t*0.8)*h*0.16;
        float twist=efx_fbm4(vec2(q.x*5.0+variation*13.0,h*4.0-t*3.1));
        float x=q.x-wind+(twist-0.5)*(0.14+0.35*h);
        float fold=efx_fbm4(vec2(x*9.0,h*6.0-t*5.4));
        float heat=1.0-smoothstep(32.0,266.0,t);
        float field=0.9*heat+fold*0.62+twist*0.38-abs(x)*3.9-max(0.0,h)*1.52;
        float fuel=smoothstep(-0.18,-0.02,h)*(1.0-smoothstep(0.59,0.94,h));
        vec3 gold=mix(vec3(0.83,0.09,0.008),vec3(1.0,0.58,0.045),smoothstep(0.23,0.85,field));
        gold=mix(gold,vec3(1.0,0.96,0.64),smoothstep(0.88,1.36,field));
        float smoke=(1.0-smoothstep(0.09,0.35,abs(x)+0.22*(fold-0.5)))*smoothstep(0.21,0.62,h);
        layer=over(vec4(gold,smoothstep(0.19,0.44,field)*heat),vec4(vec3(0.065+0.18*twist),smoke*0.83));
        layer.a*=fuel*(1.0-smoothstep(245.0,BURN_SECONDS,t));
    } else if (landing) {
        float spread=0.16+0.63*(1.0-exp(-4.8*t));
        float h=0.125-q.y;
        float n=efx_fbm4(vec2(6.0*q.x+variation,9.0*h-1.7*t));
        float d=length(vec2(q.x/spread,(h-0.07-0.16*t)/(0.12+0.18*t)));
        float a=(1.0-smoothstep(0.38,1.0,d+0.52*(n-0.5)))*smoothstep(-0.02,0.06,h);
        layer=vec4(mix(vec3(0.32,0.25,0.17),vec3(0.77,0.67,0.49),n),a*0.84*(1.0-smoothstep(0.19,1.35,t)));
    } else if (!airborne) {
        layer=wreck_burn(q,t,variation,down,0.125);
        if (t<DEBRIS_LIFE) layer=over(kill_blast(q,t,variation,down,0.125),layer);
        if (!quiet && t<DEBRIS_LIFE) layer=over(kill_debris(q,t,variation,down,pixel,0.125),layer);
    } else if (trail) {
        float h=0.28-q.y;
        float noise=efx_fbm4(q*3.4+vec2(0.0,t*4.3));
        float plume=abs(q.x+0.28*(noise-0.5)+0.16*h)/(0.19+0.28*max(h,0.0));
        float opacity=(1.0-smoothstep(0.15,0.98,plume+0.58*(noise-0.5)))
            *smoothstep(-0.1,0.25,h)*(1.0-smoothstep(0.36,1.16,h))*smoothstep(0.08,0.39,t);
        vec3 tint=mix(vec3(1.0,0.37,0.025),vec3(0.18,0.16,0.14)*noise,smoothstep(0.15,0.64,h+0.25*noise));
        layer=vec4(mix(tint,vec3(0.12,0.10,0.09),smoothstep(0.0,0.6,drift)),opacity*0.88*(1.0-smoothstep(0.0,1.21,drift)));
    } else {
        // Expand in free air, without a ground line or a dust skirt.
        vec2 p=vec2(q.x,q.y+0.16*t);
        float radius=0.72+0.19*(1.0-exp(-t*7.5));
        float n=efx_fbm4(p*6.0+vec2(variation,t*2.8));
        float edge=length(p)/radius+0.52*(n-0.5);
        float core=1.0-smoothstep(0.0,1.06,edge);
        vec3 hot=mix(vec3(1.0,0.27,0.025),vec3(1.0,0.94,0.71),core);
        vec3 soot=mix(vec3(0.067,0.06,0.058),vec3(0.43,0.40,0.35),n*n);
        vec3 tint=mix(hot,soot,smoothstep(0.10,0.56,t+0.20*edge));
        layer=vec4(tint,(1.0-smoothstep(0.61,1.0,edge))*(1.0-smoothstep(0.30,1.55,t))*(1.0-smoothstep(0.83,0.99,length(q))));
        if(t<0.94)layer=over(kill_debris(q,t,variation,down,pixel,0.0),layer);
    }
    ALBEDO=OUTPUT_IS_SRGB ? layer.rgb : pow(layer.rgb,vec3(2.2));
    ALPHA=layer.a;
}
