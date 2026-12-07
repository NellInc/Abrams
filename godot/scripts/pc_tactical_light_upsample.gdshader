shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, fog_disabled, blend_mul;
#include "res://scripts/pc_tactical_light.gdshaderinc"
// Full-resolution depth-aware bilateral upsample of the half-resolution
// Tactical lighting buffer. Strictly gated on full-resolution source terrain
// and original ground background, so casters never receive shade and pixels
// are never brightened.
uniform sampler2D source_depth : filter_nearest, repeat_disable;
uniform sampler2D light_buffer : filter_nearest, repeat_disable;
uniform vec2 source_origin;
uniform vec2 source_dimensions = vec2(1.0);
uniform vec2 source_center;
uniform float source_focal_pixels = 192.0;
uniform mat3 camera_to_local;
uniform float eye_height = 0.0;
// 1 in production; 0 leaves every pixel untouched (diagnostic A/B).
uniform float light_strength = 1.0;

void vertex() {
    POSITION=vec4(VERTEX.xy,0.0,1.0);
}

vec3 light_ray(vec2 uv) {
    vec2 s=source_origin+uv*source_dimensions;
    return vec3((s.x-source_center.x)/source_focal_pixels,1.0,(source_center.y-s.y)/source_focal_pixels);
}

vec2 light_surface(vec2 uv) {
    vec4 encoded=texture(source_depth,uv);
    if (encoded.a<0.5) {
        float down=-(camera_to_local*light_ray(uv)).z;
        return down>0.00001 && eye_height>0.0 ? vec2(eye_height/down,4.0) : vec2(0.0);
    }
    return light_depth_decode(round(encoded.rgb*255.0));
}

bool light_receiver(float kind) { return abs(kind-2.0)<0.5 || abs(kind-4.0)<0.5; }

void fragment() {
    if (light_strength<=0.0) discard;
    vec2 uv=SCREEN_UV;
    vec2 here=light_surface(uv);
    if (!light_receiver(here.y)) discard;
    float log_here=log2(max(here.x,16.0));
    vec2 depth_size=vec2(textureSize(source_depth,0));
    vec2 depth_texel=1.0/depth_size;
    vec2 light_size=vec2(textureSize(light_buffer,0));
    vec2 half_texel=1.0/light_size;
    // Sub-pixel-centered 2x2 joint-bilateral upsample (4 enclosing half-res cells
    // instead of 9): eliminates half-texel phase shift and cuts fetches by 2.25x.
    vec2 half_pos=uv*light_size-vec2(0.5);
    vec2 cell0=floor(half_pos);
    vec2 frac=clamp(half_pos-cell0,vec2(0.0),vec2(1.0));
    vec2 cell_offsets[3]=vec2[3](vec2(-1.0,0.0),vec2(0.0,-1.0),vec2(-1.0,-1.0));
    vec3 sum=vec3(0.0);
    float total_weight=0.0;
    for (int dy=0;dy<=1;dy++) {
        for (int dx=0;dx<=1;dx++) {
            vec2 tap_cell=clamp(cell0+vec2(float(dx),float(dy)),vec2(0.0),light_size-vec2(1.0));
            vec4 sample_lit=texture(light_buffer,(tap_cell+vec2(0.5))*half_texel);
            if (sample_lit.a<0.5) continue;
            float spatial=(dx==0 ? 1.0-frac.x : frac.x)*(dy==0 ? 1.0-frac.y : frac.y);
            vec2 tap_depth_uv=(min(tap_cell*2.0+vec2(1.0),depth_size-vec2(1.0))+vec2(0.5))*depth_texel;
            vec2 tap=light_surface(tap_depth_uv);
            if (!light_receiver(tap.y)) {
                bool found=false;
                for (int j=0;j<3;j++) {
                    vec2 probe=light_surface(clamp(tap_depth_uv+cell_offsets[j]*depth_texel,depth_texel*0.5,vec2(1.0)-depth_texel*0.5));
                    if (light_receiver(probe.y)) { tap=probe; found=true; break; }
                }
                if (!found) continue;
            }
            float dl=log2(max(tap.x,16.0))-log_here;
            float w=max(spatial,0.05)*exp(-dl*dl*48.0);
            sum+=sample_lit.rgb*w;
            total_weight+=w;
        }
    }
    vec3 shade=total_weight>0.0001 ? clamp(sum/total_weight,vec3(0.5),vec3(1.0)) : vec3(1.0);
    shade=mix(vec3(1.0),shade,clamp(light_strength,0.0,1.0));
    if (all(greaterThanEqual(shade,vec3(0.9995)))) discard;
    ALBEDO=light_output(shade);
}
