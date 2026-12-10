shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, blend_mul;
#include "res://scripts/pc_tactical_light.gdshaderinc"
// Ground shown inside a refined vehicle's source silhouette. A vehicle whose
// every filled source polygon is replaced by its refined model leaves the
// surface pass nothing to draw where the model is smaller than the original
// silhouette, so the meadow shows through there. The light pass lights those
// cells as ground (the source terrain below the vehicle, else the ground
// plane); this pass upsamples them. The quad sits at the far plane with the
// depth test on, so every pixel the refined model (or foliage) drew fails it:
// vehicle surfaces never receive shade.
uniform sampler2D source_ownership : filter_nearest, repeat_disable;
// One byte per owner ID (256 per row): 1 where the owner is wholly refined.
uniform sampler2D refined_owners : filter_nearest, repeat_disable;
uniform sampler2D light_buffer : filter_nearest, repeat_disable;
// Godot units from the camera to the quad, just inside the far plane.
uniform float far_view = 1000.0;
uniform float light_strength = 1.0;

void vertex() {
    vec4 far_clip = PROJECTION_MATRIX * vec4(0.0, 0.0, -far_view, 1.0);
    POSITION = vec4(VERTEX.xy, far_clip.z / far_clip.w, 1.0);
}

const float GAP_REACH[10] = float[10](1.0, 2.0, 3.0, 4.0, 6.0, 8.0, 11.0, 15.0, 20.0, 28.0);

void fragment() {
    if (light_strength <= 0.0) discard;
    vec4 owner = texture(source_ownership, SCREEN_UV);
    // Polygon coverage only: round commands and sprites keep their pixels.
    if (owner.a < 0.5 || abs(round(owner.b * 255.0) - 8.0) > 0.5) discard;
    int id = int(round(owner.r * 255.0) + 256.0 * round(owner.g * 255.0));
    ivec2 table = textureSize(refined_owners, 0);
    if (id < 1 || id >= table.x * table.y) discard;
    if (texelFetch(refined_owners, ivec2(id % table.x, id / table.x), 0).r < 0.5) discard;
    vec2 light_size = vec2(textureSize(light_buffer, 0));
    // Bilinear over the enclosing half-res cells that hold light; a pixel
    // with none takes the nearest lit cell along the four axes.
    vec2 half_pos = SCREEN_UV * light_size - vec2(0.5);
    vec2 cell0 = floor(half_pos);
    vec2 frac = half_pos - cell0;
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int dy = 0; dy <= 1; dy++) {
        for (int dx = 0; dx <= 1; dx++) {
            vec2 at = clamp(cell0 + vec2(float(dx), float(dy)), vec2(0.0), light_size - vec2(1.0));
            vec4 lit = texelFetch(light_buffer, ivec2(at), 0);
            if (lit.a < 0.5) continue;
            float w = max((dx == 0 ? 1.0 - frac.x : frac.x) * (dy == 0 ? 1.0 - frac.y : frac.y), 0.02);
            sum += lit.rgb * w;
            total += w;
        }
    }
    vec2 cell = floor(SCREEN_UV * light_size);
    vec2 directions[4] = vec2[4](vec2(1.0, 0.0), vec2(-1.0, 0.0), vec2(0.0, 1.0), vec2(0.0, -1.0));
    for (int side = 0; side < 4 && total <= 0.0; side++) {
        for (int k = 0; k < 10; k++) {
            vec2 at = cell + directions[side] * GAP_REACH[k];
            if (any(lessThan(at, vec2(0.0))) || any(greaterThan(at, light_size - vec2(1.0)))) break;
            vec4 lit = texelFetch(light_buffer, ivec2(at), 0);
            if (lit.a < 0.5) continue;
            sum += lit.rgb / GAP_REACH[k];
            total += 1.0 / GAP_REACH[k];
            break;
        }
    }
    if (total <= 0.0) discard;
    vec3 shade = mix(vec3(1.0), clamp(sum / total, vec3(0.5), vec3(1.0)), clamp(light_strength, 0.0, 1.0));
    if (all(greaterThanEqual(shade, vec3(0.9995)))) discard;
    ALBEDO = light_output(shade);
}
