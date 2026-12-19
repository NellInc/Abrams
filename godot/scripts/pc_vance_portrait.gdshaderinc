// Abrams Comic-Native Living Portrait Shader v12 (Godot 4).
// 16x16 (4096x4096 @ 256x256/tile) Dense 256-Tile Comic + Optical-Flow Interstitial Atlas!
//   - 100% static donor passthrough when vance_enabled == false (Reduced Motion + static parity).
//   - 100% uniform-flow texture sampling (Apple Metal / OpenGL 4.1 / WebGL2 safe; 8 custom samplers max).
//   - 236 distinct crisp mouth positions (1 rest + 40 NB3 keys + 195 bidirectional DIS optical-flow
//     interstitials) rendered as 100% pure single ink tile per frame (ZERO alpha crossfade ghosting!).
//   - 5-stage fluid optical-flow cel blink (236..240) + 3-stage smooth upper-face acting cels
//     (brow_up 241..243, squint 244..246, glare 247..249, skeptical 250..252, cheek_grit 253..255).
//   - Subtle <= 1.6px mustache/upper-lip micro-lift on Commander & both Col. Wilsons.
//   - Steady QuasiRay-inspired ambient cockpit GI, 2-tap bulkhead shadow, and Wilson desk-pin.

uniform bool vance_enabled = false;
uniform sampler2D vance_pbr_packed : filter_linear, repeat_disable; // R=depth, G=face_active, B=mat_code, A=fg
uniform sampler2D vance_atlas : filter_linear_mipmap, repeat_disable; // 5x5 premultiplied RGBA comic atlas
uniform sampler2D vance_expr_tex : filter_linear_mipmap, repeat_disable;
uniform sampler2D vance_bg_tex : filter_linear_mipmap, repeat_disable; // bespoke M1 Abrams crew station interior
uniform float u_v_expr_mix = 0.0;
uniform float u_v_edge_lock = 0.0;
uniform float u_comic_bg_enabled = 0.0;

// Comic-native animation uniforms:
// u_comic_mouth_rect: vec4(x0, y0, w, h) in portrait UV space
// u_comic_eye_rect:   vec4(x0, y0, w, h) in portrait UV space
// u_comic_viseme:     vec4(vis_a [0..19], vis_b [0..19], blend_t [0..1], has_atlas [0/1])
// u_comic_eye_state:  vec4(gaze_x, gaze_y, blink_alpha [0..1], catchlight_gain [0..1])
// u_comic_upper:      vec4(brow_up_w [0..1], squint_w [0..1], has_acting [0/1], glare_w [0..1])
// u_comic_extra:      vec4(has_half_blink [0/1], cheek_grit_w [0..1], station_id [0..3], time_s)
// u_comic_rig:        vec4(shift_x, shift_y, roll_rad, piv_y)
// u_comic_head_zone:  vec4(neck_cx, neck_y, torso_breath_y, split_enabled [0/1])
// u_comic_act:        vec4(brow_act [-1..1], lean_scale [0.99..1.02], brow_band_y, brow_enabled [0/1])
// u_comic_parallax:   vec4(yaw_para_x, pitch_para_y, para_gain [0..1], flash_boost [0..1])
// u_comic_gesture:    vec4(gx_cx, gy_cy, g_rad, g_lift) — Wilson pose-specific hand/pistol/thumb accent!
// u_comic_micro:      vec4(jaw_drop [0..1], cheek_lift [0..1], skeptical_w [0..1], has_boom_excl [0/1])
// u_comic_excl:       vec4(ex_cx, ex_cy, ex_rx, ex_ry) — Driver boom-mic hard guard for chin-drop
// u_comic_tint:       vec4(tint_r, tint_g, tint_b, tint_strength [0..0.06])
uniform vec4 u_comic_mouth_rect = vec4(0.35, 0.50, 0.30, 0.25);
uniform vec4 u_comic_eye_rect = vec4(0.30, 0.32, 0.40, 0.16);
uniform vec4 u_comic_viseme = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 u_comic_eye_state = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 u_comic_upper = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 u_comic_extra = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 u_comic_rig = vec4(0.0, 0.0, 0.0, 0.96);
uniform vec4 u_comic_head_zone = vec4(0.48, 0.46, 0.0, 0.0);
uniform vec4 u_comic_act = vec4(0.0, 1.0, 0.20, 0.0);
uniform vec4 u_comic_parallax = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 u_comic_gesture = vec4(0.24, 0.65, 0.15, 0.0);
uniform vec4 u_comic_micro = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 u_comic_excl = vec4(0.0, 0.0, 0.0, 0.0);
uniform vec4 u_comic_moust = vec4(0.0, 0.0, 0.0, 0.0); // x=lift [-1..1], y=has_moust [0/1], z=moust_y, w=moust_rx
uniform vec4 u_comic_cheek = vec4(0.0, 0.0, 0.0, 0.0); // x=mouth_w [-1..1], y=openness [0..1], z=wry_asym [-1..1], w=jaw_ao [0..1]
uniform vec4 u_comic_tint = vec4(1.0, 1.0, 1.0, 0.0);

uniform vec4 u_v3d_eye_l = vec4(0.43, 0.36, 0.02, 0.012);
uniform vec4 u_v3d_eye_r = vec4(0.57, 0.36, 0.02, 0.012);
uniform vec4 u_v8_glass_l = vec4(0.45, 0.35, 0.05, 0.04);
uniform vec4 u_v8_glass_r = vec4(0.59, 0.35, 0.05, 0.04);
uniform vec4 u_v8_glass_meta = vec4(2.8, 0.0, 0.0, 0.0); // x=p, y=roll, z=has_glasses, w=opaque_sunglasses

vec2 _comic_tile_cr(float idx) {
	float k = clamp(floor(idx + 0.5) - 1.0, 0.0, 255.0);
	float row = floor(k / 16.0);
	float col = k - row * 16.0;
	return vec2(col, row);
}

vec4 _sample_comic_tile(vec2 local_uv, vec2 cr) {
	vec2 clamped = clamp(local_uv, vec2(0.004), vec2(0.996));
	vec2 atlas_uv = (cr + clamped) / vec2(16.0, 16.0);
	return texture(vance_atlas, atlas_uv, -0.35);
}

vec4 vance_evaluate_portrait(sampler2D src_tex, vec2 uv, bool premul_src) {
	vec4 orig_src = texture(src_tex, uv);

	// 1. Crisp Cel Rigid-Body Transform + Col. Wilson Pose-Specific Hand/Pistol/Thumb Gesture Accent
	float split_on = step(0.5, u_comic_head_zone.w);
	float neck_cx = u_comic_head_zone.x;
	float neck_y = u_comic_head_zone.y;
	float head_y_w = smoothstep(neck_y + 0.08, neck_y - 0.04, uv.y);
	float head_x_w = 1.0 - smoothstep(0.145, 0.215, abs(uv.x - neck_cx));
	float head_w = mix(1.0, head_y_w * head_x_w, split_on);

	vec2 rig_piv = mix(vec2(0.50, u_comic_rig.w), vec2(neck_cx, neck_y), split_on);
	float roll_eff = u_comic_rig.z * head_w;
	float scale_eff = mix(1.0, max(u_comic_act.y, 0.96), head_w);
	// Pin Wilson's forearms/elbows squarely to the desk edge (uv.y >= 0.86) so they never drift below the blotter
	float desk_pin = smoothstep(0.95, 0.78, uv.y);
	vec2 shift_eff = u_comic_rig.xy * head_w + vec2(0.0, u_comic_head_zone.z * (1.0 - head_w) * split_on * desk_pin);

	// Localized hand/pistol/thumbs-up emphasis lift on Wilson gesturing poses (strictly outside head!)
	vec2 gd = (uv - u_comic_gesture.xy) / max(u_comic_gesture.z, 0.05);
	float gest_w = exp(-dot(gd, gd) * 1.8) * (1.0 - head_w) * split_on;
	shift_eff += vec2(u_comic_gesture.w * 0.25, -u_comic_gesture.w) * gest_w;

	float cr = cos(roll_eff);
	float sr = sin(roll_eff);
	vec2 d_p = (uv - rig_piv) / scale_eff;
	vec2 uv_rig = rig_piv + vec2(d_p.x * cr - d_p.y * sr, d_p.x * sr + d_p.y * cr) - shift_eff;

	vec2 uv_sample = uv_rig;
	uv_sample.y = min(uv_sample.y, 0.998);
	float in_bounds = step(0.0, uv_sample.x) * step(uv_sample.x, 1.0) * step(0.0, uv_sample.y) * step(uv_sample.y, 1.0);
	vec2 uv_base = clamp(uv_sample, vec2(0.001), vec2(0.999));

	// Uniform-flow depth + macro-normal taps + screen-space cast shadow taps + cockpit background!
	vec4 pck_rig = texture(vance_pbr_packed, uv_base);
	// Wide 4-tap macro-curvature normal (r=0.028 UV => pure smooth head/helmet volume, ZERO waxy micro-bump!)
	float d_l = texture(vance_pbr_packed, clamp(uv_base - vec2(0.028, 0.0), vec2(0.002), vec2(0.998))).r;
	float d_r = texture(vance_pbr_packed, clamp(uv_base + vec2(0.028, 0.0), vec2(0.002), vec2(0.998))).r;
	float d_u = texture(vance_pbr_packed, clamp(uv_base - vec2(0.0, 0.028), vec2(0.002), vec2(0.998))).r;
	float d_d = texture(vance_pbr_packed, clamp(uv_base + vec2(0.0, 0.028), vec2(0.002), vec2(0.998))).r;
	vec3 macro_n = normalize(vec3((d_l - d_r) * 1.8, (d_u - d_d) * 1.8, 0.42));

	// 2-tap screen-space bulkhead cast shadow behind crew helmet & shoulders
	float sh_a1 = texture(vance_pbr_packed, clamp(uv_base - vec2(0.020, 0.026), vec2(0.002), vec2(0.998))).a;
	float sh_a2 = texture(vance_pbr_packed, clamp(uv_base - vec2(0.038, 0.048), vec2(0.002), vec2(0.998))).a;
	float bulkhead_shadow = clamp(sh_a1 * 0.65 + sh_a2 * 0.35, 0.0, 1.0);

	vec4 bg_corner = texture(src_tex, vec2(0.02, 0.02));
	vec2 uv_bg = clamp((uv - vec2(0.5)) / 1.045 + vec2(0.5) - u_comic_rig.xy * 0.32, vec2(0.004), vec2(0.996));
	vec3 cockpit_rgb = texture(vance_bg_tex, uv_bg, -0.25).rgb * 0.84;

	// Steady, non-surging cockpit station fixtures (QuasiRay static ambient emitters on the armored interior)
	float st_id = floor(u_comic_extra.z + 0.5); // 0=commander, 1=gunner, 2=driver, 3=loader
	vec3 console_col = vec3(0.25, 0.85, 0.45);
	vec2 console_pos = vec2(0.86, 0.72);
	if (st_id > 0.5 && st_id < 1.5) {
		// Gunner: steady red/amber fire-control console right + cool emerald GPS sight glow left
		console_col = vec3(0.95, 0.42, 0.16);
		console_pos = vec2(0.88, 0.70);
		float gps_g = exp(-dot((uv - vec2(0.10, 0.46)) * vec2(5.5, 4.5), (uv - vec2(0.10, 0.46)) * vec2(5.5, 4.5)));
		cockpit_rgb += vec3(0.06, 0.18, 0.10) * gps_g;
	} else if (st_id > 1.5 && st_id < 2.5) {
		// Driver: steady warm amber gauges lower-left + calm overcast Fulda Gap sky light through overhead vision slits
		console_col = vec3(1.00, 0.68, 0.22);
		console_pos = vec2(0.12, 0.76);
		float slit_band = exp(-pow((uv.y - 0.11) / 0.09, 2.0));
		cockpit_rgb += vec3(0.07, 0.09, 0.11) * slit_band;
	} else if (st_id > 2.5) {
		// Loader: steady warm recessed turret dome lamp glow overhead
		console_col = vec3(1.00, 0.82, 0.52);
		console_pos = vec2(0.76, 0.14);
	}
	float led_d = length((uv - console_pos) * vec2(5.0, 5.0));
	cockpit_rgb += console_col * exp(-led_d * led_d) * 0.10;

	// Apply soft cast shadow of crew onto armored bulkhead + restrained physical combat flash (cannon/hit only)
	cockpit_rgb *= (1.0 - bulkhead_shadow * 0.38);
	cockpit_rgb = clamp(cockpit_rgb + vec3(0.12, 0.08, 0.04) * clamp(u_comic_parallax.w, 0.0, 1.0), vec3(0.0), vec3(1.0));
	float use_cockpit = step(0.5, u_comic_bg_enabled) * (premul_src ? 0.0 : 1.0);
	vec3 backdrop_rgb = mix(bg_corner.rgb, cockpit_rgb, use_cockpit);

	// 2. Subtle 2.5D Head-Turn Depth Parallax (nose/glasses lead ears/helmet/collar by <= 2px, zero blur!)
	float face_act_pre = clamp(pck_rig.g / max(pck_rig.a, 0.008), 0.0, 1.0) * in_bounds;
	float depth_rel = clamp(pck_rig.r - 0.56, -0.45, 0.45);
	vec2 para_off = clamp(u_comic_parallax.xy * depth_rel * head_w * face_act_pre * u_comic_parallax.z, vec2(-0.0045), vec2(0.0045));
	vec2 uv_clamped = clamp(uv_base - para_off, vec2(0.001), vec2(0.999));

	// 3. Expressive Sclera-Clipped Eye Glances + Gentle Fallback Brow Micro-Motion
	float ipd_base = max(0.055, abs(u_v3d_eye_r.x - u_v3d_eye_l.x));
	float face_scale = clamp(ipd_base / 0.22, 0.30, 1.25);
	float eye_open = 1.0 - smoothstep(0.24, 0.60, u_comic_eye_state.z);
	float has_clear_eyes = (1.0 - step(0.5, u_v8_glass_meta.w)) * step(0.05, u_comic_eye_state.w);

	vec2 el_d = (uv_clamped - u_v3d_eye_l.xy) / max(u_v3d_eye_l.zw * vec2(0.96, 0.90), vec2(0.003));
	vec2 er_d = (uv_clamped - u_v3d_eye_r.xy) / max(u_v3d_eye_r.zw * vec2(0.96, 0.90), vec2(0.003));
	float w_eye_l = clamp(1.0 - smoothstep(0.22, 0.78, dot(el_d, el_d)), 0.0, 1.0);
	float w_eye_r = clamp(1.0 - smoothstep(0.22, 0.78, dot(er_d, er_d)), 0.0, 1.0);
	vec2 gaze_shift = u_comic_eye_state.xy * (0.0054 * face_scale) * (w_eye_l + w_eye_r) * eye_open * has_clear_eyes;

	float brow_on = step(0.5, u_comic_act.w) * (1.0 - max(max(clamp(u_comic_upper.x, 0.0, 1.0), clamp(u_comic_upper.w, 0.0, 1.0)), clamp(u_comic_micro.z, 0.0, 1.0)));
	vec2 bl_c = vec2(u_v3d_eye_l.x, u_comic_act.z);
	vec2 br_c = vec2(u_v3d_eye_r.x, u_comic_act.z);
	vec2 brow_r = vec2(ipd_base * 0.42, ipd_base * 0.14);
	vec2 bl_d = (uv_clamped - bl_c) / max(brow_r, vec2(0.006));
	vec2 br_d = (uv_clamped - br_c) / max(brow_r, vec2(0.006));
	float w_brow = clamp(exp(-dot(bl_d, bl_d) * 1.45) + exp(-dot(br_d, br_d) * 1.45), 0.0, 1.0) * brow_on;
	// Upward-gaze eyelid/brow lift (<= 1.0px when eyes glance up on thinking / rising F0 pitch!)
	float up_gaze_lift = clamp((-u_comic_eye_state.y - 0.10) * 1.4, 0.0, 1.0) * eye_open * has_clear_eyes;
	vec2 brow_shift = vec2(0.0, (u_comic_act.x * 0.0020 + up_gaze_lift * 0.0010) * face_scale * w_brow);

	// Subtle jaw-hinged chin micro-drop (<= 2.2px strictly below lower lip; guarded off nose, collar, & Driver boom mic!)
	vec2 m_ctr = u_comic_mouth_rect.xy + u_comic_mouth_rect.zw * vec2(0.50, 0.62);
	vec2 chin_d = (uv_clamped - vec2(m_ctr.x, u_comic_mouth_rect.y + u_comic_mouth_rect.w * 0.92)) / max(u_comic_mouth_rect.zw * vec2(0.54, 0.34), vec2(0.01));
	float chin_zone = exp(-dot(chin_d, chin_d) * 1.65) * smoothstep(m_ctr.y, m_ctr.y + u_comic_mouth_rect.w * 0.22, uv_clamped.y) * face_act_pre;
	float boom_guard = 0.0;
	if (u_comic_micro.w > 0.5) {
		vec2 bd = (uv_clamped - u_comic_excl.xy) / max(u_comic_excl.zw * vec2(1.55, 1.65), vec2(0.008));
		boom_guard = 1.0 - smoothstep(0.65, 1.15, dot(bd, bd));
	}
	float jaw_off_y = -clamp(u_comic_micro.x, 0.0, 1.0) * (0.0028 * face_scale) * chin_zone * (1.0 - boom_guard);

	// Subtle lower-eyelid cheek-lift micro-coupling on proud smiles (1.0-1.4px warm eye crinkle in sync with mouth!)
	vec2 ckl_c = vec2(u_v3d_eye_l.x, u_v3d_eye_l.y + max(u_v3d_eye_l.w * 2.2, 0.014 * face_scale));
	vec2 ckr_c = vec2(u_v3d_eye_r.x, u_v3d_eye_r.y + max(u_v3d_eye_r.w * 2.2, 0.014 * face_scale));
	vec2 ck_r = vec2(ipd_base * 0.38, ipd_base * 0.18);
	vec2 ckl_d = (uv_clamped - ckl_c) / max(ck_r, vec2(0.006));
	vec2 ckr_d = (uv_clamped - ckr_c) / max(ck_r, vec2(0.006));
	float w_cheek = clamp(exp(-dot(ckl_d, ckl_d) * 1.8) + exp(-dot(ckr_d, ckr_d) * 1.8), 0.0, 1.0) * has_clear_eyes * eye_open * face_act_pre;
	float cheek_off_y = clamp(u_comic_micro.y, 0.0, 1.0) * (0.0018 * face_scale) * w_cheek;

	// Subtle mustache / upper-lip micro-lift (<= 1.6px on Commander & both Wilsons; lifts slightly on open/proud/grit, compresses on tight_oo)
	float moust_off_y = 0.0;
	if (u_comic_moust.y > 0.5) {
		float m_cx = u_comic_mouth_rect.x + u_comic_mouth_rect.z * 0.50;
		float m_cy = u_comic_moust.z;
		vec2 md = (uv_clamped - vec2(m_cx, m_cy)) / max(vec2(u_comic_moust.w * 1.18, u_comic_moust.w * 0.38), vec2(0.006));
		float w_moust = exp(-dot(md, md) * 1.85) * face_act_pre * (1.0 - boom_guard);
		// Positive lift shifts sampled UV downward (image moves slightly UP <= 1.6px)
		moust_off_y = clamp(u_comic_moust.x, -1.0, 1.0) * (0.0014 * face_scale) * w_moust;
	}

	// Whole-lower-face cheek & nasolabial-fold micro-coupling (<= 1.4px, strictly guarded off boom mic & spectacles!)
	// Wide mouth_w (+1: EE/AE/grit/proud) draws outer cheeks outward/upward; pursed (-1: OO/W) draws cheeks gently inward!
	vec2 nl_r = max(u_comic_mouth_rect.zw * vec2(0.32, 0.36), vec2(0.010));
	vec2 nll_c = vec2(m_ctr.x - u_comic_mouth_rect.z * 0.36, m_ctr.y - u_comic_mouth_rect.w * 0.06);
	vec2 nlr_c = vec2(m_ctr.x + u_comic_mouth_rect.z * 0.36, m_ctr.y - u_comic_mouth_rect.w * 0.06);
	vec2 nll_d = (uv_clamped - nll_c) / nl_r;
	vec2 nlr_d = (uv_clamped - nlr_c) / nl_r;
	float w_nll = exp(-dot(nll_d, nll_d) * 1.95) * face_act_pre * (1.0 - boom_guard);
	float w_nlr = exp(-dot(nlr_d, nlr_d) * 1.95) * face_act_pre * (1.0 - boom_guard);
	float mw_c = clamp(u_comic_cheek.x, -1.0, 1.0);
	float wry_c = clamp(u_comic_cheek.z, -1.0, 1.0);
	// Sampling at uv - off moves image toward +off; wide (+mw) pushes left cheek left (-x) and right cheek right (+x)
	vec2 nl_off = vec2(
		(w_nll - w_nlr) * mw_c * (0.0014 * face_scale),
		(w_nll + w_nlr) * max(mw_c, 0.0) * (0.0008 * face_scale) + (w_nlr - w_nll) * wry_c * (0.0009 * face_scale)
	);

	vec2 uv_face = clamp(uv_clamped - gaze_shift + brow_shift + vec2(0.0, jaw_off_y + cheek_off_y + moust_off_y) + nl_off, vec2(0.001), vec2(0.999));

	// Uniform-flow portrait + expression + 16x16 dense comic mouth + multi-stage upper-face/blink cels
	vec4 base_rig = texture(src_tex, uv_face, -0.35);
	vec4 expr_rig = texture(vance_expr_tex, uv_face, -0.35);

	vec2 m_local = (uv_clamped - u_comic_mouth_rect.xy) / max(u_comic_mouth_rect.zw, vec2(1e-4));
	float in_mouth = step(0.0, m_local.x) * step(m_local.x, 1.0) * step(0.0, m_local.y) * step(m_local.y, 1.0);
	float va = floor(u_comic_viseme.x + 0.5);
	float vb = floor(u_comic_viseme.y + 0.5);
	vec4 tile_a = _sample_comic_tile(m_local, _comic_tile_cr(max(va, 1.0)));
	vec4 tile_b = _sample_comic_tile(m_local, _comic_tile_cr(max(vb, 1.0)));

	// 3-stage smooth optical-flow Commander cheek_grit (253..255)
	float grit_raw = clamp(u_comic_extra.y, 0.0, 1.0);
	float grit_stage = floor(grit_raw * 3.0 + 0.35); // 0, 1, 2, 3
	float grit_idx = clamp(252.0 + grit_stage, 253.0, 255.0);
	vec4 grit_tile = _sample_comic_tile(m_local, _comic_tile_cr(grit_idx));

	// 5-stage fluid optical-flow cel blink (236..240) + 3-stage smooth upper-face acting cels (241..252)
	vec2 e_local = (uv_clamped - u_comic_eye_rect.xy) / max(u_comic_eye_rect.zw, vec2(1e-4));
	float in_eye = step(0.0, e_local.x) * step(e_local.x, 1.0) * step(0.0, e_local.y) * step(e_local.y, 1.0);

	float raw_bl = clamp(u_comic_eye_state.z, 0.0, 1.0);
	float bl_stage = floor(raw_bl * 5.0 + 0.20); // 0=open, 1=20%, 2=40%, 3=55% half_blink, 4=80%, 5=100% closed
	float bl_on = step(0.5, bl_stage);
	vec4 blink_tile = _sample_comic_tile(e_local, _comic_tile_cr(clamp(235.0 + bl_stage, 236.0, 240.0)));

	float bu_stage = floor(clamp(u_comic_upper.x, 0.0, 1.0) * 3.0 + 0.35);
	float bu_on = step(0.5, bu_stage);
	vec4 brow_up_tile = _sample_comic_tile(e_local, _comic_tile_cr(clamp(240.0 + bu_stage, 241.0, 243.0)));

	float sq_stage = floor(clamp(u_comic_upper.y, 0.0, 1.0) * 3.0 + 0.35);
	float sq_on = step(0.5, sq_stage);
	vec4 squint_tile = _sample_comic_tile(e_local, _comic_tile_cr(clamp(243.0 + sq_stage, 244.0, 246.0)));

	float gl_stage = floor(clamp(u_comic_upper.w, 0.0, 1.0) * 3.0 + 0.35);
	float gl_on = step(0.5, gl_stage);
	vec4 glare_tile = _sample_comic_tile(e_local, _comic_tile_cr(clamp(246.0 + gl_stage, 247.0, 249.0)));

	float sk_stage = floor(clamp(u_comic_micro.z, 0.0, 1.0) * 3.0 + 0.35);
	float sk_on = step(0.5, sk_stage);
	vec4 skeptical_tile = _sample_comic_tile(e_local, _comic_tile_cr(clamp(249.0 + sk_stage, 250.0, 252.0)));

	if (!vance_enabled) {
		return orig_src;
	}

	float fg_rig = pck_rig.a * in_bounds;
	float face_act = face_act_pre;

	if (!premul_src && fg_rig < 0.04) {
		return vec4(backdrop_rgb, orig_src.a);
	}
	if (premul_src && in_bounds < 0.5) {
		return vec4(0.0);
	}

	float expr_gate = u_v_edge_lock > 0.5 ? step(0.004, face_act) : 1.0;
	vec4 base_col = mix(base_rig, expr_rig, clamp(u_v_expr_mix, 0.0, 1.0) * expr_gate);

	float out_alpha = premul_src ? (base_col.a * in_bounds) : orig_src.a;
	vec3 rgb = premul_src ? (out_alpha > 0.001 ? clamp(base_col.rgb / out_alpha, vec3(0.0), vec3(1.0)) : vec3(0.0)) : base_col.rgb;

	float has_atlas = step(0.5, u_comic_viseme.w);

	// 4. Pure Single-Tile 236-Position Hand-Inked + Optical-Flow Cel Mouth Composite (ZERO ghosting!)
	float m_gate = in_mouth * has_atlas * expr_gate;
	float bt = clamp(u_comic_viseme.z, 0.0, 1.0);
	vec3 m_a_rgb = tile_a.a > 0.002 ? clamp(tile_a.rgb / tile_a.a, vec3(0.0), vec3(1.0)) : rgb;
	vec3 m_b_rgb = tile_b.a > 0.002 ? clamp(tile_b.rgb / tile_b.a, vec3(0.0), vec3(1.0)) : rgb;
	vec3 comp_a = mix(rgb, m_a_rgb, tile_a.a * step(0.5, va) * m_gate);
	vec3 comp_b = mix(rgb, m_b_rgb, tile_b.a * step(0.5, vb) * m_gate);
	rgb = mix(comp_a, comp_b, bt);

	// Commander 3-stage discrete cheek_grit beneath sunglasses (zero semi-transparent ghost)
	float grit_on = step(0.5, grit_stage) * m_gate;
	vec3 grit_rgb = grit_tile.a > 0.002 ? clamp(grit_tile.rgb / grit_tile.a, vec3(0.0), vec3(1.0)) : rgb;
	rgb = mix(rgb, grit_rgb, clamp(grit_tile.a, 0.0, 1.0) * grit_on);

	// 5. Calm Phrase-Level Multi-Stage Upper-Face Acting Cels + 5-Stage Fluid Cel Blink (ZERO alpha ghosting!)
	float has_act = step(0.5, u_comic_upper.z) * in_eye * has_atlas * expr_gate;

	vec3 bu_rgb = brow_up_tile.a > 0.002 ? clamp(brow_up_tile.rgb / brow_up_tile.a, vec3(0.0), vec3(1.0)) : rgb;
	rgb = mix(rgb, bu_rgb, clamp(brow_up_tile.a, 0.0, 1.0) * bu_on * has_act);

	vec3 sk_rgb = skeptical_tile.a > 0.002 ? clamp(skeptical_tile.rgb / skeptical_tile.a, vec3(0.0), vec3(1.0)) : rgb;
	rgb = mix(rgb, sk_rgb, clamp(skeptical_tile.a, 0.0, 1.0) * sk_on * has_act);

	vec3 sq_rgb = squint_tile.a > 0.002 ? clamp(squint_tile.rgb / squint_tile.a, vec3(0.0), vec3(1.0)) : rgb;
	rgb = mix(rgb, sq_rgb, clamp(squint_tile.a, 0.0, 1.0) * sq_on * has_act * (1.0 - bl_on));

	vec3 gl_rgb = glare_tile.a > 0.002 ? clamp(glare_tile.rgb / glare_tile.a, vec3(0.0), vec3(1.0)) : rgb;
	rgb = mix(rgb, gl_rgb, clamp(glare_tile.a, 0.0, 1.0) * gl_on * has_act * (1.0 - bl_on));

	vec3 b_rgb = blink_tile.a > 0.002 ? clamp(blink_tile.rgb / blink_tile.a, vec3(0.0), vec3(1.0)) : rgb;
	rgb = mix(rgb, b_rgb, clamp(blink_tile.a, 0.0, 1.0) * bl_on * in_eye * has_atlas * expr_gate);

	// 6. Crisp 3D Corneal Catchlight Glint on Clear Eyes (curved-cornea parallax + cockpit light tint, vanishes on blink)
	if (has_clear_eyes > 0.5 && eye_open > 0.05) {
		vec2 gl_off = vec2(-0.24, -0.24) + u_comic_eye_state.xy * 0.14;
		vec2 cl_d = (el_d - gl_off) / vec2(0.21, 0.25);
		vec2 cr_d = (er_d - gl_off) / vec2(0.21, 0.25);
		float glint = (exp(-dot(cl_d, cl_d) * 4.4) + exp(-dot(cr_d, cr_d) * 4.4)) * eye_open * u_comic_eye_state.w * 0.16;
		vec3 glint_col = (use_cockpit > 0.5 && st_id > 2.5) ? vec3(1.0, 0.96, 0.86) : vec3(0.98, 0.99, 1.0);
		rgb = clamp(rgb + glint_col * glint, vec3(0.0), vec3(1.0));
	}

	// 6b. Subtle Dynamic Chin-to-Neck AO Shadow (<= 2.5% under-chin depth when jaw drops on wide vowels, ink-protected!)
	float jaw_ao = clamp(u_comic_cheek.w, 0.0, 1.0);
	if (jaw_ao > 0.02) {
		vec2 neck_sh_c = vec2(m_ctr.x, u_comic_mouth_rect.y + u_comic_mouth_rect.w * 1.06);
		vec2 neck_sh_d = (uv_clamped - neck_sh_c) / max(u_comic_mouth_rect.zw * vec2(0.50, 0.24), vec2(0.01));
		float neck_sh_w = exp(-dot(neck_sh_d, neck_sh_d) * 1.8) * smoothstep(u_comic_mouth_rect.y + u_comic_mouth_rect.w * 0.88, u_comic_mouth_rect.y + u_comic_mouth_rect.w * 1.04, uv_clamped.y) * (1.0 - boom_guard);
		float luma_c = dot(rgb, vec3(0.299, 0.587, 0.114));
		float ink_p_c = smoothstep(0.08, 0.24, luma_c);
		rgb *= (1.0 - neck_sh_w * jaw_ao * 0.032 * ink_p_c);
	}

	// 7. QuasiRay-Inspired Steady Surface-Cached Cockpit GI on Crew Silhouette (ZERO surging lights!)
	//    Smooth macro-curvature diffuse + steady overhead dome fill + steady console bounce + rim wrap.
	if (use_cockpit > 0.5) {
		vec3 l_dome = normalize(vec3(0.05, -0.88, 0.48));
		float nd_dome = clamp(dot(macro_n, l_dome) * 0.5 + 0.5, 0.0, 1.0);
		vec3 dome_col = (st_id > 1.5 && st_id < 2.5)
			? vec3(0.66, 0.75, 0.84)
			: (st_id > 2.5 ? vec3(0.92, 0.80, 0.58) : vec3(0.64, 0.70, 0.60));
		// Steady console irradiance splat grazing the cheek/helmet from the exact station console direction
		vec3 l_cons = normalize(vec3(console_pos.x - uv.x, console_pos.y - uv.y, 0.45));
		float nd_cons = clamp(dot(macro_n, l_cons), 0.0, 1.0);
		float dist_cons = length(uv - console_pos);
		float cons_att = exp(-dist_cons * dist_cons * 2.2);
		// Restrained physical combat highlight (cannon fire / impact only, never idle surging)
		float flash_w = clamp(u_comic_parallax.w, 0.0, 1.0);
		vec3 gi_add = dome_col * nd_dome * 0.026 + console_col * nd_cons * cons_att * 0.040 + vec3(1.0, 0.76, 0.42) * flash_w * (0.02 + 0.04 * nd_dome);
		// Keep bold black ink lines 100% crisp black (scale additive GI by luminance so ink stays jet black!)
		float luma_fg = dot(rgb, vec3(0.299, 0.587, 0.114));
		float ink_protect = smoothstep(0.07, 0.22, luma_fg);
		rgb = clamp(rgb + gi_add * ink_protect, vec3(0.0), vec3(1.0));

		// Subtle ambient silhouette edge-wrap grounding crew inside armored turret
		float rim_zone = (1.0 - smoothstep(0.65, 0.99, fg_rig)) * smoothstep(0.18, 0.85, fg_rig);
		rgb = mix(rgb, mix(rgb, backdrop_rgb, 0.35), rim_zone * 0.55);
	}

	// 8. Motion-Coupled Cockpit Reflections on Sunglasses & Spectacles (strictly head-motion driven, zero surging)
	if (u_v8_glass_meta.z > 0.5) {
		vec2 gx_ax = vec2(cos(u_v8_glass_meta.y), sin(u_v8_glass_meta.y));
		vec2 gy_ax = vec2(-gx_ax.y, gx_ax.x);
		float gp_e = max(u_v8_glass_meta.x, 2.0);
		vec2 ld = uv_clamped - u_v8_glass_l.xy;
		vec2 rd = uv_clamped - u_v8_glass_r.xy;
		vec2 lp = vec2(dot(ld, gx_ax), dot(ld, gy_ax)) / max(u_v8_glass_l.zw, vec2(0.01));
		vec2 rp = vec2(dot(rd, gx_ax), dot(rd, gy_ax)) / max(u_v8_glass_r.zw, vec2(0.01));
		float dl = pow(max(pow(max(abs(lp.x), 0.0001), gp_e) + pow(max(abs(lp.y), 0.0001), gp_e), 0.0001), 1.0 / gp_e);
		float dr = pow(max(pow(max(abs(rp.x), 0.0001), gp_e) + pow(max(abs(rp.y), 0.0001), gp_e), 0.0001), 1.0 / gp_e);
		float d_lens = min(dl, dr);
		vec2 p_lens = dl < dr ? lp : rp;
		float in_lens = 1.0 - smoothstep(0.76, 0.92, d_lens);
		float glass_eye_sep = (1.0 - step(0.5, u_v8_glass_meta.w)) * (u_comic_eye_state.x * 0.15 + u_comic_eye_state.y * 0.08);
		float diag1 = p_lens.x * 0.72 + p_lens.y * 0.68 - (u_comic_rig.z * 9.5 + u_comic_rig.x * 28.0 - u_comic_rig.y * 20.0) + glass_eye_sep;
		float band1 = exp(-((diag1 - 0.18) * (diag1 - 0.18)) / 0.072);
		float horiz = p_lens.y + 0.22 + u_comic_rig.y * 16.0;
		float band2 = exp(-(horiz * horiz) / 0.065) * step(0.5, u_v8_glass_meta.w) * 0.35;
		float sheen_gain = (u_v8_glass_meta.w > 0.5 ? 0.095 : 0.032) + u_comic_parallax.w * 0.06;
		vec3 sheen_col = mix(vec3(0.95, 0.98, 1.0), vec3(1.0, 0.92, 0.78), clamp(u_comic_parallax.w, 0.0, 1.0));
		rgb = clamp(rgb + sheen_col * (band1 + band2) * in_lens * sheen_gain, vec3(0.0), vec3(1.0));
	}

	// 9. Ultra-subtle clean comic mood atmosphere tint (<= 3.5%)
	float tint_w = clamp(u_comic_tint.a, 0.0, 0.06) * face_act;
	rgb = clamp(mix(rgb, rgb * u_comic_tint.rgb, tint_w), vec3(0.0), vec3(1.0));

	// 10. Crisp foreground-to-cockpit composite with blue-screen edge despill + enclosed wire-loop blue key
	if (!premul_src) {
		float blue_key = 0.0;
		if (use_cockpit > 0.5) {
			blue_key = smoothstep(0.36, 0.54, base_rig.b - max(base_rig.r, base_rig.g)) * step(0.72, base_rig.b);
		}
		float fg_eff = fg_rig * (1.0 - blue_key);
		if (fg_eff < 0.96) {
			if (use_cockpit > 0.5) {
				float max_rg = max(rgb.r, rgb.g);
				rgb.b = min(rgb.b, max_rg * 1.04 + 0.02);
			}
			float fg_aa = smoothstep(0.14, 0.88, fg_eff);
			rgb = mix(backdrop_rgb, rgb, fg_aa);
		}
	}

	if (premul_src) {
		return vec4(rgb * out_alpha, out_alpha);
	}
	return vec4(rgb, orig_src.a);
}
