shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled;
#include "res://scripts/pc_tactical_light.gdshaderinc"
// Tactical screen-space light trace pass. Rendered at half resolution into
// light_view and depth-aware bilaterally upsampled by pc_tactical_light_upsample.gdshader.
// Only source terrain pixels (and the original ground background) receive it.
// Only visible depth can occlude the sun: the source-depth target holds the
// painter-visible original surface at each pixel, so an actor the original
// hid contributes nothing. Visible actors cast (Nell, 2 November 2026) but
// are never darkened themselves.
uniform sampler2D source_depth : filter_nearest, repeat_disable;
uniform vec2 source_origin;
uniform vec2 source_dimensions = vec2(1.0);
uniform vec2 source_center;
uniform float source_focal_pixels = 192.0;
uniform mat3 camera_to_local;
uniform float eye_height = 0.0;
// Source-world camera position (raw units): anchors the static cloud field.
uniform vec3 world_origin = vec3(0.0);

const int LIGHT_STEPS=40;
const float LIGHT_REACH=2400.0;
const int LIGHT_AO_SAMPLES=12;
const float LIGHT_AO_RADIUS=168.0;
// Full sun loss: rich cool European open-sky shadow blue replaces direct sun.
const vec3 LIGHT_SHADE=vec3(0.52,0.620,0.810);
const float LIGHT_AO=0.66;
// Large-scale sky visibility on sloped terrain: steep faces lose open sky
// toward their foot, so hills settle into the ground; flat ground is exact.
const float LIGHT_RELIEF=0.38;
const float LIGHT_RELIEF_HEIGHT=900.0;
// Static cloud shadow (Nell, 2 November 2026): a world-anchored field at a
// fixed cloud height, projected down the sun. No clock, so it never drifts.
const float CLOUD_HEIGHT=9000.0;
const float CLOUD_SCALE=5200.0;
const float CLOUD_STRENGTH=0.68;
const mat2 CLOUD_ROT1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
const mat2 CLOUD_ROT2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));

varying flat vec3 sun_camera;
varying flat vec3 sun_world_dir;
varying flat vec3 up_camera;

void vertex() {
    POSITION=vec4(VERTEX.xy,0.0,1.0);
    // Source camera frame: x right, y forward, z up (raw source units).
    mat3 to_camera=inverse(camera_to_local);
    vec3 sun=normalize(TACTICAL_LIGHT_SUN);
    sun_world_dir=sun;
    sun_camera=normalize(to_camera*vec3(sun.x,-sun.y,sun.z));
    up_camera=normalize(to_camera*vec3(0.0,0.0,1.0));
}

vec3 light_ray(vec2 uv) {
    vec2 s=source_origin+uv*source_dimensions;
    return vec3((s.x-source_center.x)/source_focal_pixels,1.0,(source_center.y-s.y)/source_focal_pixels);
}

vec2 light_project(vec3 p) {
    vec2 s=source_center+vec2(p.x,-p.z)*source_focal_pixels/p.y;
    return (s-source_origin)/source_dimensions;
}

// x: forward depth (raw units). y: 0 nothing usable (sky, sprite, round
// command), 1 static scenery, 2 source terrain, 3 actor, 4 original ground
// background (z=0). Receivers are 2 and 4; casters are 1, 2 and 3.
vec2 light_surface(vec2 uv) {
    vec4 encoded=texture(source_depth,uv);
    if (encoded.a<0.5) {
        float down=-(camera_to_local*light_ray(uv)).z;
        return down>0.00001 && eye_height>0.0 ? vec2(eye_height/down,4.0) : vec2(0.0);
    }
    return light_depth_decode(round(encoded.rgb*255.0));
}

// Fast caster-only lookup for shadow and AO loops: sky and ground-plane
// misses (encoded.a < 0.5) can never cast, skipping camera_to_local*light_ray.
vec2 light_caster_surface(vec2 uv) {
    vec4 encoded=texture(source_depth,uv);
    if (encoded.a<0.5) return vec2(0.0);
    return light_depth_decode(round(encoded.rgb*255.0));
}

bool light_receiver(float kind) { return abs(kind-2.0)<0.5 || abs(kind-4.0)<0.5; }
bool light_caster(float kind) { return kind>0.5 && kind<3.5; }

float cloud_hash(vec2 cell) {
    vec3 p=fract(vec3(cell.xyx)*vec3(0.1031,0.1030,0.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
float cloud_noise(vec2 p) {
    vec2 i=floor(p);
    vec2 f=fract(p);
    vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);
    return mix(mix(cloud_hash(i),cloud_hash(i+vec2(1.0,0.0)),u.x),
               mix(cloud_hash(i+vec2(0.0,1.0)),cloud_hash(i+vec2(1.0,1.0)),u.x),u.y);
}
// Fraction of sun an organic domain-warped cumulus cloud removes at a ground point.
float cloud_cover(vec3 world, vec3 sun, float distance) {
    if (sun.z<0.05) return 0.0;
    vec2 at=(world.xy+sun.xy*(CLOUD_HEIGHT-world.z)/sun.z)/CLOUD_SCALE;
    vec2 warp=vec2(cloud_noise(at*0.9+vec2(3.1,8.7)),cloud_noise(at*0.9+vec2(14.3,2.5)))-0.5;
    vec2 aw=at+warp*0.44;
    float field=cloud_noise(aw)*0.48+cloud_noise((CLOUD_ROT1*aw)*2.08+vec2(17.1,3.7))*0.28+cloud_noise((CLOUD_ROT2*aw)*4.25+vec2(-5.3,11.9))*0.16+cloud_noise((CLOUD_ROT1*aw)*8.4+vec2(9.2,-14.6))*0.08;
    // Edges widen with distance so far patches stay soft rather than shimmer.
    float edge=0.072+distance/110000.0;
    return smoothstep(0.54-edge,0.54+edge,field);
}

// Neighbour difference along one screen axis, preferring the side on the same
// surface (smaller depth step) so polygon edges do not bend the normal.
vec3 light_tangent(vec2 uv, vec2 step, vec3 point, float depth) {
    bool a_in=all(greaterThanEqual(uv-step,vec2(0.0)));
    bool b_in=all(lessThan(uv+step,vec2(1.0)));
    vec2 a=a_in ? light_surface(uv-step) : vec2(0.0);
    vec2 b=b_in ? light_surface(uv+step) : vec2(0.0);
    bool a_ok=a_in && light_receiver(a.y);
    bool b_ok=b_in && light_receiver(b.y);
    bool use_a=a_ok && (!b_ok || abs(a.x-depth)<abs(b.x-depth));
    if (use_a) return point-light_ray(uv-step)*a.x;
    if (b_ok) return light_ray(uv+step)*b.x-point;
    return vec3(0.0);
}

void fragment() {
    vec2 depth_size=vec2(textureSize(source_depth,0));
    vec2 texel=1.0/depth_size;
    // Quantize in half-res cell coordinates so float32 rounding never flips
    // full-res depth lookups across integer texel boundaries.
    vec2 cell=floor(SCREEN_UV*vec2(VIEWPORT_SIZE));
    vec2 uv=(min(cell*2.0+vec2(1.0),depth_size-vec2(1.0))+vec2(0.5))*texel;
    vec2 here=light_surface(uv);
    if (!light_receiver(here.y)) {
        // Check the remaining 3 pixels of this half-res cell's 2x2 full-res
        // footprint so terrain next to a caster silhouette keeps its own cell.
        vec2 offsets[3]=vec2[3](vec2(-1.0,0.0),vec2(0.0,-1.0),vec2(-1.0,-1.0));
        bool found=false;
        for (int j=0;j<3;j++) {
            vec2 probe_uv=clamp(uv+offsets[j]*texel,texel*0.5,vec2(1.0)-texel*0.5);
            vec2 probe=light_surface(probe_uv);
            if (light_receiver(probe.y)) {
                uv=probe_uv;
                here=probe;
                found=true;
                break;
            }
        }
        if (!found) discard;
    }
    vec3 point=light_ray(uv)*here.x;
    float distance=length(point);
    float far_fade=1.0-smoothstep(9000.0,24000.0,distance);
    float cloud_fade=1.0-smoothstep(40000.0,110000.0,distance);
    vec3 local=camera_to_local*point;
    float cloud=cloud_fade>0.0 ? cloud_cover(world_origin+vec3(local.x,-local.y,local.z),sun_world_dir,distance)*cloud_fade : 0.0;
    if (far_fade<=0.0 && cloud<=0.0) {
        ALBEDO=light_output(vec3(1.0));
    } else {
        vec3 normal=up_camera;
        if (abs(here.y-2.0)<0.5 && far_fade>0.0) {
            vec3 across=light_tangent(uv,vec2(texel.x,0.0),point,here.x);
            vec3 down=light_tangent(uv,vec2(0.0,texel.y),point,here.x);
            vec3 face=cross(across,down);
            if (dot(face,face)>0.00000001) {
                normal=normalize(face);
                if (dot(normal,point)>0.0) normal=-normal;
            }
        }
        // Faces turned from the sun lose it entirely (attached shadow).
        float attached=1.0-smoothstep(-0.08,0.28,dot(normal,sun_camera));
        float noise=light_noise(FRAGCOORD.xy);

        // Cast shadow: near-dense 40-step march toward the sun over visible static
        // and actor depth so trees, tanks, buildings, and bridges cast real, crisp
        // European afternoon shadows with natural distance penumbra softening.
        float shadow=0.0;
        if (attached<0.999 && far_fade>0.0) {
            for (int i=0;i<LIGHT_STEPS;i++) {
                float f=(float(i)+noise)/float(LIGHT_STEPS);
                float t=3.0+LIGHT_REACH*pow(f,2.35);
                vec3 q=point+sun_camera*t;
                if (q.y<16.0) break;
                vec2 at=light_project(q);
                if (any(lessThan(at,vec2(0.0))) || any(greaterThan(at,vec2(1.0)))) break;
                vec2 hit=light_caster_surface(at);
                if (!light_caster(hit.y)) continue;
                float delta=q.y-hit.x;
                float bias=3.0+q.y*0.0018;
                // Terrain masses are solid; trees, buildings and vehicles thinner.
                float thickness=abs(hit.y-2.0)<0.5 ? 900.0+t : 185.0+0.55*t;
                float occluded=smoothstep(bias,bias*2.6,delta)*(1.0-smoothstep(thickness*0.72,thickness,delta));
                occluded*=1.0-smoothstep(0.58,1.0,f);
                shadow=1.0-(1.0-shadow)*(1.0-0.86*occluded);
                if (shadow>0.96) break;
            }
        }

        // Contact occlusion (McGuire et al. 2011 estimator) from visible scenery
        // and actors; the ground plane itself adds nothing.
        float occlusion=0.0;
        float focal_view=source_focal_pixels*depth_size.x/source_dimensions.x;
        float radius_px=LIGHT_AO_RADIUS*focal_view/max(point.y,1.0);
        if (radius_px>1.5 && far_fade>0.0) {
            float sum=0.0;
            float reach_px=min(radius_px,64.0);
            float base_angle=noise*2.39996323;
            vec2 dir=vec2(cos(base_angle),sin(base_angle));
            const float GA_C=-0.737368878;
            const float GA_S=0.675490294;
            for (int k=0;k<LIGHT_AO_SAMPLES;k++) {
                float reach=sqrt((float(k)+0.5)/float(LIGHT_AO_SAMPLES))*reach_px;
                vec2 at=uv+dir*reach*texel;
                dir=vec2(dir.x*GA_C-dir.y*GA_S,dir.x*GA_S+dir.y*GA_C);
                if (any(lessThan(at,vec2(0.0))) || any(greaterThan(at,vec2(1.0)))) continue;
                vec2 other=light_caster_surface(at);
                if (!light_caster(other.y)) continue;
                vec3 v=light_ray(at)*other.x-point;
                float vv=dot(v,v);
                if (vv>LIGHT_AO_RADIUS*LIGHT_AO_RADIUS*4.0) continue;
                sum+=max(dot(v,normal)-point.y*0.003,0.0)/(vv+LIGHT_AO_RADIUS*LIGHT_AO_RADIUS*0.01);
            }
            occlusion=clamp(sum*LIGHT_AO_RADIUS*1.2/float(LIGHT_AO_SAMPLES),0.0,1.0)*smoothstep(1.5,4.0,radius_px);
        }

        float slope=1.0-clamp(dot(normal,up_camera),0.0,1.0);
        float height=max(eye_height+dot(point,up_camera),0.0);
        float relief=smoothstep(0.02,0.25,slope)*(1.0-smoothstep(0.0,LIGHT_RELIEF_HEIGHT,height));

        // Local sun loss fades with range; a cloud removes sun independently, and
        // never darkens ground that is already in shadow a second time.
        float sun_lost=1.0-(1.0-attached)*(1.0-shadow);
        sun_lost=1.0-(1.0-sun_lost*far_fade)*(1.0-CLOUD_STRENGTH*cloud);
        vec3 shade=mix(vec3(1.0),LIGHT_SHADE,sun_lost);
        shade*=mix(vec3(1.0),(1.0-LIGHT_AO*occlusion)*(1.0-LIGHT_RELIEF*relief*vec3(1.02,0.965,0.875)),far_fade);
        shade=clamp(shade,vec3(0.5),vec3(1.0));
        ALBEDO=light_output(shade);
    }
}
