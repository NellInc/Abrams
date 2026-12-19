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
uniform sampler2D vance_arm_atlas : filter_linear_mipmap, repeat_disable; // 5x4 premultiplied RGBA Wilson right-arm cels
uniform vec4 u_v_arm_rect = vec4(74.0, 30.0, 78.0, 138.0);
uniform vec4 u_v_arm_meta = vec4(0.0, 5.0, 4.0, 0.0); // x=tile_1based (0=off), y=cols, z=rows, w=enabled
#include "res://scripts/pc_vance_portrait.gdshaderinc"
void fragment() {
	vec2 p = UV*vec2(320.0,200.0);
	vec4 result = texture(TEXTURE,UV);
	// Mip selection needs implicit derivatives, which are undefined inside the
	// per-fragment branches below; sample in uniform flow (repeat_disable clamps).
	vec2 q = (p-portrait_rect.xy)/max(portrait_rect.zw,vec2(1e-6));
	vec4 face = vance_evaluate_portrait(portrait,q,true);
	vec2 aq = (p - u_v_arm_rect.xy) / max(u_v_arm_rect.zw, vec2(1e-6));
	float in_arm = step(0.0, aq.x) * step(aq.x, 1.0) * step(0.0, aq.y) * step(aq.y, 1.0);
	float arm_k = clamp(floor(u_v_arm_meta.x + 0.5) - 1.0, 0.0, 19.0);
	float arm_cols = max(u_v_arm_meta.y, 1.0);
	float arm_row = floor(arm_k / arm_cols);
	float arm_col = arm_k - arm_row * arm_cols;
	vec2 arm_uv = (vec2(arm_col, arm_row) + clamp(aq, vec2(0.003), vec2(0.997))) / max(u_v_arm_meta.yz, vec2(1.0));
	vec4 arm_cel = texture(vance_arm_atlas, arm_uv, -0.35);
	if (scene_enabled && texture(aux_mask,UV).r < 0.5) result.a = 0.0;
	if (motor_enabled) {
		result=int(round(texture(aux_mask,UV).r*255.0))==8 ? texture(motor_pool,UV) : vec4(0.0);
	}
	if (p.y < restored_height) {
		result = texture(office,UV);
		float in_face = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
		if (vance_enabled && u_v_arm_meta.w > 0.5 && u_v_arm_meta.x > 0.5) {
			vec4 body = in_face > 0.5 ? face : vec4(0.0);
			// Collar-safe 2-zone seam: head/glasses/collar pins stay 100% locked; gesturing fingers sweep cleanly across chest!
			float collar_t = smoothstep(95.0, 103.0, p.y);
			float sx_lo = mix(126.0, 146.5, collar_t);
			float sx_hi = mix(131.0, 151.5, collar_t);
			float arm_w = (1.0 - smoothstep(sx_lo, sx_hi, p.x)) * in_arm;
			body = mix(body, arm_cel, arm_w);
			if (in_face > 0.5 || arm_w > 0.002) {
				result.rgb = body.rgb + result.rgb * (1.0 - body.a);
			}
		} else if (in_face > 0.5) {
			result.rgb = face.rgb+result.rgb*(1.0-face.a);
		}
	}
	COLOR = result;
}
