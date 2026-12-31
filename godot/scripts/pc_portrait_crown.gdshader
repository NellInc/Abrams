shader_type canvas_item;
render_mode unshaded;
// A crewman's helmet breaks out of the upper edge of his picture and ended there in the stairs of the original's outline, two or three
// pixels of 320 x 200 high. This layer lays the scenery beside them over their corners, along a smooth arc inside those stairs. It covers
// nothing that the original left free, and it reads only scenery that is VISIBLE ALREADY, never what he hides, as the rounded corners of
// the gunner's sight do (pc_gunner_trim.gdshader).
uniform sampler2D ui_mask : filter_nearest, repeat_disable;
uniform sampler2D world_texture : filter_nearest, repeat_disable;
uniform sampler2D original_coverage : filter_nearest, repeat_disable;
uniform vec4 camera_rect = vec4(0.0);   // of the scenery, in original pixels
uniform vec4 crown_rect = vec4(0.0);    // the rows above his picture, in original pixels
uniform vec3 crown_arc = vec3(0.0);     // the arc's middle, and how fast it falls to the left and to the right
uniform bool tactical_grade = false;
#include "res://scripts/pc_tactical_grade.gdshaderinc"

bool scenery(vec2 pixel) {
	return all(greaterThan(pixel, camera_rect.xy)) && all(lessThan(pixel, camera_rect.xy + camera_rect.zw)) && texture(ui_mask, pixel / vec2(320.0, 200.0)).r < 0.5;
}

void fragment() {
	vec2 at = UV * crown_rect.zw;
	float side = at.x - crown_arc.x;
	float below = at.y - side * side * (side < 0.0 ? crown_arc.y : crown_arc.z);
	float helmet = smoothstep(-0.5, 0.5, below / max(fwidth(below), 0.0001));
	COLOR = vec4(0.0);
	if (helmet < 1.0 && texelFetch(original_coverage, ivec2(at), 0).r > 0.5) {
		vec2 p = crown_rect.xy + at;
		vec2 seen = p;
		float nearest = 100.0;
		for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) {
			vec2 pixel = floor(p) + vec2(float(x), float(y));
			vec2 edge = clamp(p, pixel + 0.01, pixel + 0.99);
			float away = dot(edge - p, edge - p);
			if (away < nearest && scenery(pixel + 0.5)) {
				nearest = away;
				seen = edge;
			}
		}
		if (nearest < 100.0) {
			vec3 world = texture(world_texture, (seen - camera_rect.xy) / camera_rect.zw).rgb;
			COLOR = vec4(tactical_grade ? tactical_grade_colour(world) : world, 1.0 - helmet);
		}
	}
}
