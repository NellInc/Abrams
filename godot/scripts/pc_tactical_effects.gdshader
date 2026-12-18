shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled;
uniform sampler2D source_ownership : filter_nearest, repeat_disable;
uniform sampler2D allowed_terrain : filter_nearest, repeat_disable;
uniform sampler2D roots : filter_nearest, repeat_disable;
uniform float owner_count;
uniform float root_width;
uniform float dynamics_time=-1.0;
uniform float plume_phase=0.0;
uniform vec3 plume_sun=vec3(-0.58,-0.74,0.34);
uniform vec3 plume_world_up=vec3(0.0,0.0,1.0);
uniform vec4 plume_projection=vec4(1.0,1.0,-0.5,0.5);
varying flat vec4 emitter;
varying flat vec4 anchor;
varying flat float confined;
varying flat float extent;
varying flat vec3 plume_frame;
varying flat float debris_seen;
#include "res://scripts/pc_shader_math.gdshaderinc"
#include "res://scripts/pc_tactical_effect_finish.gdshaderinc"
float hash(vec2 p) { return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453); }
float noise(vec2 p) {
    vec2 c=floor(p);vec2 f=fract(p);f=f*f*(3.0-2.0*f);
    return mix(mix(hash(c),hash(c+vec2(1.0,0.0)),f.x),mix(hash(c+vec2(0.0,1.0)),hash(c+vec2(1.0)),f.x),f.y);
}
// The animated colour field's existing four corner hashes also supply its
// analytic slope. No extra noise samples or post-discard screen derivatives.
vec3 noise_slope(vec2 p) {
    vec2 cell=floor(p);vec2 f=fract(p);
    vec2 df=6.0*f*(1.0-f);f=f*f*(3.0-2.0*f);
    float a=hash(cell);float b=hash(cell+vec2(1.0,0.0));
    float c=hash(cell+vec2(0.0,1.0));float d=hash(cell+vec2(1.0));
    return vec3(mix(mix(a,b,f.x),mix(c,d,f.x),f.y),
                mix(b-a,d-c,f.y)*df.x,mix(c-a,d-b,f.x)*df.y);
}
vec3 plume_billow(vec2 p,float phase,float seed) {
    vec2 angles=phase+p.yx*vec2(1.8,1.5);
    vec2 flow=vec2(sin(angles.x),cos(angles.y))*0.22;
    vec3 field=noise_slope(p*3.0+seed*7.0+flow);
    // Warp Jacobian: derivatives remain in the plume's right/down frame.
    return vec3(field.x,3.0*field.y-0.33*sin(angles.y)*field.z,
                        3.0*field.z+0.396*cos(angles.x)*field.y);
}
float owner_at(vec2 uv) {
    if (any(lessThan(uv,vec2(0.0))) || any(greaterThanEqual(uv,vec2(1.0)))) return -1.0;
    vec2 id=round(textureLod(source_ownership,uv,0.0).rg*255.0);
    return id.x+256.0*id.y;
}
vec3 plume_frame_at(vec2 root) {
    // Perspective-project world-up at the observed root, including off-centre
    // emitters in a pitched sight. The whole puff shares this tangent frame.
    vec2 ray=vec2(root.x*plume_projection.x+plume_projection.z,
                  plume_projection.w-root.y*plume_projection.y);
    vec2 up=vec2(plume_world_up.x-ray.x*plume_world_up.y,
                 -plume_world_up.z+ray.y*plume_world_up.y);
    float magnitude=length(up);
    if(magnitude<0.00001)return vec3(0.0,-1.0,0.0);
    return vec3(up/magnitude,smoothstep(0.02,0.20,magnitude));
}
#include "res://scripts/vehicle_breakup.gdshaderinc"
// Tactical puff colour only. The shared source-sprite finish stays byte-exact.
// Reuse the incumbent density and footprint, preserving every mask and alpha.
vec3 tactical_particle_volume(vec3 colour, vec2 q, float density, float kind, vec2 fold_light) {
    float dome=sqrt(max(1.0-clamp(dot(q,q),0.0,1.0),0.0));
    float crown=clamp(0.5-q.y*0.38-q.x*0.22,0.0,1.0);
    float lower=smoothstep(0.05,0.75,q.y)*(0.35+0.65*dome);
    float shoulder=dome*(1.0-dome)*4.0*crown;
    float core=clamp(density,0.0,1.0);
    // Broad upper shoulders and lower folds survive tiny projected footprints.
    // Fine structure already fades through the incumbent filtered noise field.
    colour*=1.0-lower*core*0.11+shoulder*0.075;
    if(kind>1.5 && kind<3.5) {
        // Subdued amber motor shoulders, with the existing hot core retained.
        colour*=mix(vec3(1.0),vec3(1.0,0.96,0.90),dome*0.48);
    } else {
        // Cool dense folds and warm sunlit rims give real volumetric smoke depth.
        float cool=core*(1.0-crown)*0.72;
        colour*=mix(vec3(1.02,1.005,0.975),vec3(0.955,0.985,1.035),cool);
        // The visible hemisphere receives the same world-fixed sun as armour.
        // Lighting changes RGB only, including the thin, backlit shoulders.
        vec3 normal=normalize(vec3(q*0.80-fold_light*1.25,max(dome,0.12)));
        float direct=max(dot(normal,plume_sun),0.0);
        float back=max(-plume_sun.z,0.0);
        float edge=max(1.0-dome,0.0);
        float rim=edge*edge*(1.0-core*0.75)*(0.35+0.65*back);
        vec3 fill=mix(vec3(0.83,0.905,1.045),vec3(1.13,1.075,0.945),direct);
        colour=colour*fill+vec3(0.115,0.098,0.064)*rim;
    }
    return clamp(colour,vec3(0.0),vec3(1.0));
}

void vertex() {
    // UV2.x: puff index; its fraction carries a kill burst's wreck extent
    // (wreck radius over burst radius, halved), zero for every other puff.
    float index=floor(UV2.x);
    emitter=texture(roots,vec2((index*2.0+0.5)/root_width,0.5));
    anchor=texture(roots,vec2((index*2.0+1.5)/root_width,0.5));
    extent=fract(UV2.x)*2.0;
    confined=UV2.y;
    plume_frame=plume_frame_at(anchor.xy);
    // Evaluate debris wreck visibility once per vertex rather than 35 probes
    // per fragment. Unset ARRAY_CUSTOM0 defaults to 0 and falls back safely.
    debris_seen=1.0;
    if (emitter.y>3.5) {
        if (CUSTOM0.x>0.0 && CUSTOM0.y>0.0) {
            bool seen=false;
            for (int i=0;i<35 && !seen;i++) {
                int ix=i%7;int iy=i/7;
                float px=float((ix+1)/2)*(ix%2==1 ? -1.0 : 1.0);
                float py=float((iy+1)/2)*(iy%2==1 ? -1.0 : 1.0);
                float probe=owner_at(anchor.xy+vec2(px*0.11,py*0.07)*extent*CUSTOM0.xy);
                if (probe<0.0 || probe>=owner_count) continue;
                seen=abs(probe-emitter.x)<0.25 || textureLod(allowed_terrain,vec2((probe+0.5)/owner_count,0.5),0.0).g>0.5;
            }
            debris_seen=seen ? 1.0 : 0.0;
        } else {
            debris_seen=-1.0;
        }
    }
}
void fragment() {
    // Evaluate the quad footprint before source-ownership discard diverges.
    // Only colour grain is filtered; opacity and source coverage stay exact.
    vec2 q=UV;
    float filtered=1.0-smoothstep(0.12,0.65,max(length(dFdx(q*7.0)),length(dFdy(q*7.0))));
    float pixel=max(length(dFdx(q)),length(dFdy(q)));
    bool debris=emitter.y>3.5;
    float id=owner_at(SCREEN_UV);
    float root=owner_at(anchor.xy);
    // Emitter-owned puffs (vehicle fumes, flare glow, effect ash) require a
    // visible root and shade strictly that object's final painter coverage, so
    // nearer terrain, trees and actors that covered it cover the puff too.
    // Smoke deployments use only the observed terrain/background, never actors.
    if (id<0.0 || root<0.0 || id>=owner_count || root>=owner_count) discard;
    if (!debris && emitter.x>0.5 && abs(root-emitter.x)>=0.25) discard;
    vec4 owner_class=texture(allowed_terrain,vec2((id+0.5)/owner_count,0.5));
    if (debris) {
        // A kill burst covers the wreck's own pixels, original impact sprites,
        // and terrain and background the original painted before the wreck.
        // Actors, foreground trees and nearer terrain stay in front. Fragments
        // cross that open ground only in the open form (anchor -4, wrecks of
        // 6 px or more). Nothing draws without the explicit clock.
        bool behind=id<emitter.x-0.25 && (owner_class.r>0.5 || owner_class.b>0.5);
        if (abs(id-emitter.x)>=0.25 && owner_class.g<0.5 && !behind) discard;
        if (dynamics_time<0.0 || emitter.w<=0.0 || dynamics_time-(emitter.w-1.0)>(emitter.y>4.5 ? BURN_SECONDS : DEBRIS_LIFE)) discard;
        // The burst needs a visible source: some pixel of the wreck's drawn
        // rectangle (half-extent 0.357*extent quad units) painted by the wreck
        // or an impact sprite. A small wreck's centre may be a gap or covered,
        // so probe a grid. A wreck wholly hidden by a crest throws nothing.
        // Centre outward (0,-1,+1,-2,...), stopping at the first hit, so a
        // visible wreck usually costs one or two samples per fragment.
        if (debris_seen < -0.5) {
            vec2 uv_per_q=1.0/max(pixel*VIEWPORT_SIZE,vec2(0.0001));
            bool seen=false;
            for (int i=0;i<35 && !seen;i++) {
                int ix=i%7;int iy=i/7;
                float px=float((ix+1)/2)*(ix%2==1 ? -1.0 : 1.0);
                float py=float((iy+1)/2)*(iy%2==1 ? -1.0 : 1.0);
                float probe=owner_at(anchor.xy+vec2(px*0.11,py*0.07)*extent*uv_per_q);
                if (probe<0.0 || probe>=owner_count) continue;
                seen=abs(probe-emitter.x)<0.25 || texture(allowed_terrain,vec2((probe+0.5)/owner_count,0.5)).g>0.5;
            }
            if (!seen) discard;
        } else if (debris_seen < 0.5) {
            discard;
        }
    }
    else if (confined>0.5) { if (abs(id-emitter.x)>=0.25) discard; }
    else if (abs(id-emitter.x)>=0.25 && owner_class.r<0.5) discard;
    if (emitter.x<0.5 && texture(allowed_terrain,vec2((root+0.5)/owner_count,0.5)).r<0.5) discard;
    float coarse=noise(q*3.0+emitter.z*7.0);
    float detail=noise(q*7.0+emitter.z*11.0);
    float edge=length(q)+coarse*0.18-0.09;
    float density=(1.0-smoothstep(0.30,0.98,edge))*(0.70+coarse*0.30);
    // Preserve the two incumbent noise fields above for exact opacity. A
    // periodic, rising colour flow rolls within that stationary footprint.
    // Derivative filtering removes unresolved interior detail while panning.
    float billow=coarse;
    float grain=detail;
    vec2 fold_light=vec2(0.0);
    if(emitter.y<1.5) {
        vec2 down=-plume_frame.xy;
        vec2 right=vec2(down.y,-down.x);
        vec2 flow_q=vec2(dot(q,right),dot(q,down));
        float phase=plume_phase+emitter.z*0.73;
        vec3 billow_field=plume_billow(flow_q,phase,emitter.z);
        float resolved=filtered*clamp(plume_frame.z,0.0,1.0);
        billow=mix(coarse,billow_field.x,resolved*0.85);
        grain=mix(detail,0.5+0.5*sin(flow_q.y*7.0+flow_q.x*2.5+phase*2.0),resolved*0.35);
        // Rotate the analytic slope into the dome's screen-facing tangent
        // plane. Bounded relief shades moving folds without moving coverage.
        fold_light=(right*billow_field.y+down*billow_field.z)*(0.055*resolved);
        fold_light*=min(1.0,0.22/max(length(fold_light),0.0001));
    }
    vec3 colour=tactical_plume_finish(q,billow,grain,density,filtered,emitter.y);
    if (emitter.y>1.5 && emitter.y<2.5) {
        colour=tactical_hot_finish(q,coarse,detail,filtered,0.0);
    }
    if (emitter.y>2.5 && emitter.y<3.5) {
        colour=tactical_hot_finish(q,coarse,detail,filtered,1.0);
    }
    colour=tactical_particle_volume(colour,q,density,emitter.y,fold_light);
    if(abs(anchor.w + 2.0) < 0.25) {
        // Source-qualified missile puffs are incandescent. Grey smoke here
        // obscured the authored hot centre with a soft, dark "eye".
        // RGB only: retain density, alpha, discard and both incumbent clocks.
        float heat=smoothstep(0.02,0.75,density+(billow-coarse)*0.06*filtered);
        colour=mix(vec3(1.0,0.68,0.22),vec3(1.0,0.97,0.85),heat);
        // Keep the same moving colour fields; only the palette is replaced.
        colour*=0.96+0.04*(billow*0.65+grain*0.35)*filtered;
    }
    if(anchor.w>=0.0 && anchor.w<=1.0)colour=tactical_impact_phase(colour,q,anchor.w);
    if(dynamics_time>=0.0 && emitter.w>0.0 && !debris) {
        // Short ballistic sparks, colour-only inside the incumbent alpha/mask.
        float age=max(dynamics_time-(emitter.w-1.0),0.0);
        float energy=1.0-smoothstep(0.16,0.55,age);
        float angle=emitter.z*7.91;
        vec2 flight=vec2(cos(angle)*0.95,-0.95-abs(sin(angle))*0.5)*age;
        flight.y+=2.6*age*age;
        float spark=1.0-smoothstep(0.025,0.09,length(q-flight));
        colour=mix(colour,vec3(1.0,0.73,0.28),spark*energy*0.8);
    }
    float alpha=density*anchor.z;
    if (debris) {
        float age=max(dynamics_time-(emitter.w-1.0),0.0);
        vec4 burst=emitter.y>4.5 ? wreck_burn(q,age,emitter.z,-plume_frame.xy,confined-2.0) : vec4(0.0);
        if (age<DEBRIS_LIFE) {
            vec4 chunk=kill_debris(q,age,emitter.z,-plume_frame.xy,pixel,confined-2.0);
            if (abs(id-emitter.x)>=0.25 && owner_class.g<0.5 && anchor.w>-3.5) chunk.a=0.0;
            // Wreck fire only on the wreck's own pixels.
            vec4 fire=abs(id-emitter.x)<0.25 ? wreck_fire(q,age,emitter.z,-plume_frame.xy,confined-2.0) : vec4(0.0);
            fire.a*=smoothstep(0.18,0.42,age);
            burst=over(chunk,over(fire,over(kill_blast(q,age,emitter.z,-plume_frame.xy,confined-2.0),burst)));
        }
        colour=burst.rgb;
        alpha=burst.a*anchor.z;
    }
    ALBEDO=OUTPUT_IS_SRGB ? colour : pow(colour,vec3(2.2));
    ALPHA=alpha;
}
