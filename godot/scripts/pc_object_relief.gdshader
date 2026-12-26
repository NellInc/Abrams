shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// The models' relief is drawn for one set of axes on each triangle, worked
// out from the artwork as pc_tactical_tripo.gdshader does and mixed in just
// as strongly. The standard material blends the axes between corners and
// bends the light wherever the artwork is skewed. Both sides are drawn, as in
// the game: a window opening shows the inside of the plates round it.
uniform vec4 base_color : source_color = vec4(1.0);
uniform float roughness = 1.0;
uniform float metallic = 1.0;
uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

void fragment() {
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec3 px = dFdx(VERTEX);
	vec3 py = dFdy(VERTEX);
	ALBEDO = base_color.rgb * texture(albedo_tex, UV).rgb;
	vec3 orm = texture(orm_tex, UV).rgb;
	ROUGHNESS = orm.g * roughness;
	METALLIC = orm.b * metallic;
	AO = mix(1.0, clamp(orm.r, 0.25, 1.0), 0.65);  // the contact shading, as strong as in the game
	vec3 n = normalize(NORMAL);
	float det = dx.x * dy.y - dx.y * dy.x;
	float area = length(dx) * length(dy);
	if (area > 1e-12 && abs(det) > area * 0.0001) {
		vec3 t = (px * dy.y - py * dx.y) / det;
		vec3 b = (py * dx.x - px * dy.x) / det;
		t -= n * dot(n, t);
		b -= n * dot(n, b);
		if (dot(t, t) > 1e-12 && dot(b, b) > 1e-12) {
			vec3 map = texture(normal_tex, UV).rgb * 2.0 - 1.0;
			if (!FRONT_FACING) map.xy = -map.xy;  // from behind, the relief is its own mirror image
			t = normalize(t);
			b = cross(n, t) * (dot(cross(n, t), b) < 0.0 ? -1.0 : 1.0);
			vec3 mapped = normalize(t * map.x - b * map.y + n * max(map.z, 0.08));
			NORMAL = normalize(mix(n, mapped, 0.85));
		}
	}
}
