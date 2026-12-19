shader_type canvas_item;
render_mode unshaded;
uniform sampler2D portrait_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D original_coverage : filter_nearest, repeat_disable;
#include "res://scripts/pc_vance_portrait.gdshaderinc"
void fragment() {
	vec4 art = vance_evaluate_portrait(portrait_tex, UV, false);
	art.a *= texture(original_coverage, UV).r;
	COLOR = art;
}
