shader_type spatial;
render_mode unshaded,cull_disabled,depth_draw_opaque,fog_disabled;

// Exact Tactical sun direction (matches pc_tactical_vehicles.gdshader & pc_tactical_light.gdshaderinc).
const vec3 TV_SUN_RAW = vec3(-0.58,0.34,0.74);
const vec3 TV_SUN_DIR = vec3(-0.579134,0.339492,0.738895);

uniform bool range_mode=false;
uniform bool is_glass=false;
uniform bool has_albedo_tex=false;
uniform bool has_normal_tex=false;
uniform bool has_orm_tex=false;
uniform sampler2D albedo_tex: source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex: filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex: filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 base_color_factor=vec4(1.0);
uniform float roughness_factor=0.85;
uniform float metallic_factor=0.0;

// Tripo glTF node-local animation -> Tripo root -> Abrams DOS model space
uniform mat3 node_basis=mat3(1.0);
uniform vec3 node_origin=vec3(0.0);
uniform mat3 align_basis=mat3(1.0);
uniform mat3 align_normal_basis=mat3(1.0);
uniform vec3 align_origin=vec3(0.0);
uniform vec2 dos_z_range=vec2(0.0,100.0);

// In-game replay uniforms (identical contract to pc_tactical_vehicles.gdshader)
uniform sampler2D source_ownership: filter_nearest, repeat_disable;
uniform mat3 camera_to_local=mat3(1.0);
uniform vec3 world_origin=vec3(0.0);
uniform bool camera_basis_ready=false;
uniform float instance_owner=0.0;
uniform bool strict_source_coverage=false;
uniform mat3 source_group_basis=mat3(1.0);
uniform vec3 source_group_origin=vec3(0.0);
uniform vec4 fire_glow=vec4(0.0);

varying vec3 original_view;
varying vec3 world_normal;
varying vec3 range_rel;
varying float authored_height;

vec3 tv_out(vec3 srgb) {
	vec3 c=clamp(srgb,vec3(0.0),vec3(1.0));
	return OUTPUT_IS_SRGB ? c : pow(c,vec3(2.2));
}

void vertex() {
	vec3 g_pos=node_origin+node_basis*VERTEX;
	vec3 g_nrm=normalize(node_basis*NORMAL);
	vec3 dos_pos=align_origin+align_basis*g_pos;
	vec3 dos_nrm=normalize(align_normal_basis*g_nrm);
	float z_span=max(dos_z_range.y-dos_z_range.x,0.001);
	authored_height=clamp((dos_pos.z-dos_z_range.x)/z_span,0.0,1.0);

	if(range_mode) {
		VERTEX=dos_pos;
		vec3 wn=normalize(mat3(MODEL_MATRIX)*dos_nrm);
		world_normal=normalize(vec3(wn.x,wn.z,wn.y));
		vec3 off=(MODEL_MATRIX*vec4(VERTEX,1.0)).xyz-CAMERA_POSITION_WORLD;
		range_rel=vec3(off.x,off.z,off.y)*16.0;
		original_view=vec3(0.0);
	} else {
		vec3 raw=source_group_origin+source_group_basis*dos_pos;
		original_view=raw;
		vec3 cn=normalize(source_group_basis*dos_nrm);
		vec3 ln=camera_basis_ready ? (camera_to_local*cn) : cn;
		world_normal=normalize(vec3(ln.x,-ln.y,ln.z));
		range_rel=vec3(0.0);
		VERTEX=vec3(raw.x,raw.z,-raw.y)/64.0;
	}
}

void fragment() {
	vec2 dx=dFdx(UV);
	vec2 dy=dFdy(UV);
	vec3 relative;
	if(range_mode) {
		relative=range_rel;
	} else {
		vec3 local=camera_basis_ready ? (camera_to_local*original_view) : original_view;
		relative=vec3(local.x,-local.y,local.z);
	}
	vec3 px=dFdx(relative);
	vec3 py=dFdy(relative);

	if(!range_mode) {
		vec3 owner=texture(source_ownership,SCREEN_UV).rgb;
		vec2 packed=round(owner.rg*255.0);
		float source_id=packed.x+packed.y*256.0;
		float coverage=round(owner.b*255.0);
		bool own_surface=abs(source_id-instance_owner)<0.25 && (coverage==8.0 || coverage==255.0);
		bool earlier_background=!strict_source_coverage && source_id<instance_owner-0.25 && coverage==0.0;
		if(!own_surface && !earlier_background) discard;
	}

	vec3 n_smooth=normalize(world_normal);
	if(!FRONT_FACING) n_smooth=-n_smooth;
	vec3 eye=normalize(-relative);
	// Lighting that tips past the horizon belongs to an edge, so bend it back there. Turn it over only when
	// the triangle itself faces the other way; screen derivatives say which side is in view.
	if(!is_glass) {
		vec3 side=cross(px,py);
		if(dot(side,eye)<0.0) side=-side;
		if(dot(n_smooth,side)<-0.25*length(side)) n_smooth=-n_smooth;
		float tip=dot(n_smooth,eye);
		if(tip<0.02) n_smooth=normalize(n_smooth-(tip-0.02)*eye);
	}

	// Tangent-space normal map perturbation (glTF convention: +X right, +Y down -> flip bitangent sign)
	vec3 normal=n_smooth;
	if(has_normal_tex && !is_glass) {
		vec3 map=textureGrad(normal_tex,UV,dx,dy).rgb*2.0-1.0;
		float det=dx.x*dy.y-dx.y*dy.x;
		float area=length(dx)*length(dy);
		if(area>1e-12 && abs(det)>area*0.0001) {
			vec3 t=(px*dy.y-py*dx.y)/det;
			vec3 b=(py*dx.x-px*dy.x)/det;
			t-=n_smooth*dot(n_smooth,t);
			b-=n_smooth*dot(n_smooth,b);
			if(dot(t,t)>1e-8 && dot(b,b)>1e-8) {
				t=normalize(t);
				float hand=dot(cross(n_smooth,t),b)<0.0 ? -1.0 : 1.0;
				b=normalize(cross(n_smooth,t))*hand;
				vec3 mapped=normalize(t*map.x-b*map.y+n_smooth*max(map.z,0.08));
				normal=normalize(mix(n_smooth,mapped,0.85));
			}
		}
	}

	vec4 base_s=base_color_factor;
	if(has_albedo_tex) {
		base_s*=textureGrad(albedo_tex,UV,dx,dy);
	}
	vec3 srgb=OUTPUT_IS_SRGB ? base_s.rgb : pow(max(base_s.rgb,vec3(0.0)),vec3(1.0/2.2));

	float ao=1.0;
	float rough=clamp(roughness_factor,0.05,1.0);
	float metal=clamp(metallic_factor,0.0,1.0);
	if(has_orm_tex) {
		vec3 orm=textureGrad(orm_tex,UV,dx,dy).rgb;
		ao=mix(1.0,clamp(orm.r,0.25,1.0),0.65);
		rough=clamp(orm.g*roughness_factor,0.08,1.0);
		metal=clamp(orm.b*metallic_factor,0.0,1.0);
	}

	// Abrams Tactical daylight PBR lighting (sun + sky hemisphere + ground bounce + GGX-style specular)
	float ndl=max(dot(normal,TV_SUN_DIR),0.0);
	float ndv=max(dot(normal,eye),0.001);
	vec3 half_v=normalize(TV_SUN_DIR+eye);
	float ndh=max(dot(normal,half_v),0.0);
	float vdh=max(dot(eye,half_v),0.0);

	float hemi=clamp(normal.z*0.5+0.5,0.0,1.0);
	vec3 sky_col=vec3(0.58,0.68,0.79);
	vec3 ground_col=vec3(0.32,0.34,0.26);
	vec3 sun_col=vec3(1.18,1.12,1.00);
	vec3 ambient=mix(ground_col,sky_col,hemi)*0.56*ao;

	// Diffuse + wrap for subtle bounced skylight on armor facets
	float wrap_ndl=clamp((dot(normal,TV_SUN_DIR)+0.12)/1.12,0.0,1.0);
	vec3 diff_albedo=srgb*(1.0-metal*0.85);
	vec3 f0=mix(vec3(0.04),srgb,metal);
	vec3 fresnel=f0+(vec3(1.0)-f0)*pow(1.0-vdh,5.0);

	float a2=max(rough*rough,0.004);
	float spec_pow=max(2.0/a2-2.0,4.0);
	float spec_norm=(spec_pow+2.0)/(8.0*3.14159265);
	vec3 spec=fresnel*pow(ndh,min(spec_pow,192.0))*spec_norm*ndl*sun_col*mix(0.45,1.15,1.0-rough);

	// Environment reflection approximation (sky-ground split)
	vec3 refl_dir=reflect(-eye,normal);
	float r_hemi=clamp(refl_dir.z*0.5+0.5,0.0,1.0);
	vec3 env_col=mix(vec3(0.24,0.27,0.22),vec3(0.76,0.84,0.92),smoothstep(0.35,0.78,r_hemi));
	vec3 env_spec=fresnel*env_col*(1.0-rough*0.75)*mix(0.22,0.78,metal)*ao;

	vec3 lit=diff_albedo*(ambient+sun_col*wrap_ndl*0.82*ao)+spec+env_spec;

	// Footing contact grounding AO (matches pc_tactical_vehicles.gdshader)
	if(range_mode || camera_basis_ready) {
		float footing=(1.0-smoothstep(0.0,0.28,authored_height))*0.52+(1.0-smoothstep(0.0,0.09,authored_height))*0.48;
		float grounding=1.0-footing*mix(0.12,0.34,1.0-hemi);
		lit*=grounding;
	}

	if(is_glass) {
		float g_fresnel=0.14+0.78*pow(1.0-ndv,4.0);
		vec3 glass_col=mix(srgb*0.55,env_col*1.08+spec*1.4,g_fresnel);
		ALBEDO=tv_out(glass_col);
		ALPHA=clamp(base_color_factor.a+g_fresnel*0.36,0.14,0.72);
	} else {
		// Soft filmic shoulder to prevent blown highlights under Tactical sun
		lit=lit/(1.0+max(lit-vec3(0.85),vec3(0.0))*0.42);
		ALBEDO=tv_out(lit);
		ALPHA=1.0;
	}

	// Battlefield fire spill
	if(fire_glow.w>0.001) {
		vec3 fd=fire_glow.xyz-relative;
		float atten=fire_glow.w/(1.0+dot(fd,fd)/(576.0*576.0));
		ALBEDO+=tv_out(vec3(1.0,0.46,0.16))*atten*0.35;
	}

	// Atmospheric haze (in-game only, starts 600 units out, matches pc_tactical_vehicles.gdshader)
	if(!range_mode && camera_basis_ready && world_origin.z>0.0) {
		float dist=length(relative);
		if(dist>600.0) {
			float start_z=max(world_origin.z,0.0);
			float end_z=max(world_origin.z+relative.z,0.0);
			float ea=exp2(-start_z/512.0);
			float eb=exp2(-end_z/512.0);
			float dz=(end_z-start_z)/512.0;
			float dens=0.35+0.65*clamp(abs(dz)<0.002 ? (ea+eb)*0.5 : (ea-eb)/(dz*0.69314718),0.0,1.0);
			float haze=clamp((1.0-exp2(-max(dist-600.0,0.0)/9000.0))*dens*0.14,0.0,0.14);
			vec3 dir=relative/max(dist,0.0001);
			float hd=dot(dir,TV_SUN_DIR);
			float warm=max(hd,0.0); warm*=warm;
			float cool=max(-hd,0.0); cool*=cool;
			vec3 air=mix(vec3(0.71,0.77,0.825),vec3(0.825,0.81,0.745),warm)*mix(vec3(1.0),vec3(0.985,1.0,1.012),cool);
			ALBEDO=mix(ALBEDO,tv_out(air),haze);
		}
	}
}
