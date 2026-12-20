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
uniform sampler2D vance_arm_atlas : filter_linear_mipmap, repeat_disable; // 10x4 premultiplied RGBA Wilson right(1..36)+left(37..40) arm cels
uniform vec4 u_v_arm_rect = vec4(74.0, 30.0, 78.0, 138.0);
uniform vec4 u_v_arm_meta = vec4(0.0, 10.0, 4.0, 0.0); // x=tile_a (0=off), y=cols, z=rows, w=enabled
uniform vec4 u_v_arm_blend = vec4(0.0, 0.0, 0.0, 0.0); // x=tile_b, y=blend_t [0..1]
uniform vec4 u_v_larm_rect = vec4(168.0, 118.0, 62.0, 50.0);
uniform vec4 u_v_larm_meta = vec4(0.0, 10.0, 4.0, 0.0); // x=tile_1based (37..40, 0=off), y=cols, z=rows, w=enabled
#include "res://scripts/pc_vance_portrait.gdshaderinc"
vec4 _sample_wilson_arm_tile(sampler2D tex, vec2 local_uv, float tile_1b, vec2 grid) {
	float k = clamp(floor(tile_1b + 0.5) - 1.0, 0.0, max(grid.x * grid.y - 1.0, 0.0));
	float cols = max(grid.x, 1.0);
	float row = floor(k / cols);
	float col = k - row * cols;
	vec2 uv_t = (vec2(col, row) + clamp(local_uv, vec2(0.003), vec2(0.997))) / max(grid, vec2(1.0));
	return texture(tex, uv_t, -0.35);
}
void fragment() {
	vec2 p = UV*vec2(320.0,200.0);
	vec4 result = texture(TEXTURE,UV);
	// Mip selection needs implicit derivatives, which are undefined inside the
	// per-fragment branches below; sample in uniform flow (repeat_disable clamps).
	vec2 q = (p-portrait_rect.xy)/max(portrait_rect.zw,vec2(1e-6));
	vec4 face = vance_evaluate_portrait(portrait,q,true);
	// Apply the EXACT SAME desk-pinned rigid-body transform (shift + roll + scale) to arm sampling
	// as vance_evaluate_portrait applies to face, so arm & torso stay 100% mathematically locked as ONE cel!
	float arm_desk_pin = smoothstep(0.95, 0.74, clamp(q.y, 0.0, 1.0));
	vec2 rig_piv_a = vec2(0.50, u_comic_rig.w);
	float roll_a = u_comic_rig.z * arm_desk_pin;
	float scale_a = mix(1.0, max(u_comic_act.y, 0.96), arm_desk_pin);
	float cr_a = cos(roll_a);
	float sr_a = sin(roll_a);
	vec2 dp_a = (q - rig_piv_a) / scale_a;
	vec2 q_rig = rig_piv_a + vec2(dp_a.x * cr_a - dp_a.y * sr_a, dp_a.x * sr_a + dp_a.y * cr_a) - u_comic_rig.xy * arm_desk_pin;
	vec2 p_rig = portrait_rect.xy + q_rig * portrait_rect.zw;
	vec2 aq = (p_rig - u_v_arm_rect.xy) / max(u_v_arm_rect.zw, vec2(1e-6));
	float in_arm = step(0.0, aq.x) * step(aq.x, 1.0) * step(0.0, aq.y) * step(aq.y, 1.0);
	vec4 arm_cel_a = _sample_wilson_arm_tile(vance_arm_atlas, aq, max(u_v_arm_meta.x, 1.0), u_v_arm_meta.yz);
	vec4 arm_cel_b = _sample_wilson_arm_tile(vance_arm_atlas, aq, max(u_v_arm_blend.x, 1.0), u_v_arm_meta.yz);
	vec4 arm_cel = mix(arm_cel_a, arm_cel_b, clamp(u_v_arm_blend.y, 0.0, 1.0) * step(0.5, u_v_arm_blend.x));
	vec2 laq = (p_rig - u_v_larm_rect.xy) / max(u_v_larm_rect.zw, vec2(1e-6));
	float in_larm = step(0.0, laq.x) * step(laq.x, 1.0) * step(0.0, laq.y) * step(laq.y, 1.0);
	vec4 larm_cel = _sample_wilson_arm_tile(vance_arm_atlas, laq, max(u_v_larm_meta.x, 37.0), u_v_arm_meta.yz);
	if (scene_enabled && texture(aux_mask,UV).r < 0.5) result.a = 0.0;
	if (motor_enabled) {
		result=int(round(texture(aux_mask,UV).r*255.0))==8 ? texture(motor_pool,UV) : vec4(0.0);
	}
	if (p.y < restored_height) {
		result = texture(office,UV);
		float in_face = step(0.0, q.x) * step(q.x, 1.0) * step(0.0, q.y) * step(q.y, 1.0);
		vec4 body = in_face > 0.5 ? face : vec4(0.0);
		float body_active = in_face;
		if (vance_enabled && u_v_arm_meta.w > 0.5 && u_v_arm_meta.x > 0.5) {
			// Seam stays cleanly INSIDE the canonical Pose-0-locked olive torso (x=122..126 above y=123),
			// completely away from the red chair back (x=112..126, y<104 -> already pixel-locked in tile!)
			// and chest pocket/name-tag, widening below y=129 only for open-palm fingertips!
			float collar_t = smoothstep(123.0, 129.0, p_rig.y);
			float sx_lo = mix(122.0, 142.0, collar_t);
			float sx_hi = mix(126.0, 147.0, collar_t);
			float arm_w = (1.0 - smoothstep(sx_lo, sx_hi, p_rig.x)) * in_arm;
			body = mix(body, arm_cel, arm_w);
			body_active = max(body_active, step(0.002, arm_w));
		}
		if (vance_enabled && u_v_larm_meta.w > 0.5 && u_v_larm_meta.x > 0.5) {
			// Subtle left-arm desk-life overlay strictly below ribbons & left chest pocket (y>=122, x>=170)
			float l_x_w = smoothstep(169.0, 175.0, p_rig.x);
			float l_y_w = smoothstep(121.0, 127.0, p_rig.y);
			float larm_w = l_x_w * l_y_w * in_larm;
			body = mix(body, larm_cel, larm_w);
			body_active = max(body_active, step(0.002, larm_w));
		}
		if (body_active > 0.5) {
			result.rgb = body.rgb + result.rgb * (1.0 - body.a);
		}
	}
	COLOR = result;
}
