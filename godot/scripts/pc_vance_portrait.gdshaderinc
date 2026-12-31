// VANCE living portraits (Godot 4). pc_vance_engine.gd picks the drawings; this lays them on the painted plate.
//   - With vance_enabled off the picture comes back untouched (Reduced Motion, and the static comparisons in the tests).
//   - The figure moves as one stiff drawing. One drawing covers his lower face, another his brows and eyes, each painted as
//     part of the same face, so they only fade out at the rim. Nothing is bent or cross-faded.
//   - Every texture is read outside branches, which Metal, OpenGL 4.1 and WebGL2 need to choose a mip level.

uniform bool vance_enabled = false;
uniform sampler2D vance_pbr_packed : filter_linear_mipmap, repeat_disable;  // R depth, G face, A figure
uniform sampler2D vance_sheet : filter_linear_mipmap, repeat_disable;       // the drawings of this face in this mood
uniform sampler2D vance_expr_tex : filter_linear_mipmap, repeat_disable;    // the plate for the mood
uniform sampler2D vance_bg_tex : filter_linear_mipmap, repeat_disable;      // the crewman's station
uniform float u_v_expr_mix = 0.0;          // 1 shows the mood plate, 0 the neutral one
uniform float u_v_edge_lock = 0.0;
uniform float u_comic_bg_enabled = 0.0;

uniform vec4 u_comic_head = vec4(1.0, 1.0, 0.0, 0.0);  // from this picture to the one the face comes from: scale x, y, offset x, y
uniform vec4 u_comic_face = vec4(0.0);     // the oval of a borrowed face: centre, radii. 0 when the plate is the whole figure
uniform vec4 u_sheet_mouth = vec4(0.35, 0.50, 0.30, 0.25);        // where a drawing of the lower face lies: x, y, w, h in the picture
uniform vec4 u_sheet_look = vec4(0.30, 0.32, 0.40, 0.16);         // and one of the brows and eyes
uniform vec4 u_sheet_grid = vec4(7.0, 0.1, 0.07, 0.7);            // columns, height of the one and of the other, where the others begin
uniform vec2 u_sheet_show = vec2(-1.0);    // the numbers of the two on show; -1 is none
uniform vec4 u_comic_nose = vec4(0.0);     // centre and size of a nose that stays the neutral one in every mood
uniform float u_comic_stray = 0.0;         // 1 if the mood plates show stray outlines along the glasses and the microphone
uniform vec4 u_comic_rig = vec4(0.0, 0.0, 0.0, 0.96);             // shift x, y, roll, height of the pivot
uniform float u_comic_lean = 1.0;          // push-in
uniform float u_comic_flash = 0.0;         // light of a hit or of the gun
uniform float u_comic_station = 0.0;       // 0 commander, 1 gunner, 2 driver, 3 loader
uniform float u_comic_glint = 0.0;         // catchlight in open eyes

uniform vec4 u_v3d_eye_l = vec4(0.43, 0.36, 0.02, 0.012);
uniform vec4 u_v3d_eye_r = vec4(0.57, 0.36, 0.02, 0.012);
uniform vec4 u_v8_glass_l = vec4(0.45, 0.35, 0.05, 0.04);
uniform vec4 u_v8_glass_r = vec4(0.59, 0.35, 0.05, 0.04);
uniform vec4 u_v8_glass_meta = vec4(2.8, 0.0, 0.0, 0.0);          // corner power, roll, has glasses, opaque

// One drawing at this point of the picture, and how much it counts: all of it, but for a rim that fades into the plate.
vec4 _drawing(vec2 uv, vec4 rect, float number, float top, float tall, out float counts) {
	vec2 at = (uv - rect.xy) / max(rect.zw, vec2(1e-4));
	vec2 rim = smoothstep(vec2(0.0), vec2(0.085), min(at, vec2(1.0) - at));
	counts = rim.x * rim.y * step(-0.5, number);
	float k = max(floor(number + 0.5), 0.0);
	float row = floor(k / u_sheet_grid.x);
	vec2 cell = vec2(k - row * u_sheet_grid.x, row) + clamp(at, vec2(0.004), vec2(0.996));
	return texture(vance_sheet, vec2(cell.x / u_sheet_grid.x, top + cell.y * tall), -0.35);
}

// Where a point lies on his glasses: x, y from the centre of the nearer lens, and how far out. The frame ends at about 0.9.
vec3 _glasses(vec2 uv) {
	vec2 along = vec2(cos(u_v8_glass_meta.y), sin(u_v8_glass_meta.y));
	mat2 turn = mat2(along, vec2(-along.y, along.x));
	vec2 l = (uv - u_v8_glass_l.xy) * turn / max(u_v8_glass_l.zw, vec2(0.01));
	vec2 r = (uv - u_v8_glass_r.xy) * turn / max(u_v8_glass_r.zw, vec2(0.01));
	float p = max(u_v8_glass_meta.x, 2.0);
	vec2 pl = pow(max(abs(l), vec2(0.0001)), vec2(p));
	vec2 pr = pow(max(abs(r), vec2(0.0001)), vec2(p));
	float dl = pow(max(pl.x + pl.y, 0.0001), 1.0 / p);
	float dr = pow(max(pr.x + pr.y, 0.0001), 1.0 / p);
	return dl < dr ? vec3(l, dl) : vec3(r, dr);
}

vec4 vance_evaluate_portrait(sampler2D src_tex, vec2 uv, bool premul_src) {
	vec4 orig_src = texture(src_tex, uv);

	// 1. Move the whole figure. Wilson's forearms stay on his desk.
	float pin = premul_src ? smoothstep(0.95, 0.74, uv.y) : 1.0;
	vec2 pivot = vec2(0.50, u_comic_rig.w);
	float roll = u_comic_rig.z * pin;
	vec2 from = (uv - pivot) / mix(1.0, max(u_comic_lean, 0.96), pin);
	vec2 uv_rig = pivot + vec2(from.x * cos(roll) - from.y * sin(roll), from.x * sin(roll) + from.y * cos(roll)) - u_comic_rig.xy * pin;
	// The crew are cut off by the edge of their picture, so a move repeats that edge instead of opening a gap behind it.
	uv_rig = premul_src ? vec2(uv_rig.x, min(uv_rig.y, 0.998)) : clamp(uv_rig, vec2(0.002), vec2(0.998));
	float in_bounds = step(0.0, uv_rig.x) * step(uv_rig.x, 1.0) * step(0.0, uv_rig.y) * step(uv_rig.y, 1.0);
	vec2 uv_face = clamp(uv_rig, vec2(0.001), vec2(0.999));

	// 2. Read everything.
	vec4 pack = texture(vance_pbr_packed, uv_face);
	float d_l = texture(vance_pbr_packed, clamp(uv_face - vec2(0.028, 0.0), vec2(0.002), vec2(0.998))).r;
	float d_r = texture(vance_pbr_packed, clamp(uv_face + vec2(0.028, 0.0), vec2(0.002), vec2(0.998))).r;
	float d_u = texture(vance_pbr_packed, clamp(uv_face - vec2(0.0, 0.028), vec2(0.002), vec2(0.998))).r;
	float d_d = texture(vance_pbr_packed, clamp(uv_face + vec2(0.0, 0.028), vec2(0.002), vec2(0.998))).r;
	float face = textureLod(vance_pbr_packed, uv_face, 0.0).g;   // a threshold is taken from this one, so it is read as painted
	float shadow = textureLod(vance_pbr_packed, clamp(uv_face - vec2(0.026, 0.034), vec2(0.002), vec2(0.998)), 4.0).a;
	float inside = textureLod(vance_pbr_packed, uv_face, 2.5).a;   // under 1 near the outline
	vec4 bg_corner = texture(src_tex, vec2(0.02, 0.02));
	vec2 uv_bg = clamp((uv - vec2(0.5)) / 1.045 + vec2(0.5) - u_comic_rig.xy * 0.32, vec2(0.004), vec2(0.996));
	vec3 cockpit_rgb = texture(vance_bg_tex, uv_bg, -0.25).rgb * 0.84;
	vec4 base_rig = texture(src_tex, uv_face, -0.35);
	vec2 uv_head = uv_face * u_comic_head.xy + u_comic_head.zw;
	vec4 expr_rig = texture(vance_expr_tex, uv_head, -0.35);
	float in_mouth;
	float in_look;
	vec4 mouth = _drawing(uv_head, u_sheet_mouth, u_sheet_show.x, 0.0, u_sheet_grid.y, in_mouth);
	vec4 look = _drawing(uv_head, u_sheet_look, u_sheet_show.y, u_sheet_grid.w, u_sheet_grid.z, in_look);

	if (!vance_enabled) return orig_src;

	// 3. The crewman's station, lit by its own steady instruments.
	float st_id = floor(u_comic_station + 0.5);
	vec3 console_col = vec3(0.25, 0.85, 0.45);
	vec2 console_pos = vec2(0.86, 0.72);
	if (st_id > 0.5 && st_id < 1.5) {
		// Gunner: red and amber fire control on the right, the green glow of the sight on the left.
		console_col = vec3(0.95, 0.42, 0.16);
		console_pos = vec2(0.88, 0.70);
		vec2 g = (uv - vec2(0.10, 0.46)) * vec2(5.5, 4.5);
		cockpit_rgb += vec3(0.06, 0.18, 0.10) * exp(-dot(g, g));
	} else if (st_id > 1.5 && st_id < 2.5) {
		// Driver: amber gauges low on the left, grey sky through the vision slits.
		console_col = vec3(1.00, 0.68, 0.22);
		console_pos = vec2(0.12, 0.76);
		cockpit_rgb += vec3(0.07, 0.09, 0.11) * exp(-pow((uv.y - 0.11) / 0.09, 2.0));
	} else if (st_id > 2.5) {
		// Loader: the turret's dome lamp overhead.
		console_col = vec3(1.00, 0.82, 0.52);
		console_pos = vec2(0.76, 0.14);
	}
	float led_d = length((uv - console_pos) * vec2(5.0, 5.0));
	float flash_w = clamp(u_comic_flash, 0.0, 1.0);
	cockpit_rgb += console_col * exp(-led_d * led_d) * 0.10;
	cockpit_rgb *= 1.0 - shadow * 0.38;
	cockpit_rgb = clamp(cockpit_rgb + vec3(0.12, 0.08, 0.04) * flash_w, vec3(0.0), vec3(1.0));
	float use_cockpit = step(0.5, u_comic_bg_enabled) * (premul_src ? 0.0 : 1.0);
	vec3 backdrop_rgb = mix(bg_corner.rgb, cockpit_rgb, use_cockpit);

	float fg_rig = mix(mix(pack.a, look.a, in_look), mouth.a, in_mouth) * in_bounds;   // a chin that drops takes his outline with it
	if (!premul_src && fg_rig < 0.04) return vec4(backdrop_rgb, orig_src.a);
	if (premul_src && in_bounds < 0.5) return vec4(0.0);

	// 4. The plate, then the drawings on it.
	float gate = u_v_edge_lock > 0.5 ? step(0.004, clamp(face / max(pack.a, 0.008), 0.0, 1.0)) : 1.0;
	float plate = clamp(u_v_expr_mix, 0.0, 1.0) * gate;
	if (u_comic_nose.z > 0.0) {
		vec4 around = textureLod(vance_pbr_packed, uv_face, 3.2);
		float inner = smoothstep(0.80, 0.97, around.g / max(around.a, 0.01));
		plate *= smoothstep(0.66, 1.0, length((uv_head - u_comic_nose.xy) / u_comic_nose.zw)) * mix(1.0, inner, u_comic_stray);
	}
	vec4 under = mix(base_rig, expr_rig, plate);
	vec4 head = mix(mix(under, look, in_look), mouth, in_mouth);   // the crew in straight colour, Wilson premultiplied
	vec3 rgb = head.rgb;
	float out_alpha = orig_src.a;
	if (premul_src) {
		float alpha = head.a;
		rgb = head.rgb / max(head.a, 0.001);
		if (u_comic_face.z > 0.0) {
			// Only the face is borrowed: it fades into this pose's own neck and hair, and the figure keeps its own outline,
			// but for a chin that drops below it.
			float worn = 1.0 - smoothstep(0.78, 1.0, length((uv_head - u_comic_face.xy) / u_comic_face.zw));
			float over = worn * head.a;
			alpha = clamp(base_rig.a + (head.a - under.a) * worn, 0.0, 1.0);
			rgb = (rgb * over + base_rig.rgb * (1.0 - over)) / max(over + base_rig.a * (1.0 - over), 0.001);
		}
		out_alpha = alpha * in_bounds;
		rgb = clamp(rgb, vec3(0.0), vec3(1.0));
	}
	vec3 lens = u_v8_glass_meta.z > 0.5 ? _glasses(uv_head) : vec3(0.0, 0.0, 2.0);

	// 5. A catchlight in open eyes.
	vec2 el_d = (uv_head - u_v3d_eye_l.xy) / max(u_v3d_eye_l.zw * vec2(0.88, 0.82), vec2(0.003));
	vec2 er_d = (uv_head - u_v3d_eye_r.xy) / max(u_v3d_eye_r.zw * vec2(0.88, 0.82), vec2(0.003));
	vec2 gl_l = (el_d + vec2(0.24)) / vec2(0.21, 0.25);
	vec2 gl_r = (er_d + vec2(0.24)) / vec2(0.21, 0.25);
	vec3 glint_col = (use_cockpit > 0.5 && st_id > 2.5) ? vec3(1.0, 0.96, 0.86) : vec3(0.98, 0.99, 1.0);
	rgb = clamp(rgb + glint_col * (exp(-dot(gl_l, gl_l) * 4.4) + exp(-dot(gl_r, gl_r) * 4.4)) * u_comic_glint * 0.16, vec3(0.0), vec3(1.0));

	// 6. The station's light on the crewman. Black ink stays black.
	if (use_cockpit > 0.5) {
		vec3 macro_n = normalize(vec3((d_l - d_r) * 1.8, (d_u - d_d) * 1.8, 0.42));
		float nd_dome = clamp(dot(macro_n, normalize(vec3(0.05, -0.88, 0.48))) * 0.5 + 0.5, 0.0, 1.0);
		vec3 dome_col = (st_id > 1.5 && st_id < 2.5) ? vec3(0.66, 0.75, 0.84) : (st_id > 2.5 ? vec3(0.92, 0.80, 0.58) : vec3(0.64, 0.70, 0.60));
		float nd_cons = clamp(dot(macro_n, normalize(vec3(console_pos.x - uv.x, console_pos.y - uv.y, 0.45))), 0.0, 1.0);
		float dist_cons = length(uv - console_pos);
		vec3 light = dome_col * nd_dome * 0.026 + console_col * nd_cons * exp(-dist_cons * dist_cons * 2.2) * 0.040 + vec3(1.0, 0.76, 0.42) * flash_w * (0.02 + 0.04 * nd_dome);
		rgb = clamp(rgb + light * smoothstep(0.07, 0.22, dot(rgb, vec3(0.299, 0.587, 0.114))), vec3(0.0), vec3(1.0));
		float rim_zone = (1.0 - smoothstep(0.65, 0.99, fg_rig)) * smoothstep(0.18, 0.85, fg_rig);
		rgb = mix(rgb, mix(rgb, backdrop_rgb, 0.35), rim_zone * 0.55);
	}

	// 7. Reflections in glasses, moved only by the head.
	if (u_v8_glass_meta.z > 0.5) {
		float in_lens = 1.0 - smoothstep(0.76, 0.92, lens.z);
		float diag1 = lens.x * 0.72 + lens.y * 0.68 - (u_comic_rig.z * 9.5 + u_comic_rig.x * 28.0 - u_comic_rig.y * 20.0);
		float band1 = exp(-((diag1 - 0.18) * (diag1 - 0.18)) / 0.072);
		float horiz = lens.y + 0.22 + u_comic_rig.y * 16.0;
		float band2 = exp(-(horiz * horiz) / 0.065) * step(0.5, u_v8_glass_meta.w) * 0.35;
		float sheen_gain = (u_v8_glass_meta.w > 0.5 ? 0.095 : 0.032) + u_comic_flash * 0.06;
		vec3 sheen_col = mix(vec3(0.95, 0.98, 1.0), vec3(1.0, 0.92, 0.78), flash_w);
		rgb = clamp(rgb + sheen_col * (band1 + band2) * in_lens * sheen_gain, vec3(0.0), vec3(1.0));
	}

	if (premul_src) return vec4(rgb * out_alpha, out_alpha);

	// 8. Cut the crewman out against his station. The blue he was painted on still shows between the driver's cables and under
	// the loader's jaw. At an outline it is only cut when it is the inked plates' pure blue; painted helmets have a blue light there.
	float cut = fg_rig;
	if (use_cockpit > 0.5) {
		float screen = bg_corner.b - max(bg_corner.r, bg_corner.g);
		vec3 painted = mix(mix(base_rig.rgb, look.rgb, in_look), mouth.rgb, in_mouth);
		vec2 gap = st_id > 2.5 ? (uv_face - vec2(0.249, 0.698)) / vec2(0.026, 0.030) : (uv_face - vec2(0.192, 0.687)) / vec2(0.085, 0.105);
		float hole = st_id > 1.5 ? step(dot(gap, gap), 1.0) : 0.0;
		float rim = 1.0 - smoothstep(0.90, 0.99, inside);
		cut *= 1.0 - max(hole, rim * step(0.3, screen)) * smoothstep(0.55, 0.90, (painted.b - max(painted.r, painted.g)) / max(screen, 0.085));
		rgb.b = mix(rgb.b, min(rgb.b, max(rgb.r, rgb.g) * 1.04 + 0.02), max(hole, rim));
	}
	rgb = mix(backdrop_rgb, rgb, smoothstep(0.14, 0.88, cut));
	return vec4(rgb, orig_src.a);
}
