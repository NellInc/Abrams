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
// Validated sun-view cascades (pc_tactical_sun.gdshader). Each texel holds
// the sun-ward depth of the nearest caster whose screen projection it owns.
uniform sampler2D sun_map0 : filter_nearest, repeat_disable;
uniform sampler2D sun_map1 : filter_nearest, repeat_disable;
uniform bool sun_ready = false;
// 1: sun-view cascades. 0: the previous screen-space march (A/B only).
uniform int shadow_mode = 1;
uniform vec3 sun_axis = vec3(0.0, 0.0, 1.0);
uniform vec3 sun_centre0;
uniform vec3 sun_u0;
uniform vec3 sun_v0;
uniform float sun_range0 = 1.0;
uniform float sun_texel0 = 1.0;
uniform vec3 sun_centre1;
uniform vec3 sun_u1;
uniform vec3 sun_v1;
uniform float sun_range1 = 1.0;
uniform float sun_texel1 = 1.0;

const int LIGHT_STEPS=40;
const float LIGHT_REACH=2400.0;
const int LIGHT_AO_SAMPLES=12;
const float LIGHT_AO_RADIUS=168.0;
// Full sun loss: a faintly cool grey of the same luminance (0.62 of sun)
// replaces direct sun. Saturation 0.03 (was 0.36 with (0.52,0.62,0.81), which
// turned grey roads blue and meadow teal); measured meadow hue in full shade
// stays within 10 degrees of sunlit. A uniform so captures can compare values.
uniform vec3 light_shade = vec3(0.612,0.621,0.632);
// Ground inside wholly refined vehicles' source silhouettes (see
// pc_tactical_light_gap.gdshader): those cells are lit as ground.
uniform sampler2D source_ownership : filter_nearest, repeat_disable;
uniform sampler2D refined_owners : filter_nearest, repeat_disable;
uniform bool gap_ready = false;
// 1 when the pass's sky is the deeper MASS DESTRUCTION sky (colour 4), whose
// cumulus are fewer and smaller (tactical_cloud_palette).
uniform float tactical_sky_cobalt = 0.0;
const float LIGHT_AO=0.66;
// Large-scale sky visibility on sloped terrain: steep faces lose open sky
// toward their foot, so hills settle into the ground; flat ground is exact.
const float LIGHT_RELIEF=0.38;
const float LIGHT_RELIEF_HEIGHT=900.0;
// Static cloud shadow (Nell, 2 November 2026): a world-anchored field at a
// fixed cloud height, projected down the sun. No clock, so it never drifts.
const float CLOUD_HEIGHT=9000.0;
// A uniform so the startup prewarm can isolate the cast-shadow branch.
uniform float cloud_strength = 0.68;
const mat2 CLOUD_ROT1=mat2(vec2(0.8,0.6),vec2(-0.6,0.8));
const mat2 CLOUD_ROT2=mat2(vec2(0.28,0.96),vec2(-0.96,0.28));
// Penumbra radius per raw unit of caster-to-receiver sun distance (about
// 2.5 degrees of apparent sun, softer than the real 0.53 for a painted look),
// the blocker search radius, and the filter taps. The kernel is fixed in
// shadow-texel space: no per-pixel rotation, so no stipple.
const float SUN_PENUMBRA=0.022;
const float SUN_SEARCH=16.0;
const float SUN_MAX_RADIUS=9.0;
const int SUN_TAPS=12;
// Sun-ward receiver offset for tree cells (raw units). The source tree is a
// 320 x 480 solid whose sun-side faces would shade its far side; the crown
// art carries its own form shading, so casters this close are ignored.
const float TREE_SELF=420.0;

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
// background (z=0), 5 tree. Receivers here are 2 and 4, plus tree cells whose
// footprint holds no terrain (cloud and cast shadow only); casters are 1, 2,
// 3 and 5.
bool refined_gap(vec2 uv) {
    vec4 owner=texture(source_ownership,uv);
    if (owner.a<0.5 || abs(round(owner.b*255.0)-8.0)>0.5) return false;
    int id=int(round(owner.r*255.0)+256.0*round(owner.g*255.0));
    ivec2 table=textureSize(refined_owners,0);
    if (id<1 || id>=table.x*table.y) return false;
    return texelFetch(refined_owners,ivec2(id%table.x,id/table.x),0).r>0.5;
}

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

// Sun-ward depth (raw, relative to the cascade centre) of the validated
// caster at a texel; a large negative value where nothing casts.
float sun_caster(sampler2D map, ivec2 texel, ivec2 size, float range) {
    vec4 encoded=texelFetch(map,clamp(texel,ivec2(0),size-ivec2(1)),0);
    if (encoded.a<0.5) return -1.0e9;
    return (tactical_sun_decode(round(encoded.rgb*255.0))*2.0-1.0)*range;
}

// Bilinearly weighted depth comparison of the four texels around st.
float sun_occluded(sampler2D map, vec2 st, ivec2 size, float receiver, float bias, float range) {
    vec2 f=st-vec2(0.5);
    vec2 i=floor(f);
    vec2 w=f-i;
    ivec2 b=ivec2(i);
    float a=step(bias,sun_caster(map,b,size,range)-receiver);
    float c=step(bias,sun_caster(map,b+ivec2(1,0),size,range)-receiver);
    float d=step(bias,sun_caster(map,b+ivec2(0,1),size,range)-receiver);
    float e=step(bias,sun_caster(map,b+ivec2(1,1),size,range)-receiver);
    return mix(mix(a,c,w.x),mix(d,e,w.x),w.y);
}

// Percentage-closer soft shadow in one cascade: a blocker search sets the
// penumbra from the mean caster distance, then a fixed 12-tap disk filters.
float sun_cascade_shadow(sampler2D map, vec3 p, vec3 centre, vec3 axis_u, vec3 axis_v, float range, float texel) {
    ivec2 size=textureSize(map,0);
    vec3 d=p-centre;
    vec2 st=(vec2(0.5)+vec2(dot(d,axis_u),dot(d,axis_v)))*vec2(size);
    float receiver=dot(d,sun_axis);
    float bias=1.5+texel*1.5;
    float search=SUN_SEARCH/texel+1.0;
    float blockers=0.0;
    float count=0.0;
    for (int k=0;k<9;k++) {
        float r=k==0 ? 0.0 : sqrt((float(k)-0.5)/8.0)*search;
        float a=float(k)*2.39996323;
        float gap=sun_caster(map,ivec2(floor(st+r*vec2(cos(a),sin(a)))),size,range)-receiver;
        if (gap>bias) { blockers+=gap; count+=1.0; }
    }
    if (count<0.5) return 0.0;
    float radius=min(SUN_PENUMBRA*blockers/count/texel,SUN_MAX_RADIUS);
    if (radius<0.6) return sun_occluded(map,st,size,receiver,bias,range);
    float sum=0.0;
    for (int k=0;k<SUN_TAPS;k++) {
        float r=sqrt((float(k)+0.5)/float(SUN_TAPS))*radius;
        float a=float(k)*2.39996323;
        sum+=sun_occluded(map,st+r*vec2(cos(a),sin(a)),size,receiver,bias,range);
    }
    return sum/float(SUN_TAPS);
}

// Cascade 0 near, cascade 1 to the far fade, blended across a band at
// cascade 0's border. Receivers are offset one texel along their normal.
float sun_shadow(vec3 p, vec3 n) {
    vec3 d0=p-sun_centre0;
    vec2 uv0=vec2(0.5)+vec2(dot(d0,sun_u0),dot(d0,sun_v0));
    float edge0=min(min(uv0.x,uv0.y),min(1.0-uv0.x,1.0-uv0.y));
    float far=0.0;
    if (edge0<0.06) {
        vec3 d1=p-sun_centre1;
        vec2 uv1=vec2(0.5)+vec2(dot(d1,sun_u1),dot(d1,sun_v1));
        float edge1=min(min(uv1.x,uv1.y),min(1.0-uv1.x,1.0-uv1.y));
        if (edge1>0.005) far=sun_cascade_shadow(sun_map1,p+n*sun_texel1,sun_centre1,sun_u1,sun_v1,sun_range1,sun_texel1)*smoothstep(0.005,0.03,edge1);
    }
    if (edge0<=0.02) return far;
    float near=sun_cascade_shadow(sun_map0,p+n*sun_texel0,sun_centre0,sun_u0,sun_v0,sun_range0,sun_texel0);
    return mix(far,near,smoothstep(0.02,0.06,edge0));
}

bool light_receiver(float kind) { return abs(kind-2.0)<0.5 || abs(kind-4.0)<0.5; }
bool light_caster(float kind) { return (kind>0.5 && kind<3.5) || kind>4.5; }

// tactical_polish_hash (Sky lane).
float sky_hash(vec2 p) {
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}
// Keep sky_noise and the octave constants in step with the Sky lane's copy.
float sky_noise(vec2 p) {
    vec2 i=floor(p);
    vec2 f=fract(p);
    vec2 u=f*f*f*(f*(f*6.0-15.0)+10.0);
    return mix(mix(sky_hash(i),sky_hash(i+vec2(1.0,0.0)),u.x),
               mix(sky_hash(i+vec2(0.0,1.0)),sky_hash(i+vec2(1.0,1.0)),u.x),u.y);
}
// Fraction of sun the Tactical sky's cumulus removes at a ground point. The
// sky draws its clouds in view-direction space (pc_tactical_polish.gdshaderinc,
// tactical_polish_sky_clouds_palette), so they never parallax. Projecting that
// direction field down the sun (a layer CLOUD_HEIGHT above the eye) would pair
// each cloud with its shadow, but from a 40 to 70 unit eye a cloud low enough
// to be in frame drops its shadow 0.4 to 3.7 screen px under the horizon, and
// the field would slide over the ground with the tank. Instead this is the
// same density, threshold and scale on a world-anchored layer at
// CLOUD_HEIGHT, projected down the same fixed sun the sky draws, so shadows
// stay put as the tank drives while cover, cloud size and the deeper sky's
// sparser cumulus agree with what is drawn overhead.
float cloud_cover(vec3 world, vec3 sun, float distance) {
    if (sun.z<0.05) return 0.0;
    float threshold=mix(0.19,0.29,tactical_sky_cobalt);
    float scale=mix(2.4,3.1,tactical_sky_cobalt);
    vec2 q=(world.xy+sun.xy*(CLOUD_HEIGHT-world.z)/sun.z)*scale/(1.09*CLOUD_HEIGHT);
    float cover=sky_noise(q*0.23+vec2(3.7,8.1));
    float warp=sky_noise(CLOUD_ROT2*q*0.61+vec2(12.3,4.4));
    vec2 warped=q+(vec2(cover,warp)-0.5)*0.35;
    float density=(cover-0.5)*0.70+(sky_noise(warped+vec2(1.3,7.9))-0.5)*0.50;
    density+=(abs(sky_noise(CLOUD_ROT1*warped*2.03+vec2(5.1,2.3))-0.5)*2.0-0.35)*0.15;
    // The sky's visible edge spans about 0.09 of density; far patches widen
    // further so they stay soft rather than shimmer.
    float edge=0.05+distance/110000.0;
    return smoothstep(threshold-edge,threshold+0.09+edge,density);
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
    // Ground seen where a refined model leaves its source silhouette: the
    // object in front is not beside that ground, so no contact term.
    bool behind_object=false;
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
        if (!found && gap_ready && refined_gap(uv)) {
            // Ground behind a wholly refined vehicle. Terrain just above the
            // silhouette (a hillside behind it) wins when it is nearer than
            // the ground plane along this ray, or the ray never meets the
            // plane; the cell then takes that terrain pixel's light, so the
            // shade continues across the silhouette edge. Otherwise the
            // ground plane along this ray within the near field.
            float down=-(camera_to_local*light_ray(uv)).z;
            float plane=down>0.00001 && eye_height>0.0 ? eye_height/down : -1.0;
            for (int k=1;k<=24 && !found;k++) {
                vec2 probe_uv=uv-vec2(0.0,float(k)*texel.y);
                if (probe_uv.y<0.0) break;
                vec2 probe=light_surface(probe_uv);
                if (abs(probe.y-2.0)<0.5) {
                    if (plane<0.0 || probe.x<plane) { uv=probe_uv; here=probe; found=true; }
                    break;
                }
                if (probe.y<0.5) break;
            }
            // Near the horizon the plane is a guess (a hill may stand behind
            // the vehicle beyond the probe's reach); leave those cells unlit
            // so the gap pass takes the nearest visible ground's light.
            // A narrow silhouette margin: the visible ground just beside it on
            // the same row (same surface, so continuous with it). Its cast and
            // cloud shade carry over, but not its contact occlusion, which
            // belongs to that pixel's own position (at a wall's foot it would
            // print a dark stub into the silhouette's base row).
            for (int k=1;k<=12 && !found;k++) {
                for (int side=0;side<2 && !found;side++) {
                    vec2 probe_uv=uv+vec2((side==0 ? -2.0 : 2.0)*float(k)*texel.x,0.0);
                    if (probe_uv.x<0.0 || probe_uv.x>1.0) continue;
                    vec2 probe=light_surface(probe_uv);
                    if (light_receiver(probe.y) && !refined_gap(probe_uv)) { uv=probe_uv; here=probe; found=true; behind_object=true; }
                }
            }
            if (!found && plane>0.0 && plane<9000.0) { here=vec2(plane,4.0); found=true; behind_object=true; }
        }
        // A tree polygon cell with no terrain in its footprint: the tree takes
        // its own cloud and cast shadow at its own point (below).
        if (!found && abs(here.y-5.0)<0.5) found=true;
        if (!found) discard;
    }
    bool tree=abs(here.y-5.0)<0.5;
    vec3 point=light_ray(uv)*here.x;
    float distance=length(point);
    float far_fade=1.0-smoothstep(9000.0,24000.0,distance);
    float cloud_fade=1.0-smoothstep(40000.0,110000.0,distance);
    vec3 local=camera_to_local*point;
    float cloud=cloud_fade>0.0 ? cloud_cover(world_origin+vec3(local.x,-local.y,local.z),sun_world_dir,distance)*cloud_fade : 0.0;
    if (far_fade<=0.0 && cloud<=0.0) {
        ALBEDO=light_output(vec3(1.0));
    } else if (tree) {
        // Tree receiver: cloud and cast shadow only. The crown art carries its
        // own form shading, so no attached, contact or relief terms. The
        // receiver is moved TREE_SELF toward the sun so the tree's own source
        // polygon (a caster in the sun view) never shadows itself.
        float shadow=far_fade>0.0 && shadow_mode==1 && sun_ready ? sun_shadow(point+sun_camera*TREE_SELF,vec3(0.0)) : 0.0;
        float sun_lost=1.0-(1.0-shadow*far_fade)*(1.0-cloud_strength*cloud);
        ALBEDO=light_output(clamp(mix(vec3(1.0),light_shade,sun_lost),vec3(0.5),vec3(1.0)));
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

        // Cast shadow: the validated sun-view cascades (default), or the previous
        // 40-step screen-space march over visible depth (shadow_mode 0, A/B).
        float shadow=0.0;
        if (attached<0.999 && far_fade>0.0 && shadow_mode==1 && sun_ready) {
            shadow=sun_shadow(point,normal);
        } else if (attached<0.999 && far_fade>0.0 && shadow_mode==0) {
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
        if (radius_px>1.5 && far_fade>0.0 && !behind_object) {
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
        sun_lost=1.0-(1.0-sun_lost*far_fade)*(1.0-cloud_strength*cloud);
        vec3 shade=mix(vec3(1.0),light_shade,sun_lost);
        shade*=mix(vec3(1.0),(1.0-LIGHT_AO*occlusion)*(1.0-LIGHT_RELIEF*relief*vec3(1.02,0.965,0.875)),far_fade);
        shade=clamp(shade,vec3(0.5),vec3(1.0));
        ALBEDO=light_output(shade);
    }
}
