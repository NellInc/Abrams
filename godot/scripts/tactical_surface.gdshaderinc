// Bespoke UV materials. OpenGL tangent normals are baked against the exact
// flat-shaded game mesh; UV V is flipped to the PNG's top-left convention.
uniform sampler2D tactical_vehicle_albedo: source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool open_wreck=false;
uniform sampler2D wreck_paint : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D tactical_vehicle_normal: filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D tactical_vehicle_orm: filter_linear_mipmap_anisotropic, repeat_disable;
varying float authored_height;
varying float material_family;
varying vec3 skin_point;
// Local wheel centre, radius and signed pressing count. Road tyres use
// negative counts; a negative radius marks the recessed lower body instead.
varying vec4 body_fit;
varying vec3 canopy_normal;
uniform bool hind_skin=false;
uniform bool farm_skin=false;
#include "res://scripts/cover_finish.gdshaderinc"
uniform bool has_finish=false;

// Separate curved crowns for the two poses' shared glazing. Interpolate
// the gradient across triangles, keeping the rim and flat cabin panes.
vec3 tv_crown_gradient(vec3 p) {
    bool front=p.y>170.0;
    vec3 centre=front ? vec3(0.0,219.0,40.0) : vec3(0.0,120.0,62.0);
    vec3 radii=front ? vec3(31.0,57.0,54.0) : vec3(36.0,50.0,52.0);
    return (p-centre)/(radii*radii);
}

// Ray-cast the seated crew inside the authored panes. Keeping the pane's
// original depth avoids sorting glass against the PC painter mask. All
// dimensions here are local art coordinates shared by both animation frames.
varying vec3 cabin_ray;
uniform vec3 crew_pose=vec3(0.0);
uniform sampler2D cabin_portraits : filter_linear_mipmap, repeat_disable;
uniform bool has_portraits=false;
uniform float road_style=-1.0;
uniform vec4 road_seat=vec4(0.0);

void tv_crew_part(vec3 origin,vec3 ray,vec3 centre,vec3 size,vec3 cloth,inout vec4 hit) {
    vec3 q=(origin-centre)/size;
    vec3 d=ray/size;
    float a=dot(d,d);
    float b=dot(d,q);
    float disc=b*b-a*(dot(q,q)-1.0);
    if(disc<=0.0)return;
    float t=(-b-sqrt(disc))/max(a,0.000001);
    if(t<=0.0 || t>=hit.w)return;
    vec3 n=normalize((q+t*d)/size);
    float fill=0.54+0.21*n.z+0.25*max(dot(n,vec3(-0.5,0.6,0.624)),0.0);
    hit=vec4(cloth*fill,t);
}

// Hair follows the sampled sculpt, independent of the camera or pane.
vec3 tv_road_face(vec3 skin,vec3 v,float style) {
    float x=abs(v.x);
    float lip=-v.z-0.48;
    float mouth=(1.0-smoothstep(0.15,0.29,x))*(1.0-smoothstep(0.035,0.09,abs(lip)));
    float jaw=smoothstep(0.42,0.53,-v.z+0.50*x)*(1.0-smoothstep(-0.15,0.01,v.z));
    jaw*=max(smoothstep(0.14,0.28,x),smoothstep(0.04,0.14,lip));
    float moustache=(1.0-smoothstep(0.21,0.32,x))*(1.0-smoothstep(0.035,0.079,abs(lip+0.119-0.26*x)));
    float beard=style==2.0 || style==7.0 ? 0.92 : (style==0.0 || style==5.0 ? 0.5 : 0.0);
    float whiskers=style==3.0 || style==4.0 ? 0.94 : beard;
    float mask=max(beard*jaw*(1.0-mouth),whiskers*moustache)*smoothstep(0.03,0.32,v.y);
    vec3 hair=style==5.0 || style==3.0 ? vec3(0.35,0.332,0.302) : vec3(0.137,0.104,0.082);
    float grain=0.91+0.09*sin(v.x*89.0+v.z*26.0+sin(v.z*111.0));
    vec3 warmth=mix(vec3(0.93,0.81,0.73),vec3(1.12,1.09,1.07),0.5+0.5*cos(style*2.3));
    return mix(skin*warmth,hair*grain+skin*0.23,mask);
}

// The menu portraits in helmet space: RGB is display colour, A is the
// sculpt radius. Only rays entering the head bound pay for the depth fit.
void tv_portrait(vec3 origin,vec3 ray,bool fore,float style,inout vec4 hit) {
    vec3 axes=fore ? vec3(8.0,10.0,9.8) : vec3(7.65,10.1,10.15);
    if(style>=0.0)axes.x*=1.0+0.073*cos(1.8*style);
    vec3 q=(origin-vec3(0.0,1.1,-1.9))/axes;
    vec3 d=ray/axes;
    float speed=length(d);
    d/=speed;
    float mid=-dot(q,d);
    vec3 near_point=q+mid*d;
    float disc=1.24-dot(near_point,near_point);
    if(disc<=0.0 || mid<=0.0)return;
    float along=sqrt(disc);
    float limit=max(-along,mid-hit.w*speed);
    if(along<limit)return;
    for(int i=0;i<16;i++){
        vec3 v=near_point-along*d;
        float radius=max(length(v),0.001);
        vec2 uv=vec2(0.5-atan(v.x,v.y+0.00001)*0.15915494,
                     (fore ? 0.75 : 0.25)-asin(clamp(v.z/radius,-1.0,1.0))*0.15915494);
        vec4 portrait=textureLod(cabin_portraits,uv,0.5);
        float gap=radius-portrait.a*1.41666667;
        if(gap<0.009){
            float fill=0.79+0.18*v.z+0.12*v.y;
            if(style>=0.0)portrait.rgb=tv_road_face(portrait.rgb,v,style);
            hit=vec4(portrait.rgb*fill,(mid-along)/speed);
            return;
        }
        along-=max(0.014,gap*0.78);
        if(along<limit)return;
    }
}

// The two seats share cabin space, so a side window sees the same pose
// as the windscreen. Intersections stay in the original pane's depth pass.
vec3 tv_road_cabin(vec3 pane,vec3 direction,vec3 pose) {
    vec4 hit=vec4(vec3(0.065,0.084,0.081),320.0);
    bool truck=road_style>2.5;
    float phase=pose.z*0.261799388+road_style*1.67;
    // Shadow beneath the roof and the back wall behind the two seats.
    float sky=smoothstep(-0.3,0.32,direction.z);
    hit.rgb=mix(vec3(0.104,0.121,0.11),vec3(0.038,0.047,0.045),sky);
    for(int seat=0;seat<2;seat++) {
        bool mate=seat==1;
        float side=mate ? 1.0 : -1.0;
        vec3 origin=(pane-vec3(side*road_seat.x,road_seat.y,road_seat.z))/road_seat.w;
        vec3 ray=direction;
        float depth=-dot(origin,ray);
        vec3 miss=origin+ray*depth;
        if(depth<=0.0 || dot(miss,miss)>1800.0)continue;
        // Forward driver, independent breathing; only the passenger follows.
        float breath=sin(phase*(mate ? 5.0 : 6.0)+side);
        float yaw=mate ? pose.x : 0.0;
        float pitch=mate ? pose.y : -0.025;
        if(truck && !mate && ray.y < -0.1) {
            float wheel=(19.0-origin.y)/ray.y;
            vec3 rim=origin+ray*wheel;
            float arc=abs(length(rim.xz+vec2(0.0,31.0))-15.7);
            if(wheel>0.0 && arc<1.04)hit=vec4(vec3(0.064,0.068,0.057)*(1.32-0.6*arc),wheel);
        }
        vec3 coat=mate ? vec3(0.32,0.313,0.228) : vec3(0.24,0.28,0.21);
        vec3 trim=vec3(0.135,0.129,0.106);
        tv_crew_part(origin,ray,vec3(0.0,-11.0,-11.0),vec3(17.0,4.0,23.0),trim,hit);
        origin.z-=0.29*breath;
        tv_crew_part(origin,ray,vec3(0.0,-1.0,-24.0),vec3(21.0,11.0,13.5),coat,hit);
        tv_crew_part(origin,ray,vec3(0.0,0.0,-12.8),vec3(9.6,8.2,3.9),coat*0.66,hit);
        tv_crew_part(origin,ray,vec3(0.0,-0.5,-10.2),vec3(6.0,6.0,6.3),vec3(0.41,0.286,0.22),hit);
        if(truck) {
            for(int i=0;i<2;i++) {
                float shoulder=i==0 ? -1.0 : 1.0;
                tv_crew_part(origin,ray,vec3(7.3*shoulder,6.3,-15.6),vec3(3.5,2.2,4.8),coat*1.23,hit);
                tv_crew_part(origin,ray,vec3(13.5*shoulder,5.5,-20.7),vec3(1.7,3.1,6.8),trim*1.32,hit);
            }
        }
        mat2 turn=mat2(vec2(cos(yaw),sin(yaw)),vec2(-sin(yaw),cos(yaw)));
        mat2 nod=mat2(vec2(cos(pitch),-sin(pitch)),vec2(sin(pitch),cos(pitch)));
        origin.xy=turn*origin.xy;
        ray.xy=turn*ray.xy;
        origin.z+=8.0;
        origin.yz=nod*origin.yz;
        ray.yz=nod*ray.yz;
        origin.z-=8.0;
        vec3 hat=truck ? vec3(0.38,0.38,0.255) : vec3(0.205,0.194,0.162);
        tv_crew_part(origin,ray,vec3(0.0,-1.4,6.7),vec3(10.3,11.3,5.5),hat,hit);
        if(truck) {
            tv_crew_part(origin,ray,vec3(0.0,-0.6,4.7),vec3(10.1,11.0,2.1),hat*0.67,hit);
            tv_crew_part(origin,ray,vec3(0.0,8.5,3.4),vec3(9.2,6.7,0.82),hat*0.86,hit);
            for(int i=0;i<2;i++) {
                float ear=i==0 ? -1.0 : 1.0;
                tv_crew_part(origin,ray,vec3(7.4*ear,-0.1,-1.5),vec3(1.1,1.65,2.7),vec3(0.54,0.356,0.26),hit);
                tv_crew_part(origin,ray,vec3(7.4*ear,-1.1,1.9),vec3(1.4,4.2,2.7),trim,hit);
            }
        } else {
            for(int j=0;j<2;j++) {
                float ear=j==0 ? -1.0 : 1.0;
                tv_crew_part(origin,ray,vec3(8.0*ear,-0.7,-1.0),vec3(2.6,5.8,6.7),trim,hit);
                tv_crew_part(origin,ray,vec3(9.5*ear,-0.7,-1.0),vec3(1.6,4.4,4.6),hat,hit);
                tv_crew_part(origin,ray,vec3(4.0*ear,-0.1,8.4),vec3(2.2,10.7,5.1),hat*1.15,hit);
            }
        }
        // Keep both eyes visible on the tracking face.
        bool goggles=!mate && (road_style<0.5 || road_style>1.5 && !truck);
        tv_portrait(origin,ray,goggles,road_style+(mate ? 4.0 : 0.0),hit);
    }
    return hit.rgb;
}

vec3 tv_cabin(vec3 p,vec3 direction,vec3 pose) {
    vec3 ray=direction;
    bool fore=p.y>170.0;
    vec3 origin=p-(fore ? vec3(-1.5,206.0,75.0) : vec3(1.0,110.0,94.0));
    // Pose is explicit so a pause, recorded frame or rotor change cannot
    // advance a second clock. Each oscillator closes over the same 24 s.
    float phase=pose.z*0.261799388;
    float breath=fore ? sin(phase*6.0) : sin(phase*5.0+1.2);
    float glance=smoothstep(0.38,0.95,sin(phase*3.0-0.8));
    float turn=fore ? 0.14-0.26*glance+0.025*sin(phase*5.0) : pose.x;
    float tilt=fore ? -0.04-0.11*smoothstep(0.6,1.0,sin(phase*4.0+0.2)) : pose.y;
    vec3 suit=vec3(0.23,0.265,0.19);
    vec3 shell=vec3(0.80,0.79,0.68);
    vec3 trim=vec3(0.106,0.122,0.111);
    vec3 visor=vec3(0.085,0.123,0.15);
    vec4 hit=vec4(mix(vec3(0.055,0.072,0.077),vec3(0.22,0.30,0.32),
                       smoothstep(-8.0,10.0,origin.z+ray.z*40.0)),110.0);
    // The curved coaming hides the cut end of the bust from the front.
    tv_crew_part(origin,ray,vec3(0.0,24.0,-34.0),vec3(24.0,12.0,13.0),trim,hit);
    tv_crew_part(origin,ray,vec3(0.0,23.0,-22.0),vec3(20.0,5.0,1.8),vec3(0.18,0.2,0.18),hit);
    tv_crew_part(origin,ray,vec3(0.0,-12.0,-15.0),vec3(16.0,5.5,22.0),trim,hit);
    // Seat stays still. The shoulders take the first part of a broad turn.
    float shoulder=fore ? 0.0 : turn*0.13;
    float cs=cos(shoulder);
    float ss=sin(shoulder);
    mat2 torso=mat2(vec2(cs,ss),vec2(-ss,cs));
    origin.xy=torso*origin.xy;
    ray.xy=torso*ray.xy;
    origin.z-=0.36*breath;
    tv_crew_part(origin,ray,vec3(0.0,-1.0,-21.0),vec3(16.5,11.0,14.0),suit,hit);
    tv_crew_part(origin,ray,vec3(0.0,0.0,-10.7),vec3(10.3,8.4,3.7),suit*0.72,hit);
    for(int i=0;i<2;i++) {
        float side=i==0 ? -1.0 : 1.0;
        tv_crew_part(origin,ray,vec3(14.0*side,3.5,-19.0),vec3(5.2,8.5,9.3),suit,hit);
        tv_crew_part(origin,ray,vec3(8.0*side,6.9,-18.0),vec3(1.85,3.5,9.5),vec3(0.51,0.48,0.34),hit);
        tv_crew_part(origin,ray,vec3(8.0*side,10.2,-17.8),vec3(2.0,0.53,1.2),trim,hit);
    }
    // Rotate the whole helmet assembly around the collar, including the mic.
    float c=cos(turn-shoulder);
    float s=sin(turn-shoulder);
    mat2 yaw=mat2(vec2(c,s),vec2(-s,c));
    origin.xy=yaw*origin.xy;
    ray.xy=yaw*ray.xy;
    float cp=cos(tilt);
    float sp=sin(tilt);
    mat2 nod=mat2(vec2(cp,-sp),vec2(sp,cp));
    origin.z+=10.0+0.16*breath;
    origin.yz=nod*origin.yz;
    ray.yz=nod*ray.yz;
    origin.z-=10.0;
    // Raise the sun shield onto the helmet. Leave the rear pilot's eyes
    // visible and retain the front pilot's own close-fitting goggles.
    tv_crew_part(origin,ray,vec3(0.0,-2.1,4.3),vec3(10.35,10.4,9.0),shell,hit);
    tv_crew_part(origin,ray,vec3(0.0,3.8,7.0),vec3(10.2,6.8,4.0),trim,hit);
    tv_crew_part(origin,ray,vec3(0.0,4.6,7.2),vec3(9.7,6.5,3.5),visor,hit);
    tv_crew_part(origin,ray,vec3(-2.1,9.1,9.45),vec3(3.8,0.88,0.32),vec3(0.34,0.44,0.47),hit);
    if(has_portraits){
        tv_portrait(origin,ray,fore,-1.0,hit);
    } else {
        tv_crew_part(origin,ray,vec3(0.0,2.2,-2.7),vec3(7.6,8.0,9.1),vec3(0.58,0.40,0.29),hit);
        tv_crew_part(origin,ray,vec3(0.0,9.6,-4.1),vec3(1.5,1.9,2.3),vec3(0.64,0.45,0.32),hit);
        tv_crew_part(origin,ray,vec3(0.0,6.2,-9.1),vec3(4.7,2.8,2.4),vec3(0.49,0.35,0.26),hit);
    }
    for(int i=0;i<2;i++) {
        float ear=i==0 ? -1.0 : 1.0;
        tv_crew_part(origin,ray,vec3(9.2*ear,-0.7,-2.3),vec3(2.3,4.8,5.2),trim,hit);
        tv_crew_part(origin,ray,vec3(10.0*ear,-0.7,-2.3),vec3(2.1,3.8,4.2),shell*0.68,hit);
        tv_crew_part(origin,ray,vec3(7.4*ear,2.8,-5.7),vec3(1.1,1.0,4.3),trim,hit);
    }
    tv_crew_part(origin,ray,vec3(-4.6,10.2,-7.8),vec3(2.0,1.35,1.2),trim,hit);
    mat2 boom=mat2(vec2(0.6,-0.8),vec2(0.8,0.6));
    origin.xy=boom*origin.xy;
    ray.xy=boom*ray.xy;
    tv_crew_part(origin,ray,vec3(-0.45,9.1,-7.5),vec3(5.7,0.43,0.43),trim,hit);
    return hit.rgb;
}

const vec3 TV_SUN_DIR = TV_SUN_RAW * 1.00020006;

// Light rig, linear and display-referred: a white upward face in full sun
// reaches about 1.0, so model exposure matches the sRGB scenery it stands in.
// Named here so the sky and terrain palettes can be harmonised in one place.
const vec3 TV_SUN_TINT = vec3(1.00,0.955,0.865);      // 48-degree summer afternoon sun
const float TV_SUN_STRENGTH = 2.0;
const vec3 TV_SKY_AMBIENT = vec3(0.29,0.34,0.43);     // open-sky irradiance on an upward face
const vec3 TV_GROUND_AMBIENT = vec3(0.10,0.11,0.07);  // warm-green meadow bounce, downward face
// Combat-range rig: once the model is a few dozen pixels across (screen
// footprint 1.5 to 4.5 game units per pixel) it is lit flatter and darker, so
// a distant actor keeps at least HEAD's contrast against the meadow
// (measured on recorded cupola packets).
const float TV_FAR_SUN_STRENGTH = 0.78;
const float TV_FAR_AMBIENT_SCALE = 0.74;
const vec3 TV_SKY_ZENITH = vec3(0.30,0.44,0.64);      // sky radiance seen in reflections
const vec3 TV_SKY_HORIZON = vec3(0.56,0.62,0.65);
const vec3 TV_MEADOW_RADIANCE = vec3(0.11,0.13,0.05);
const vec3 TV_FIELD_DUST = vec3(0.42,0.38,0.29);      // sRGB dry field earth
const vec3 TV_CAKED_EARTH = vec3(0.25,0.21,0.15);     // sRGB damp earth in running-gear recesses

// Authored material families (pc_tactical_vehicle_assets.gd material_family).
const float TV_GENERIC=0.0;
const float TV_PAINT=1.0;
const float TV_METAL=2.0;
const float TV_RUBBER=3.0;
const float TV_TRACK=4.0;
const float TV_WHEEL=5.0;
const float TV_GLASS=6.0;
const float TV_CLOTH=7.0;
const float TV_PLASTER=8.0;
const float TV_MASONRY=9.0;
const float TV_ROOF=10.0;
const float TV_SHEET=11.0;
const float TV_CONCRETE=12.0;
const float TV_TIMBER=13.0;
const float TV_WRECK=14.0;
const float TV_ROTOR=15.0;
const float TV_ORGANIC=16.0;
const float TV_GROUND=17.0;
const float TV_MARKING=18.0;
const float TV_WINDSCREEN=19.0;

// Single sRGB-to-output helper eliminates repeated OUTPUT_IS_SRGB ternaries.
vec3 tv_out(vec3 srgb) {
    vec3 c=clamp(srgb,vec3(0.0),vec3(1.0));
    return OUTPUT_IS_SRGB ? c : pow(c,vec3(2.2));
}

bool tv_is(float family,float id) { return abs(family-id)<0.5; }

uniform sampler2D cow_albedo: source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Farm group CUSTOM1: MillOS body, pinnae and tail. Keep the
// immutable rest position for fur and UVs, and deform only geometry.
varying vec3 cow_normal;
#include "res://scripts/surface_bounce.gdshaderinc"
uniform vec4 fire_glow=vec4(0.);
vec3 field_spill(vec3 relative, float radius){
    float reach=1.-smoothstep(0.,radius,distance(relative,fire_glow.xyz));
    return vec3(1.,.39,.065)*reach*reach*fire_glow.w;
}
uniform vec2 travel=vec2(0.);
uniform float startle=0.;
vec3 field_roll(vec3 p,vec4 fit){
    if(fit.z>0. && abs(fit.w)<50.){
        float a=travel.x/fit.z;
        p.yz=fit.xy+mat2(vec2(cos(a),sin(a)),vec2(-sin(a),cos(a)))*(p.yz-fit.xy);
        p.z+=travel.y*0.64*sin(0.14*(travel.x+fit.x));
    }else if(fit.w==70.){
        p.y+=(mod(travel.x+1.9,3.8)-1.9)*clamp((p.z-fit.x)*0.2,-1.,1.);
    }
    return p;
}
uniform float pasture_seconds=0.0;
float tv_flick(float t,float start,float duration) {
    float u=(t-start)/duration;
    return smoothstep(0.0,0.29,u)-smoothstep(0.29,1.0,u);
}

vec3 tv_pasture(vec3 p,float region,float t,inout vec3 n) {
    float y=p.y+75.0;
    if(region==3.0) {
        // Wave runs from the dock into the heavier switch, with a return beat.
        float w=clamp((60.5-p.z)/42.0,0.0,1.0)*smoothstep(0.0,8.0,60.5-p.z);
        float lag=t-0.24*w;
        float swing=tv_flick(lag,2.6,1.22)-0.46*tv_flick(lag,3.31,1.04)
                   -tv_flick(lag,9.2,1.48)+0.38*tv_flick(lag,10.16,1.2);
        float a=0.49*swing+0.035*sin(1.5707963*lag);
        p.y+=45.0*w*sin(a);
        p.z+=45.0*w*(1.0-cos(a));
        p.x-=3.6*w*swing*swing;
    } else {
        float ribs=smoothstep(32.0,44.0,p.z)*(1.0-smoothstep(55.0,64.0,p.z));
        p.y+=0.017*y*ribs*sin(1.5707963*t)*smoothstep(-390.0,-365.0,p.x)*(1.0-smoothstep(-346.0,-326.0,p.x));
        float weight=smoothstep(-333.0,-307.0,p.x)*smoothstep(25.0,44.0,p.z);
        if(region==2.0) {
            float beat=y>0.0 ? tv_flick(t,1.15,0.39)+tv_flick(t,7.5,0.47)
                            : tv_flick(t,4.8,0.45)+tv_flick(t,5.28,0.34)+tv_flick(t,12.5,0.48);
            float tip=smoothstep(12.0,17.0,abs(p.y+73.0));
            p.z-=tip*5.4*beat;
            p.x-=tip*3.6*beat;
        }
        float low=(smoothstep(1.7,4.2,t)-smoothstep(10.8,13.5,t))*(1.-smoothstep(0.,0.26,startle)+smoothstep(8.,11.,startle));
        float bite=low*(0.5+0.5*sin(5.1*t+sin(2.2*t)));
        float angle=0.86*low+0.015*sin(1.5707963*t)*(1.0-low);
        float dx=p.x+310.0;
        float dz=p.z-63.0;
        float tilt=angle*weight;
        tilt+=0.22*low*sin(3.14159265*weight);
        n.xz=vec2(n.x*cos(tilt)+n.z*sin(tilt),n.z*cos(tilt)-n.x*sin(tilt));
        p.x+=weight*(6.5*low+1.2*bite)+dx*(cos(tilt)-1.0)+dz*sin(tilt);
        p.z+=weight*(-35.6*low+1.4*bite)-dx*sin(tilt)+dz*(cos(tilt)-1.0);
        p.y+=weight*low*3.1*sin(1.32*t);
    }
    float retreat=smoothstep(0.24,2.3,startle)-smoothstep(5.4,9.0,startle);
    float walk=sin(3.14159*retreat);
    float step_phase=startle*10.+(p.y>-75. ? 3.14159 : 0.)+(p.x>-341. ? 3.14159 : 0.);
    p.x-=retreat*39.+walk*5.*sin(step_phase)*(1.-smoothstep(2.,31.,p.z));
    p.z+=walk*(1.4*abs(sin(step_phase))+3.*max(0.,cos(step_phase))*(1.-smoothstep(2.,19.,p.z)));
    return p;
}

// Sin-free quintic hash/noise, only ever sampled at texel-locked periods.
float tv_hash(vec2 p) {
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}
float tv_noise(vec2 p) {
    vec2 i=floor(p);vec2 f=fract(p);
    vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);
    return mix(mix(tv_hash(i),tv_hash(i+vec2(1.0,0.0)),u.x),
               mix(tv_hash(i+vec2(0.0,1.0)),tv_hash(i+vec2(1.0,1.0)),u.x),u.y);
}

// Rest-space contact centres measured from the MillOS hoof vertices.
float tv_yard_contact(vec2 point) {
    vec2 p=point+vec2(355.0,75.0);
    vec2 front=p.y>0.0 ? vec2(32.0,9.0) : vec2(27.4,-12.2);
    vec2 rear=p.y>0.0 ? vec2(-25.9,10.7) : vec2(-24.6,-11.1);
    vec2 foot=p-(p.x>0.0 ? front : rear);
    float sole=1.0-smoothstep(2.0,6.5,length(foot*vec2(0.8,1.0)));
    float body=1.0-smoothstep(0.2,1.0,length(p/vec2(54.0,25.0)));
    return (1.0-0.48*sole)*(1.0-0.22*body);
}

// Largest singular value of a screen gradient. Unlike the longer of the
// two partials this stays constant as a diagonal facet rotates on screen.
float tv_major_axis(vec3 dx,vec3 dy) {
    float xx=dot(dx,dx);
    float yy=dot(dy,dy);
    return sqrt(0.5*(xx+yy+length(vec2(xx-yy,2.0*dot(dx,dy)))));
}

// Hemisphere irradiance: sky from above, meadow bounce from below.
vec3 tv_ambient(vec3 normal) {
    return mix(TV_GROUND_AMBIENT,TV_SKY_AMBIENT,clamp(normal.z*0.5+0.5,0.0,1.0));
}

// Analytic sky/horizon/meadow radiance for reflections, pre-blurred toward the
// hemisphere average as roughness rises. No actor or scene content is reflected.
vec3 tv_environment(vec3 ray,float rough) {
    float h=ray.z;
    vec3 sky=mix(TV_SKY_HORIZON,TV_SKY_ZENITH,smoothstep(0.0,0.6,h));
    float sdot=max(dot(ray,TV_SUN_DIR),0.0);
    sky+=vec3(0.20,0.18,0.12)*sdot*sdot*sdot*sdot*(1.0-rough);
    vec3 env=mix(TV_MEADOW_RADIANCE,sky,smoothstep(-0.10,0.06,h));
    vec3 blurred=mix(TV_GROUND_AMBIENT,TV_SKY_AMBIENT,clamp(h*0.5+0.5,0.0,1.0))*1.25;
    return mix(env,blurred,clamp(rough*rough*1.3,0.0,1.0));
}

// Project the cover's two photographic bands in authored coordinates.
// Face-only meshes store anchor coefficients instead, so use their baked UVs.
float tv_plate(vec3 sx,vec3 sy,vec2 uv,vec2 dx,vec2 dy,float band) {
    vec3 axis=abs(cross(sx,sy));
    float major=max(axis.x,max(axis.y,axis.z));
    vec3 sample_rgb;
    if(major<0.0000001) {
        vec2 repeat_scale=vec2(0.004,0.008);
        sample_rgb=finish_sample_grad(uv*repeat_scale,band,dx*repeat_scale,dy*repeat_scale);
    } else {
        axis/=major;
        axis*=axis;
        axis*=axis;
        axis/=dot(axis,vec3(1.0));
        vec2 scale=vec2(0.0125,0.025);
        sample_rgb=axis.x*finish_sample_grad(skin_point.yz*scale,band,sx.yz*scale,sy.yz*scale)
                  +axis.y*finish_sample_grad(skin_point.xz*scale,band,sx.xz*scale,sy.xz*scale)
                  +axis.z*finish_sample_grad(skin_point.xy*scale,band,sx.xy*scale,sy.xy*scale);
    }
    vec3 pigment=OUTPUT_IS_SRGB ? sample_rgb : pow(max(sample_rgb,vec3(0.0)),vec3(1.0/2.2));
    float value=dot(pigment,vec3(0.213,0.715,0.072));
    return clamp(value/(band>0.0 ? 0.213 : 0.319)-1.0,-0.48,0.48);
}

vec3 tactical_vehicle_response(vec2 uv,vec2 dx,vec2 dy,vec3 face,vec3 eye,vec3 px,vec3 py,float combat,vec3 sx,vec3 sy) {
    if(open_wreck && (abs(body_fit.w+80.0)<0.5 || (skin_point.z>-24.9 && length(skin_point.xy)<16.6))) discard;
    vec3 base=textureGrad(tactical_vehicle_albedo,uv,dx,dy).rgb;
    vec3 map=textureGrad(tactical_vehicle_normal,uv,dx,dy).rgb*2.0-1.0;
    vec3 orm=textureGrad(tactical_vehicle_orm,uv,dx,dy).rgb;
    if(body_fit.w < -90.0) {
        base=textureGrad(wreck_paint,uv,dx,dy).rgb;
        map=vec3(0.0,0.0,1.0);
        orm=vec3(0.86,0.88,0.08);
    }
    bool road_window=tv_is(material_family,TV_WINDSCREEN);
    float family=road_window ? TV_GLASS : material_family;
    // The old wiper positions were baked into the glass normals and AO.
    // A clean planar reflection leaves only the actual parked blade visible.
    if(road_window) {
        map=vec3(0.0,0.0,1.0);
        orm=vec3(1.0,0.12,0.0);
        base=vec3(0.052,0.072,0.081);
    }
    if(farm_skin && tv_is(family,TV_ORGANIC)) {
        base=textureGrad(cow_albedo,uv,dx,dy).rgb;
        map=vec3(0.0,0.0,1.0);
        orm=vec3(1.0,0.82,0.0);
    }
    // Texels per screen pixel drive every band limit below, so a
    // distant model converges to its filtered albedo and never sparkles.
    vec2 texels=vec2(textureSize(tactical_vehicle_albedo,0));
    float tpp=tv_major_axis(vec3(dx*texels,0.0),vec3(dy*texels,0.0));
    float detail=1.0-smoothstep(2.0,10.0,tpp);
    float det=dx.x*dy.y-dx.y*dy.x;
    vec3 normal=face;
    float area=length(dx)*length(dy);
    float map_length=length(map);
    // A fully minified map contributes nothing (detail 0): skip the frame.
    if(detail>0.0 && area>0.000000000001 && abs(det)>area*0.0001) {
        vec3 tangent=(px*dy.y-py*dx.y)/det;
        vec3 bitangent=(py*dx.x-px*dy.x)/det;
        tangent-=face*dot(face,tangent);
        bitangent-=face*dot(face,bitangent);
        if(dot(tangent,tangent)>0.00000001 && dot(bitangent,bitangent)>0.00000001) {
            tangent=normalize(tangent);
            // Match the orthonormal tangent frame used by Blender's bake,
            // including mirrored UV islands and the explicit V convention.
            float handedness=dot(cross(face,tangent),bitangent)<0.0 ? -1.0 : 1.0;
            bitangent=normalize(cross(face,tangent))*handedness;
            vec3 mapped=normalize(tangent*map.x-bitangent*map.y+face*max(map.z,0.05));
            normal=normalize(mix(face,mapped,detail));
        }
    }
    if(farm_skin && tv_is(family,TV_ORGANIC) && dot(cow_normal,cow_normal)>0.01) {
        vec3 fur=normalize(cow_normal);
        normal=normalize(mix(face,fur,0.88*smoothstep(-0.2,0.35,dot(face,fur))));
    }
    float h=authored_height;
    float ao=clamp(orm.r,0.0,1.0);
    float baked_ao=ao;
    float rough=clamp(orm.g,0.08,1.0);
    float metal=clamp(orm.b,0.0,1.0);
    bool structure=family>TV_CLOTH+0.5 && family<TV_TIMBER+0.5;
    // Stand-ins for an AO re-bake of the scenery. (1) The bake ran on the game
    // mesh, where coplanar and embedded parts (foundation courses on wall
    // faces, frames set into walls, flashings) read as fully occluded: exterior
    // texels baked at zero AO are bake holes, filled as a shallow recess (0.6).
    // (2) Frames, sills and stone quoins carry about 0.2 on exposed faces, so
    // sunlit timber and masonry keep 35% of their bake, render and roof 85%.
    if(structure) {
        ao=mix(0.6,ao,smoothstep(0.02,0.08,ao));
        baked_ao=ao;
        ao=mix(1.0,ao,tv_is(family,TV_TIMBER) || tv_is(family,TV_MASONRY) ? 0.35 : 0.85);
    }
    vec3 srgb=OUTPUT_IS_SRGB ? base : pow(max(base,vec3(0.0)),vec3(1.0/2.2));
    if(body_fit.w < -90.0) {
        float ash=tv_noise(skin_point.yz*0.16+skin_point.xx*0.06);
        float radius=length(vec2(skin_point.y-body_fit.x,0.75*(skin_point.x-23.0*body_fit.y)))+9.0*(ash-0.5);
        float scorch=1.0-smoothstep(10.0,45.0,radius);
        srgb=mix(srgb*0.86,vec3(0.09,0.072,0.06)+srgb*0.10,scorch);
        srgb+=vec3(0.13,0.061,0.023)*(1.0-smoothstep(0.0,7.0,abs(radius-29.0)))*ash;
    }

    // Material definition from the authored family, never from albedo colour.
    if(tv_is(family,TV_SHEET)) {
        // Galvanised corrugated sheet: a metal, not matte blue-grey paint.
        // Stand-in for an ORM re-bake (authored rough 0.72, metal 0).
        // Dark painted sheet (doors, trim) stays paint.
        float painted=1.0-smoothstep(0.16,0.24,dot(srgb,vec3(0.2126,0.7152,0.0722)));
        metal=max(metal,0.5*(1.0-painted));rough=clamp(rough,0.36,mix(0.52,0.7,painted));
    }
    if(tv_is(family,TV_GLASS))rough=min(rough,0.12);
    // Slate, tile and roofing felt are semi-gloss: they mirror the bright sky.
    if(tv_is(family,TV_ROOF))rough=min(rough,0.40);
    // Stand-in for an albedo re-bake: metallic texels were authored near black
    // (about 40 sRGB), which a metal workflow renders as a dark hole. Lift
    // their reflectance colour to bare-steel level, keeping the authored hue.
    // Only authored vehicle metal is lifted; painted building panels and
    // doors keep their dark authored colour.
    float metal_lum=dot(srgb,vec3(0.2126,0.7152,0.0722));
    srgb=mix(srgb,srgb*clamp(0.50/max(metal_lum,0.02),1.0,3.5),smoothstep(0.45,0.7,orm.b)*(structure ? 0.0 : 1.0));
    if(tv_is(family,TV_PLASTER) || tv_is(family,TV_MASONRY) || tv_is(family,TV_CONCRETE) || tv_is(family,TV_ROOF) || tv_is(family,TV_CLOTH))metal=metal<0.45 ? 0.0 : metal;
    // Dark painted building panels and doors (albedo under about 0.2) are
    // paint, not metal: a metal workflow renders them black in shade.
    if(structure)metal*=smoothstep(0.16,0.24,metal_lum);
    // Texel-locked mineral grain (3-texel period) fades before it can alias.
    float grain_fade=1.0-smoothstep(0.75,1.5,tpp);
    if(grain_fade>0.001 && (structure || tv_is(family,TV_WRECK))) {
        float grain=tv_noise(uv*texels/3.0)-0.5;
        srgb*=1.0+grain*(tv_is(family,TV_PLASTER) ? 0.05 : 0.08)*grain_fade;
    }
    // Worn paint on exposed bevels shows bright bare steel that catches the sun.
    float bevel=length(map.xy)*detail;
    float wear=tv_is(family,TV_PAINT) || tv_is(family,TV_WHEEL) ? smoothstep(0.18,0.55,bevel)*smoothstep(0.55,0.9,ao)*(1.0-smoothstep(0.4,0.9,metal))*0.55 : 0.0;
    // Break up the bevel finish in texture space. At distance converge
    // to the original mean instead of sparkling as the camera moves.
    if(wear>0.0 && grain_fade>0.0) {
        float rubbed=tv_noise(uv*texels/5.0);
        wear*=1.0+0.72*(rubbed-0.5)*grain_fade;
    }
    if(structure) {
        float recess=(1.0-ao)*detail;
        srgb*=mix(vec3(1.0),vec3(0.86,0.9,0.94),recess);
    }
    srgb=mix(srgb,vec3(0.56,0.56,0.54),wear);
    metal=mix(metal,0.9,wear);rough=mix(rough,0.34,wear);

    // Grounding (colour only): dry field dust climbs the running gear and the
    // lowest hull, with damp earth caked into low recesses; walls get a splash
    // plinth. Coverage and silhouette are untouched.
    float vehicle=tv_is(family,TV_PAINT) || tv_is(family,TV_METAL) || tv_is(family,TV_RUBBER) || tv_is(family,TV_TRACK) || tv_is(family,TV_WHEEL) || tv_is(family,TV_WRECK) || tv_is(family,TV_GENERIC) ? 1.0 : 0.0;
    float running=tv_is(family,TV_RUBBER) || tv_is(family,TV_TRACK) || tv_is(family,TV_WHEEL) ? 1.0 : 0.0;
    float wall=tv_is(family,TV_PLASTER) || tv_is(family,TV_MASONRY) || tv_is(family,TV_TIMBER) || tv_is(family,TV_SHEET) || tv_is(family,TV_CONCRETE) ? 1.0 : 0.0;
    float reach=mix(mix(0.0,0.20,vehicle),0.34,running)+wall*0.07;
    if(reach>0.0) {
        float breakup=0.5;
        if(tpp<9.0)breakup=mix(0.5,tv_noise(uv*texels/18.0+vec2(7.3,2.1)),1.0-smoothstep(4.0,9.0,tpp));
        float dust=(1.0-smoothstep(reach*0.25,reach*(0.55+0.75*breakup),h))*smoothstep(-0.6,0.3,normal.z)*(1.0-metal*0.6)*(1.0-0.5*smoothstep(3.0,12.0,tpp));
        srgb=mix(srgb,TV_FIELD_DUST*mix(0.9,1.08,breakup),dust*(0.30+0.16*running));
        float caked=(1.0-smoothstep(0.02,reach*0.6,h))*(1.0-smoothstep(0.25,0.7,ao))*max(running,vehicle*0.5);
        srgb=mix(srgb,TV_CAKED_EARTH,caked*0.55);
        rough=mix(rough,1.0,max(dust,caked)*0.8);
        metal*=1.0-max(dust,caked)*0.8;
    }

    if(body_fit.z>0.0) {
        vec2 q=(skin_point.yz-body_fit.xy)/body_fit.z;
        float r=length(q);
        float footprint=max(length(sx.yz),length(sy.yz))/body_fit.z;
        float visible=1.0-smoothstep(0.09,0.27,footprint);
        if(visible>0.0) {
            bool road=body_fit.w<0.0;
            float lip=road ? 0.565 : 0.835;
            float bowl=smoothstep(0.24,0.38,r)*(1.0-smoothstep(lip-0.14,lip,r));
            float edge=1.0-smoothstep(0.012,0.056,abs(r-lip+0.025));
            float relief=bowl*(-0.33-0.23*q.y)+edge*(0.18+0.15*q.y);
            float fine=1.0-smoothstep(0.035,0.17,footprint);
            if(!road && r>0.25 && r<0.78) {
                float arc=sin(atan(q.y,q.x)*body_fit.w*0.5);
                float pocket=length(vec2((r-0.59)*7.3,arc*1.55));
                float inset=1.0-smoothstep(0.62,1.05,pocket);
                float bevel=1.0-smoothstep(0.0,0.28,abs(pocket-1.05));
                relief+=fine*(0.19*bevel-0.44*inset);
            } else if(road && r>0.6) {
                float ridge=1.0-smoothstep(0.0,0.04,abs(r-0.715));
                relief+=fine*(0.18*ridge-0.18*smoothstep(0.84,0.95,r));
            }
            srgb*=1.0+visible*relief;
        }
    } else if(body_fit.z<0.0) {
        float level=(skin_point.z-body_fit.x)/body_fit.y;
        srgb*=0.59+0.41*smoothstep(0.35,1.38,level);
    }

    // Close-up finish anchored to the authored atlas. Keep fine grain out of
    // insignia and glazing; fade the two scales independently before minification.
    float near_finish=detail*(1.0-combat);
    // Only borrow tonal relief. Keep each livery, flag, face and pane intact.
    if(has_finish && near_finish>0.001 && !tv_is(family,TV_GLASS) && !tv_is(family,TV_MARKING)
            && !tv_is(family,TV_ORGANIC) && !tv_is(family,TV_ROTOR)) {
        bool earthy=running>0.0 || tv_is(family,TV_WRECK) || tv_is(family,TV_GROUND)
                    || tv_is(family,TV_CONCRETE) || tv_is(family,TV_MASONRY);
        float relief=tv_plate(sx,sy,uv*texels,dx*texels,dy*texels,earthy ? 0.5 : 0.0);
        float weight=earthy ? 0.43 : (tv_is(family,TV_CLOTH) ? 0.46 : 0.85);
        float finish_value=relief*weight*near_finish;
        srgb*=1.0+finish_value;
        rough=clamp(rough-0.24*finish_value,0.1,1.0);
    }
    if(near_finish>0.001 && !tv_is(family,TV_MARKING) && !tv_is(family,TV_GLASS)) {
        vec2 texel=uv*texels;
        float patina=tv_noise(texel/29.0+vec2(3.7,1.5))-0.5;
        float tooth=(tv_noise(texel/4.7)-0.5)*(1.0-smoothstep(1.0,2.5,tpp));
        float porous=tv_is(family,TV_WRECK) || tv_is(family,TV_ROOF) || tv_is(family,TV_MASONRY) ? 1.0 : 0.0;
        // Sun and rain leave pale high spots, while fines lodge in the baked
        // recesses. Char and masonry break up more strongly than enamel.
        float exposed=smoothstep(0.35,0.94,baked_ao);
        float relief=patina*(0.135+0.115*porous)+tooth*(0.074+0.07*porous);
        srgb*=1.0+near_finish*(relief-0.085*(1.0-exposed));
        float powder=near_finish*exposed*smoothstep(0.08,0.47,patina+0.25*tooth);
        srgb=mix(srgb,TV_FIELD_DUST,powder*(0.065+0.055*porous)*(1.0-metal));
        rough=clamp(rough+near_finish*(0.14*patina+0.08*tooth),0.12,1.0);
    }

    // Preserve the baked pattern. Tension, chalking and rain staining are
    // different surface responses, all locked to the model rather than view.
    if(near_finish>0.001) {
        vec2 st=uv*texels;
        float wash=tv_noise(st/47.0+vec2(1.1,4.5))-0.5;
        float high=smoothstep(0.42,0.94,baked_ao);
        float bevel_light=smoothstep(0.08,0.46,bevel)*high;
        // Vary reflected light independently of colour. Exposed high spots
        // take a satin polish; porous surfaces retain a broad, soft lobe.
        if(!tv_is(family,TV_GLASS) && !tv_is(family,TV_MARKING)) {
            float polish=tv_is(family,TV_PAINT) || tv_is(family,TV_METAL) ? 0.13 : 0.045;
            float nap=tv_is(family,TV_CLOTH) || tv_is(family,TV_ORGANIC) || structure ? 0.12 : 0.055;
            float finish_delta=nap*(1.0-high)-polish*bevel_light+0.09*wash;
            rough=clamp(rough+near_finish*finish_delta,0.12,1.0);
        }
        if(tv_is(family,TV_CLOTH)) {
            float weave=(tv_noise(st*vec2(0.38,0.095))-0.5)*grain_fade;
            srgb*=1.0+near_finish*(0.18*wash+0.11*weave-0.15*(1.0-high));
            rough=mix(rough,0.87,0.55*near_finish);
        } else if(tv_is(family,TV_RUBBER) || tv_is(family,TV_TRACK) || tv_is(family,TV_WHEEL)) {
            // Dry outer edges, dark recessed rubber and a satin contact band.
            float scuff=near_finish*bevel_light*(0.58+0.52*wash);
            srgb=mix(srgb,vec3(0.49,0.45,0.37),0.24*scuff);
            srgb*=1.0-0.14*near_finish*(1.0-high);
            rough=mix(rough,0.48,scuff);
        } else if(tv_is(family,TV_WRECK)) {
            float bloom=smoothstep(-0.18,0.37,wash+0.18*(1.0-high));
            srgb=mix(srgb,vec3(0.37,0.185,0.088),bloom*near_finish*0.24);
            rough=mix(rough,0.93,bloom*near_finish);
        } else if(structure) {
            float damp=near_finish*(1.0-high)*(0.68+0.58*wash);
            srgb*=vec3(1.0)-vec3(0.23,0.19,0.16)*damp;
            float fibre=tv_is(family,TV_TIMBER) ? tv_noise(st*vec2(0.29,0.023))-0.5 : wash;
            srgb*=1.0+fibre*near_finish*(tv_is(family,TV_TIMBER) ? 0.19*grain_fade : 0.10);
            rough=mix(rough,0.57,damp*0.42);
        } else if(tv_is(family,TV_PAINT) || tv_is(family,TV_METAL)) {
            float sunwash=near_finish*high*(0.5+wash)*smoothstep(-0.25,0.84,face.z);
            srgb=mix(srgb,vec3(0.72,0.70,0.57),sunwash*0.105*(1.0-metal));
            rough=mix(rough,0.35,0.32*bevel_light*near_finish);
        }
    }

    // The two Hind animation frames share one cool, smoked canopy and
    // faded olive/ivory finish. Keep markings and the blue underside clean.
    float aircraft=hind_skin ? 1.0-combat : 0.0;
    if(aircraft>0.0 && tv_is(family,TV_PAINT)) {
        float luma=dot(srgb,vec3(0.213,0.715,0.072));
        vec3 faded=mix(srgb,vec3(luma),0.21)*vec3(0.93,0.96,1.01);
        srgb=mix(srgb,faded,aircraft);
        rough=mix(rough,0.65,0.42*aircraft);
    }
    if(aircraft>0.0 && tv_is(family,TV_GLASS)) {
        float crown=smoothstep(48.0,99.0,skin_point.z);
        vec3 smoked=mix(vec3(0.037,0.071,0.083),vec3(0.096,0.169,0.192),crown);
        srgb=mix(srgb,smoked+0.16*srgb,aircraft);
        metal*=1.0-aircraft;
        rough=mix(rough,0.16,aircraft);
        // Keep the sky highlight continuous over the bows. Reject the
        // analytic approximation on edge-on facets and around the sill.
        vec3 curved=canopy_normal/max(length(canopy_normal),0.000001);
        float agree=smoothstep(0.35,0.85,dot(curved,face));
        float visible=smoothstep(0.0,0.22,dot(curved,eye));
        float bubble=smoothstep(65.0,80.0,skin_point.y)*smoothstep(38.0,57.0,skin_point.z);
        normal=normalize(mix(normal,curved,0.68*aircraft*bubble*agree*visible));
        rough+=0.055*aircraft*(1.0-bubble);
    }

    if(farm_skin && tv_is(family,TV_GROUND) && skin_point.x < -290.0) {
        srgb*=tv_yard_contact(skin_point.xy);
    }
    // Sun-side lift near the camera (HEAD's zenithal sun-fade): upward decks,
    // turret roofs and roofs read sun-bleached; flanks keep full colour.
    float zenith=smoothstep(0.55,0.96,normal.z)*(1.0-combat)*(1.0-metal);
    srgb=mix(srgb,srgb*vec3(1.06,1.055,1.02)+vec3(0.018,0.018,0.014),zenith*0.48);
    // ---- Light transport (linear) ----
    vec3 albedo=pow(clamp(srgb,vec3(0.0),vec3(1.0)),vec3(2.2));
    // Mipmapped normals shorten where detail averages out: widen the lobe
    // (Toksvig), and keep a footprint floor so distant facets cannot glint.
    float a=rough*rough;
    float a2=clamp(a*a+2.0*max(1.0-map_length,0.0)/max(map_length,0.05),0.0,1.0);
    a2=max(a2,smoothstep(1.5,8.0,tpp)*0.45);
    float ndl_raw=dot(normal,TV_SUN_DIR);
    float ndl=max(ndl_raw,0.0);
    float ndv=max(dot(normal,eye),0.04);
    // Undercarriage: the hull and fenders hide sky and sun from the running
    // gear and the belly. Height is the whole-model fraction (0 at the tracks).
    float under=vehicle*(1.0-smoothstep(0.06,0.34,h))*(1.0-max(normal.z,0.0)*0.6);
    float belly=vehicle*smoothstep(0.2,0.8,-normal.z)*(1.0-smoothstep(0.3,0.6,h));
    float hidden=(1.0-under*0.3)*(1.0-belly*0.3);
    // Shaded faces keep their full baked occlusion (the structure softening
    // above is for sunlit walls only). Stand-in for a soot-darkened wreck bake:
    // near the camera, char absorbs part of the sky fill on its shaded side.
    float shade_side=1.0-smoothstep(0.0,0.3,ndl_raw);
    float sky_vis=mix(ao,baked_ao,shade_side)*hidden;
    float soot=(tv_is(family,TV_WRECK) ? 0.4 : 0.0)*shade_side*(1.0-combat);
    sky_vis*=1.0-soot;
    // Baked occlusion also stands in for the missing self-shadow: cavity
    // floors see no sun. Near the camera only true cavities lose the sun, so
    // sunlit decks keep full form; at combat range partly enclosed faces dim
    // too, which keeps a distant actor dark against the meadow.
    // Scenery keeps the near response at any range: only actors need the
    // combat rig (it is never a tactical target and has no readability rule).
    float far=structure ? 0.0 : combat;
    float sun_near=smoothstep(0.0,0.3,ao)*(1.0-under*(0.1+0.3*(1.0-ao)));
    float sun_far=smoothstep(0.0,0.5,ao)*mix(0.85,1.0,ao)*(1.0-under*(0.15+0.45*(1.0-ao)));
    float sun_vis=mix(sun_near,sun_far,far);
    vec3 sun=TV_SUN_TINT*mix(TV_SUN_STRENGTH,TV_FAR_SUN_STRENGTH,far);
    vec3 irradiance=sun*ndl*sun_vis+tv_ambient(normal)*mix(1.0,TV_FAR_AMBIENT_SCALE,far)*sky_vis;
    // Double glazing reflects at two or more interfaces.
    vec3 f0=mix(vec3(tv_is(family,TV_GLASS) ? 0.08 : 0.04),max(albedo,vec3(0.18)),metal);
    vec3 diffuse=albedo*(1.0-metal)*irradiance;
    // GGX sun lobe with Smith-Schlick visibility; zero on unlit faces and in
    // the combat rig, so it is evaluated only where it can contribute.
    vec3 spec=vec3(0.0);
    if(ndl>0.0 && far<1.0) {
        vec3 sum=TV_SUN_DIR+eye;
        vec3 halfway=sum/max(length(sum),0.0001);
        float ndh=max(dot(normal,halfway),0.0);
        float vdh=clamp(dot(eye,halfway),0.0,1.0);
        float denom=ndh*ndh*(a2-1.0)+1.0;
        float distribution=a2/max(3.14159265*denom*denom,0.00001);
        float k=(rough+1.0)*(rough+1.0)*0.125;
        float visibility=1.0/max((ndv*(1.0-k)+k)*(ndl*(1.0-k)+k)*4.0,0.0001);
        float omt=1.0-vdh;
        vec3 fresnel=f0+(1.0-f0)*(omt*omt*omt*omt*omt);
        spec=distribution*visibility*fresnel*sun*ndl*sun_vis;
    }
    // Sky reflection with roughness-aware Fresnel toward the sky at grazing
    // angles; reflections that dip under the face are cut (horizon occlusion).
    vec3 ray=reflect(-eye,normal);
    // Pre-integrated GGX reflectance (Karis 2014 analytic fit): rough paint
    // keeps a faint grazing sheen instead of washing toward the sky, which
    // also keeps distant vehicles, seen almost edge-on, as dark as before.
    vec4 fit=rough*vec4(-1.0,-0.0275,-0.572,0.022)+vec4(1.0,0.0425,1.04,-0.04);
    float fit_a=min(fit.x*fit.x,exp2(-9.28*ndv))*fit.x+fit.y;
    vec3 env_f=f0*(fit.z-1.04*fit_a)+(fit.w+1.04*fit_a);
    float horizon=clamp(1.0+dot(ray,face)*1.5,0.0,1.0);
    float spec_occ=clamp(pow(ndv+ao,exp2(-16.0*rough-1.0))-1.0+ao,0.0,1.0);
    vec3 env=tv_environment(ray,rough)*env_f*horizon*horizon*spec_occ*hidden;
    // Glazing reflects the bright cumulus sky drawn behind the scene, not just
    // its blue average; the interior behind stays dark.
    if(tv_is(family,TV_GLASS)) {
        // A narrow moving sky band above the dark cabin. Fade below the
        // resolution of the glazing; preserve the original distant response.
        float sky_band=smoothstep(-0.07,0.13,ray.z)*(1.0-smoothstep(0.16,0.63,ray.z));
        float pane=aircraft*smoothstep(36.0,62.0,skin_point.z);
        env*=mix(2.4,0.62+0.42*sky_band,aircraft);
        env+=vec3(0.045,0.068,0.084)*sky_band*pane*sky_vis;
        spec*=1.0-0.55*aircraft;
    }
    // A soft grazing nap on canvas and uniforms, matte rubber and char.
    // Modulate by the actual sky exposure so seams and cavities stay dark.
    if(tv_is(family,TV_CLOTH)) {
        float rim=1.0-ndv;
        env+=tv_ambient(normal)*sqrt(albedo)*rim*rim*sky_vis*0.18;
    }
    if(tv_is(family,TV_RUBBER) || tv_is(family,TV_WRECK)) {
        float matte=(1.0-metal)*(1.0-combat);
        env*=1.0-0.28*matte;
        diffuse+=tv_ambient(normal)*albedo*sky_vis*shade_side*matte*0.16;
    }
    vec3 indirect=vec3(0.);
    if(patch_count>0 && far<1.0) {
        vec3 reflected=vec3(0.);
        indirect=surface_return(skin_point,normal,eye,rough,sky_vis,tv_is(family,TV_GLASS),reflected)*(1.-far);
        diffuse*=1.-return_tint.w*0.14*(1.-far);
        diffuse+=albedo*indirect*(1.-metal*0.65);
        env+=reflected*(1.-far);
    }
    env*=1.0-soot;
    // Combat range: a vehicle a few pixels across keeps its HEAD-era dark
    // silhouette. Sub-pixel sheen and glints fade out instead of lifting it
    // toward the meadow (measured on recorded packets, see docs).
    vec3 lit=diffuse+min(spec,vec3(2.5))*(1.0-far)+env*(1.0-far*0.85);
    // Transmitted light and the reflected sky share the same energy budget.
    // The glass remains in the opaque pass; no transparent sorting or new
    // scene actors. Fade subpixel helmets before they start to flicker.
    if(aircraft>0.0 && tv_is(family,TV_GLASS) && skin_point.y>70.0 && dot(cabin_ray,cabin_ray)>0.000001) {
        float transmission=aircraft*smoothstep(0.02,0.36,ndv);
        vec3 interior=tv_cabin(skin_point,normalize(cabin_ray),crew_pose);
        vec3 through=pow(interior,vec3(2.2))*0.91+0.29*env+0.09*min(spec,vec3(1.0));
        through+=indirect*(0.035+interior*0.14);
        lit=mix(lit,through,transmission);
    }
    if(road_window && road_seat.w>0.0 && has_portraits && combat<1.0 && dot(cabin_ray,cabin_ray)>0.000001) {
        vec3 passengers=tv_road_cabin(skin_point,normalize(cabin_ray),crew_pose);
        vec3 through=pow(passengers,vec3(2.2))+0.18*env+0.055*min(spec,vec3(1.0));
        float height=(skin_point.z-road_seat.z)/road_seat.w;
        float reflection=smoothstep(-6.0,16.0,height)+0.38*(1.0-ndv);
        through+=indirect*(0.028+passengers*0.14);
        through+=vec3(0.006,0.011,0.015)*reflection;
        lit=mix(lit,through,(1.0-combat)*smoothstep(0.035,0.32,ndv));
    }
    // Keep the hue and gradients of pale paint, slate and sunlit concrete.
    // The old per-channel shoulder still exceeded white at 1.043 linear.
    // Roll off the peak with unit slope at the knee, leaving midtones alone.
    float peak=max(max(lit.r,lit.g),lit.b);
    float over=max(peak-0.68,0.0);
    if(over>0.0)lit*=(0.68+over/(1.0+over/0.32))/peak;
    vec3 shown=pow(max(lit,vec3(0.0)),vec3(1.0/2.2));
    // Linear light with a tinted sky fill pulls painted colours together; keep
    // camouflage colour separation near the camera (no effect at combat range).
    float painted_colour=(tv_is(family,TV_PAINT) || tv_is(family,TV_CLOTH) || tv_is(family,TV_ROOF) || tv_is(family,TV_MARKING) ? 1.0 : 0.0)*(1.0-combat);
    float grey=dot(shown,vec3(0.2126,0.7152,0.0722));
    // Spend only available headroom on chroma, including warm pale cloth.
    float headroom=1.0-max(max(shown.r,shown.g),shown.b);
    // Ease into the ceiling. Clamping the boost to the full budget snapped
    // the brightest channel of every saturated highlight to exactly white.
    float target=0.35*painted_colour;
    float demand=target*max(1.0-headroom-grey,0.0);
    float boost=target*headroom/max(headroom+demand,0.0001);
    shown=max(shown+(shown-vec3(grey))*boost,vec3(0.0));
    if(open_wreck) {
        float char_mask=1.0-smoothstep(17.0,35.0,length(skin_point.xy)+9.0*(tv_noise(skin_point.xy*0.24)-0.5));
        shown=mix(shown,shown*0.12+vec3(0.055,0.035,0.023),char_mask);
    }
    return OUTPUT_IS_SRGB ? shown : pow(shown,vec3(2.2));
}
