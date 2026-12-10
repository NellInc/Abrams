shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "res://scripts/pc_tactical_light.gdshaderinc"
// Sun-view caster pass for the Tactical cast shadow. Renders the same-frame
// ownership mesh orthographically along the fixed sun, depth-tested, and
// stores each texel's sun-ward depth (24 bits). Admissibility: a fragment is
// kept only when its own point, projected back through the source camera,
// lands inside the clip rectangle on a pixel the ownership mask gives to the
// same owner. A wholly concealed or off-screen object therefore writes
// nothing, a partly concealed one casts only from the parts whose screen
// projection it owns, and validation happens before the depth test, so a
// rejected fragment can never hide a visible caster behind it.
uniform sampler2D source_ownership : filter_nearest, repeat_disable;
uniform vec2 source_origin;
uniform vec2 source_dimensions = vec2(1.0);
uniform vec2 source_center;
uniform float source_focal_pixels = 192.0;
uniform float source_near = 16.0;
// The ownership mesh carries Compatibility-compensated ID bytes in UV.
uniform bool ids_compat = true;
uniform vec3 up_camera = vec3(0.0, 0.0, 1.0);
uniform float eye_height = 0.0;
// Sun depth frame of this cascade (source camera space, raw units).
uniform vec3 sun_center;
uniform vec3 sun_axis = vec3(0.0, 0.0, 1.0);
uniform float sun_range = 1.0;
// 1 in production. 0 is a test-only negative control: casters are not
// validated, so the concealment fixtures can prove they would otherwise leak.
uniform float caster_validation = 1.0;

varying vec3 source_point;

void vertex() {
    // Ownership vertices are (x, z, -y) / 64 of the source camera frame.
    source_point = vec3(VERTEX.x, -VERTEX.z, VERTEX.y) * 64.0;
}

float owner_byte(float x) {
    if (!ids_compat) return round(x * 255.0);
    float l = x * (x * (x * 0.305306011 + 0.682171111) + 0.012522878);
    return round(clamp(1.055 * pow(max(l, 0.0), 1.0 / 2.4) - 0.055, 0.0, 1.0) * 255.0);
}

void fragment() {
    float light_class = round(UV2.y);
    // Sprites and round commands (class 2) carry a fixed false depth.
    if (light_class > 1.5 && light_class < 2.5) discard;
    vec3 p = source_point;
    // Flat source terrain only receives; raised terrain (hills) casts.
    if (light_class > 0.5 && light_class < 1.5 && eye_height + dot(p, up_camera) < TACTICAL_SUN_TERRAIN_CASTER) discard;
    if (caster_validation > 0.5) {
        if (p.y < source_near) discard;
        vec2 uv = (source_center + vec2(p.x, -p.z) * source_focal_pixels / p.y - source_origin) / source_dimensions;
        if (any(lessThan(uv, vec2(0.0))) || any(greaterThanEqual(uv, vec2(1.0)))) discard;
        vec4 owner = textureLod(source_ownership, uv, 0.0);
        if (owner.a < 0.5) discard;
        float id = round(owner.r * 255.0) + 256.0 * round(owner.g * 255.0);
        if (abs(id - (owner_byte(UV.x) + 256.0 * owner_byte(UV.y))) > 0.5) discard;
    }
    ALBEDO = light_output(tactical_sun_bytes(0.5 + 0.5 * dot(p - sun_center, sun_axis) / sun_range) / 255.0);
}
