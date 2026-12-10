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
#ifdef TACTICAL_LIGHT_TREES
// The world drawn so far (opaque pass: scenery, tree planes, sky). A tree
// polygon is wider than its crown art; inside it the sky and its clouds show
// through and must not take the tree's shade. Reading it costs a copy of the
// screen (0.3 to 0.6 ms a frame on an M1 Max), so this branch is compiled
// only into the variant pc_tactical_light.gd binds when the pass holds a tree.
uniform sampler2D screen_texture : hint_screen_texture, filter_nearest, repeat_disable;
#endif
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

// The ground's light beside a tree pixel: the nearest visible terrain cells to
// the left and right on the same row (inverse-distance blend). Only visible
// receivers feed it, so concealment is unchanged.
const float TREE_REACH[14]=float[14](1.0,2.0,3.0,4.0,6.0,8.0,11.0,15.0,20.0,28.0,38.0,52.0,72.0,100.0);
vec4 tree_shade(vec2 uv, vec2 light_size) {
    float row=floor(uv.y*light_size.y);
    float column=floor(uv.x*light_size.x);
    vec3 side_shade[2]=vec3[2](vec3(1.0),vec3(1.0));
    float side_distance[2]=float[2](-1.0,-1.0);
    for (int side=0;side<2;side++) {
        float direction=side==0 ? -1.0 : 1.0;
        for (int k=0;k<14;k++) {
            float cell=column+direction*TREE_REACH[k];
            if (cell<0.0 || cell>light_size.x-1.0) break;
            vec4 lit=texture(light_buffer,(vec2(cell,row)+vec2(0.5))/light_size);
            if (lit.a<0.5) continue;
            // Cells lit as a tree carry the tree's light, not the ground's.
            vec2 depth_size=vec2(textureSize(source_depth,0));
            vec2 centre=(min(vec2(cell,row)*2.0+vec2(1.0),depth_size-vec2(1.0))+vec2(0.5))/depth_size;
            if (abs(light_surface(centre).y-5.0)<0.5) continue;
            side_shade[side]=lit.rgb;
            side_distance[side]=TREE_REACH[k];
            break;
        }
    }
    if (side_distance[0]<0.0 && side_distance[1]<0.0) return vec4(1.0,1.0,1.0,0.0);
    if (side_distance[0]<0.0) return vec4(side_shade[1],1.0);
    if (side_distance[1]<0.0) return vec4(side_shade[0],1.0);
    return vec4((side_shade[0]*side_distance[1]+side_shade[1]*side_distance[0])/(side_distance[0]+side_distance[1]),1.0);
}

// A tree pixel's own light: the enclosing half-res cells the light pass lit
// as tree (centre on a tree polygon, no terrain in the 2x2 footprint), with
// the same spatial and log-depth weights as terrain. Alpha 0 when none.
vec4 tree_cells(vec2 uv, float depth) {
    vec2 depth_size=vec2(textureSize(source_depth,0));
    vec2 depth_texel=1.0/depth_size;
    vec2 light_size=vec2(textureSize(light_buffer,0));
    vec2 half_pos=uv*light_size-vec2(0.5);
    vec2 cell0=floor(half_pos);
    vec2 frac=clamp(half_pos-cell0,vec2(0.0),vec2(1.0));
    vec2 offsets[3]=vec2[3](vec2(-1.0,0.0),vec2(0.0,-1.0),vec2(-1.0,-1.0));
    vec3 sum=vec3(0.0);
    float total=0.0;
    float log_here=log2(max(depth,16.0));
    for (int dy=0;dy<=1;dy++) {
        for (int dx=0;dx<=1;dx++) {
            vec2 tap_cell=clamp(cell0+vec2(float(dx),float(dy)),vec2(0.0),light_size-vec2(1.0));
            vec4 lit=texture(light_buffer,(tap_cell+vec2(0.5))/light_size);
            if (lit.a<0.5) continue;
            vec2 tap_uv=(min(tap_cell*2.0+vec2(1.0),depth_size-vec2(1.0))+vec2(0.5))*depth_texel;
            vec2 tap=light_surface(tap_uv);
            if (abs(tap.y-5.0)>0.5) continue;
            bool terrain=false;
            for (int j=0;j<3;j++) {
                vec2 probe=light_surface(clamp(tap_uv+offsets[j]*depth_texel,depth_texel*0.5,vec2(1.0)-depth_texel*0.5));
                if (light_receiver(probe.y)) terrain=true;
            }
            if (terrain) continue;
            float dl=log2(max(tap.x,16.0))-log_here;
            float w=max((dx==0 ? 1.0-frac.x : frac.x)*(dy==0 ? 1.0-frac.y : frac.y),0.05)*exp(-dl*dl*48.0);
            sum+=lit.rgb*w;
            total+=w;
        }
    }
    return total>0.0001 ? vec4(sum/total,1.0) : vec4(1.0,1.0,1.0,0.0);
}

void fragment() {
    if (light_strength<=0.0) discard;
    vec2 uv=SCREEN_UV;
    vec2 here=light_surface(uv);
#ifdef TACTICAL_LIGHT_TREES
    if (abs(here.y-5.0)<0.5) {
        vec3 behind=texture(screen_texture,SCREEN_UV).rgb;
        float low=min(behind.r,min(behind.g,behind.b));
        float high=max(behind.r,max(behind.g,behind.b));
        if ((behind.b>behind.g+0.02 && behind.b>behind.r) || (low>0.6 && high-low<0.10)) discard;
        // The tree's art: green crown, or the trunk's grey-brown bark (low
        // saturation, never cool). Both take the tree's own cloud and cast
        // shadow. A saturated non-green pixel is terrain behind a gap in the
        // crown (a hillside, a field) and takes the visible ground beside it
        // on the same row. A cool one is a building or vehicle behind a gap,
        // which, like outside the polygon, takes no shade.
        bool green=behind.g>behind.r && behind.g>behind.b;
        if (!green && behind.b>behind.r+0.03) discard;
        bool art=green || high-low<0.26*high;
        vec2 light_size=vec2(textureSize(light_buffer,0));
        vec4 carried=art ? tree_cells(uv,here.x) : tree_shade(uv,light_size);
        if (carried.a<0.5) carried=art ? tree_shade(uv,light_size) : tree_cells(uv,here.x);
        vec3 tree=mix(vec3(1.0),clamp(carried.rgb,vec3(0.5),vec3(1.0)),clamp(light_strength,0.0,1.0)*carried.a);
        if (all(greaterThanEqual(tree,vec3(0.9995)))) discard;
        ALBEDO=light_output(tree);
    }
    else
#endif
    if (!light_receiver(here.y)) discard;
    else {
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
}
