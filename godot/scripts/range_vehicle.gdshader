shader_type spatial;
render_mode unshaded, cull_disabled;
// Exact Tactical sun direction (matches pc_tactical_light.gdshaderinc).
const vec3 TV_SUN_RAW = vec3(-0.58,0.34,0.74);
#include "res://scripts/tactical_surface.gdshaderinc"

varying vec3 relative;
uniform vec4 scars=vec4(0.0); // pivot YZ, art scale, event seed

vec3 scorched_paint(vec3 paint) {
    vec3 p=(skin_point-vec3(0.0,scars.xy))*scars.z;
    vec2 st=p.xy+vec2(0.52,-0.79)*p.z+vec2(scars.w,scars.w*0.31);
    float soot=tv_noise(st*0.075);
    float ash=tv_noise(st*0.28);
    float fine=1.0-smoothstep(0.65,2.8,length(fwidth(p)));
    float fleck=mix(0.5,tv_noise(st*1.47),fine);
    float heat=0.64*soot+0.36*ash+0.28*(1.0-smoothstep(0.0,12.0,p.z));
    float burn=smoothstep(0.39,0.76,heat);
    float edge=1.0-smoothstep(0.01,0.12,abs(heat-0.57));
    float chip=smoothstep(0.69,0.82,fleck)*edge;
    vec3 charred=paint*(0.055+0.10*ash)+vec3(0.063,0.055,0.049)*(0.45+fleck);
    vec3 rust=vec3(0.34,0.17,0.075);
    vec3 metal=vec3(0.56,0.51,0.43);
    if(!OUTPUT_IS_SRGB){
        rust=pow(rust,vec3(2.2));
        metal=pow(metal,vec3(2.2));
        charred*=0.16;
    }
    vec3 worn=mix(paint,rust,edge*0.48);
    return mix(mix(worn,charred,burn),metal,chip);
}

void vertex() {
    skin_point = VERTEX;
    body_fit=(farm_skin) ? vec4(0.0) : CUSTOM1;
    VERTEX=field_roll(VERTEX,body_fit);
    cow_normal=vec3(0.0);
    if(farm_skin && CUSTOM1.x>0.5) {
        vec3 n=CUSTOM1.yzw;
        VERTEX=tv_pasture(VERTEX,CUSTOM1.x,pasture_seconds,n);
        vec3 world_n=mat3(MODEL_MATRIX)*n;
        cow_normal=normalize(world_n.xzy);
    }
    canopy_normal=vec3(0.0);
    cabin_ray=vec3(0.0);
    if(hind_skin || road_seat.w>0.0) {
        mat3 to_art=inverse(mat3(MODEL_MATRIX));
        cabin_ray=PROJECTION_MATRIX[3][3]>0.5 ? to_art*(-INV_VIEW_MATRIX[2].xyz)
            : VERTEX+to_art*(MODEL_MATRIX[3].xyz-CAMERA_POSITION_WORLD);
    }
    if(hind_skin) {
        vec3 crown=mat3(MODEL_MATRIX)*tv_crown_gradient(VERTEX);
        canopy_normal=vec3(crown.x,crown.z,crown.y);
    }
    authored_height = UV2.y;
    material_family = floor((UV2.x+0.5)/4096.0);
    vec3 offset = (MODEL_MATRIX*vec4(VERTEX,1.0)).xyz-CAMERA_POSITION_WORLD;
    // The range is measured in metres. Express derivatives in art units.
    relative = vec3(offset.x,offset.z,offset.y)*16.0;
}

void fragment() {
    vec3 px=dFdx(relative), py=dFdy(relative);
    vec3 face=cross(px,py);
    float area=length(face);
    float combat=smoothstep(1.5,4.5,area/max(tv_major_axis(px,py),0.000001));
    face=area>0.000001 ? face/area : vec3(0.0,0.0,1.0);
    if(dot(face,relative)>0.0)face=-face;
    vec3 eye=-relative/max(length(relative),0.0001);
    ALBEDO=tactical_vehicle_response(UV,dFdx(UV),dFdy(UV),face,eye,px,py,combat,dFdx(skin_point),dFdy(skin_point));
    if(scars.z>0.0) ALBEDO=scorched_paint(ALBEDO);
    ALBEDO+=field_spill(relative,288.);
}
