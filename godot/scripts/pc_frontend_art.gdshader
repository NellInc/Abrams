shader_type canvas_item;
render_mode unshaded;
uniform sampler2D office : filter_linear, repeat_disable;
uniform sampler2D portrait : filter_linear_mipmap, repeat_disable; // premultiplied alpha
uniform vec4 portrait_rect;
uniform float restored_height = 0.0;
uniform sampler2D motor_pool : filter_linear, repeat_disable;
uniform sampler2D aux_mask : filter_nearest, repeat_disable; // motor_mask during SIM, scene_mask during START/ANIM
uniform bool motor_enabled = false;
uniform bool scene_enabled = false;
#include "res://scripts/pc_vance_portrait.gdshaderinc"
void fragment() {
	vec2 p = UV*vec2(320.0,200.0);
	vec4 result = texture(TEXTURE,UV);
	// Mip selection needs implicit derivatives, which are undefined inside the
	// per-fragment branches below; sample in uniform flow (repeat_disable clamps).
	vec2 q = (p-portrait_rect.xy)/max(portrait_rect.zw,vec2(1e-6));
	vec4 face = vance_evaluate_portrait(portrait,q,true);
	if (scene_enabled && texture(aux_mask,UV).r < 0.5) result.a = 0.0;
	if (motor_enabled) {
		result=int(round(texture(aux_mask,UV).r*255.0))==8 ? texture(motor_pool,UV) : vec4(0.0);
	}
	if (p.y < restored_height) {
		result = texture(office,UV);
		if (all(greaterThanEqual(q,vec2(0.0))) && all(lessThan(q,vec2(1.0)))) {
			result.rgb = face.rgb+result.rgb*(1.0-face.a);
		}
	}
	COLOR = result;
}
