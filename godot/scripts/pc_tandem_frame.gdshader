shader_type canvas_item;
render_mode unshaded;
#include "res://scripts/pc_tactical_field.gdshaderinc"

uniform bool world_enabled = false;
uniform bool ega_upscaled = false;
uniform sampler2D world_texture : filter_nearest, repeat_disable;
uniform sampler2D ui_mask : filter_nearest, repeat_disable;
uniform vec4 camera_rect; // source-pixel x, y, width, height
uniform bool gunner_art_enabled = false;
uniform sampler2D gunner_art : filter_linear, repeat_disable;
uniform vec3 station_art_enabled = vec3(0.0);
uniform sampler2D commander_art : filter_linear, repeat_disable;
uniform sampler2D cupola_art : filter_linear, repeat_disable;
uniform sampler2D driver_art : filter_linear, repeat_disable;
uniform bool driver_assembly_enabled = false;
uniform sampler2D driver_assembly_mask : filter_nearest, repeat_disable;
uniform sampler2D plate_mask : filter_nearest, repeat_disable;
uniform bool genesis_art = false;
uniform bool modern_armour_palette = false;
uniform bool tactical_armour = false;
uniform bool tactical_interior = false;
uniform vec2 tactical_armour_shift=vec2(0.0);
#include "res://scripts/pc_tactical_dynamics.gdshaderinc"
uniform float gunner_pixel_aspect = 1.0;
uniform bool cupola_rail_verified = false;
uniform bool status_art_enabled = false;
uniform bool status_diagram_verified = false;
// Tactical daylight grade, only with the Tactical light active on this frame.
uniform bool tactical_grade = false;
#include "res://scripts/pc_tactical_grade.gdshaderinc"

bool in_box(vec2 p, vec4 box) {
	return all(greaterThanEqual(p, box.xy)) && all(lessThan(p, box.zw));
}

// Renderer-owned vertical anchors align the generated material donors with
// the original silhouettes. They never change the camera or ownership mask.
float gunner_y(float y) {
	if (genesis_art) {
		if (y < 13.0) return y*15.0/13.0;
		if (y < 110.0) return mix(15.0,111.0,(y-13.0)/97.0);
		if (y < 123.0) return mix(111.0,118.0,(y-110.0)/13.0);
		return mix(118.0,200.0,(y-123.0)/77.0);
	}
	if (y < 13.0) return y*20.0/13.0;
	if (y < 110.0) return mix(20.0,94.0,(y-13.0)/97.0);
	if (y < 123.0) return mix(94.0,123.0,(y-110.0)/13.0);
	return y;
}
float driver_y(float y) {
	if (genesis_art) {
		if (y < 18.0) return y*1.5/18.0;
		if (y < 46.0) return mix(1.5,28.0,(y-18.0)/28.0);
		if (y < 77.0) return mix(28.0,60.0,(y-46.0)/31.0);
		if (y < 127.0) return mix(60.0,112.0,(y-77.0)/50.0);
		if (y < 187.0) return mix(112.0,172.0,(y-127.0)/60.0);
		return mix(172.0,192.0,(y-187.0)/13.0);
	}
	if (y < 14.0) return mix(0.0,9.0,y/14.0);
	if (y < 46.0) return mix(9.0,34.0,(y-14.0)/32.0);
	if (y < 77.0) return mix(34.0,66.0,(y-46.0)/31.0);
	if (y < 127.0) return mix(66.0,122.0,(y-77.0)/50.0);
	return mix(122.0,200.0,(y-127.0)/73.0);
}
float cupola_y(float y) {
	if (genesis_art) return y;
	if (y < 85.0) return y*74.0/85.0;
	if (y < 114.0) return mix(74.0,101.0,(y-85.0)/29.0);
	if (y < 159.0) return mix(101.0,146.0,(y-114.0)/45.0);
	return mix(146.0,200.0,(y-159.0)/41.0);
}

vec2 driver_donor(vec2 p) {
	if(tactical_interior)return field_driver_uv(p);
	if (genesis_art && p.y < 18.0) return vec2(50.0,0.5)/vec2(320.0,200.0);
	return vec2(p.x,driver_y(p.y))/vec2(320.0,200.0);
}

bool commander_instrument(vec2 p) {
	return in_box(p,vec4(15.0,62.0,161.0,160.0)) ||
		in_box(p,vec4(14.0,176.0,94.0,194.0)) ||
		in_box(p,vec4(102.0,176.0,163.0,194.0)) ||
		in_box(p,vec4(214.0,81.0,280.0,130.0)) ||
		in_box(p,vec4(212.0,131.0,282.0,143.0)) ||
		in_box(p,vec4(207.0,148.0,289.0,187.0));
}

vec2 commander_donor(vec2 p) {
	if (!genesis_art) return p/vec2(320.0,200.0);
	vec2 q = p;
	if (p.x >= 190.0 && p.x < 305.0 && p.y >= 66.0) {
		q.x = mix(188.0,308.0,(p.x-190.0)/115.0);
		// Ease the wider heading opening into the narrow display surround.
		// Switching x maps at rows 131/143 cut both metal side rails in two.
		float heading = smoothstep(128.0,131.0,p.y)*(1.0-smoothstep(143.0,147.0,p.y));
		float heading_x = p.x<212.0 ? mix(188.0,196.0,(p.x-190.0)/22.0) : (p.x<282.0 ? mix(196.0,297.0,(p.x-212.0)/70.0) : mix(297.0,308.0,(p.x-282.0)/23.0));
		q.x = mix(q.x,heading_x,heading);
		if (p.y < 82.0) q.y = mix(68.5,80.5,(p.y-66.0)/16.0);
		else if (p.y < 128.0) q.y = mix(80.5,121.0,(p.y-82.0)/46.0);
		else if (p.y < 131.0) q.y = mix(121.0,127.5,(p.y-128.0)/3.0);
		else if (p.y < 143.0) q.y = mix(127.5,139.5,(p.y-131.0)/12.0);
		else if (p.y < 147.0) q.y = mix(139.5,146.5,(p.y-143.0)/4.0);
		else if (p.y < 188.0) q.y = mix(146.5,185.0,(p.y-147.0)/41.0);
		else q.y = mix(185.0,200.0,(p.y-188.0)/12.0);
	} else if (p.x < 170.0 && p.y >= 166.0) {
		q.y = p.y<176.0 ? mix(170.0,174.5,(p.y-166.0)/10.0) : (p.y<194.0 ? mix(174.5,192.0,(p.y-176.0)/18.0) : mix(192.0,200.0,(p.y-194.0)/6.0));
		if (p.x<14.0) q.x = p.x*13.0/14.0;
		else if (p.x<94.0) q.x = mix(13.0,91.0,(p.x-14.0)/80.0);
		else if (p.x<102.0) q.x = mix(91.0,101.0,(p.x-94.0)/8.0);
		else if (p.x<163.0) q.x = mix(101.0,162.0,(p.x-102.0)/61.0);
		else q.x = mix(162.0,170.0,(p.x-163.0)/7.0);
	}
	return q/vec2(320.0,200.0);
}

// Registered metalwork only, after original commander live-cell exclusion.
vec4 commander_metal(vec2 p, vec4 art) {
	// Local screw islands replace vertically stretched donor heads. Radius is
	// measured in output space, including the original 4:3 pixel correction.
	for (int side=0; side<2; side++) {
		float cx = side==0 ? 11.0 : 166.0;
		for (int row=0; row<2; row++) {
			float cy = row==0 ? 175.0 : 193.5;
			if (abs(p.x-cx)<3.3 && p.y>=(row==0 ? 169.5 : 191.0) && p.y<(row==0 ? 180.0 : 196.5)) {
				art = texture(commander_art,vec2(side==0 ? 8.0/320.0 : 167.0/320.0,179.0/400.0));
				vec2 d = vec2(p.x-cx,(p.y-cy)*gunner_pixel_aspect);
				float r = length(d);
				if (r<2.5) art.rgb=vec3(0.16);
				if (r<2.15) art.rgb=vec3(0.84);
				if (r<1.75) art.rgb=vec3(0.53);
				if ((abs(d.x)<0.32 && abs(d.y)<1.3) || (abs(d.y)<0.32 && abs(d.x)<1.3)) art.rgb=vec3(0.11);
			}
		}
	}
	return art;
}

// Linear filtering smooths authored Tactical interior plates. Genesis donors
// carry binary contour masks in alpha and retain exact nearest texel sampling.
vec4 sample_station_plate(sampler2D tex, vec2 uv) {
	if (tactical_interior) return texture(tex, uv);
	vec2 dims = vec2(textureSize(tex, 0));
	return texture(tex, (clamp(floor(uv * dims), vec2(0.0), dims - vec2(1.0)) + 0.5) / dims);
}

// The verified opaque Genesis donor carries contour-derived metal coverage in
// alpha. Restore opacity in every mode; only Modern applies the olive paint.
// This keeps the original RGB and avoids a per-fragment loop over loose shapes.
vec4 armour_paint(vec4 art,vec2 p) {
	// Authored RGB is opaque material, never a mask or hardware-alpha channel.
	if (tactical_interior) return vec4(art.rgb,1.0);
	if (!genesis_art) return art;
	float metal = art.a;
	art.a = 1.0;
	if (!modern_armour_palette) return art;
	float luminance = dot(art.rgb,vec3(0.2126,0.7152,0.0722));
	float paint = smoothstep(0.10,0.30,luminance)*(1.0-metal);
	// Monotonic shading retains every illustrated bevel and weathered highlight.
	vec3 olive = luminance*vec3(0.65,0.70,0.46);
	art.rgb = mix(art.rgb,olive,paint);
	if (tactical_armour) {
		// A smooth matte paint ramp softens black deck seams. Contour-proven
		// hardware retains its original silver and dark fittings.
		vec3 finish=field_enamel(vec3(luminance),p,0.0);
		art.rgb=mix(finish,art.rgb,metal);
	}
	return art;
}

bool cupola_rail_pixel(vec2 p) {
	float end_x = p.y<112.0 ? 183.0 : (p.y<113.0 ? 206.0 : (p.y<114.0 ? 230.0 : (p.y<115.0 ? 242.0 : (p.y<116.0 ? 264.0 : 286.0))));
	return p.y>=111.0 && p.y<117.0 && p.x>=159.0 && p.x<end_x;
}

bool status_live_cell(vec2 p) {
	if (in_box(p,vec4(82.0,37.0,105.0,100.0))) return true;
	if (!status_diagram_verified && in_box(p,vec4(123.0,37.0,305.0,100.0))) return true;
	if (p.y>=108.0 && p.y<182.0 && mod(p.y-108.0,13.0)<9.0) {
		return (p.x>=9.0 && p.x<23.0) || (p.x>=32.0 && p.x<156.0) ||
			(p.x>=164.0 && p.x<289.0) || (p.x>=298.0 && p.x<313.0);
	}
	return false;
}

vec2 status_donor(vec2 p) {
	vec2 q = p;
	if (p.y<20.0 || p.x<9.0 || p.x>=313.0) return vec2(0.002,0.002);
	if (p.y>=105.0) return vec2(0.5,0.975);
	if (p.y<105.0) {
		q.y = mix(2.0,86.0,(p.y-20.0)/85.0);
		if (p.y>=32.0 && (p.x<11.0 || p.x>=311.0 || p.y>=103.0)) {
			q = vec2(10.0,5.0); // Genesis green outer frame
		} else if (in_box(p,vec4(123.0,37.0,305.0,100.0))) {
			q.x = mix(119.0,300.0,(p.x-123.0)/182.0);
			q.y = mix(16.0,80.5,(p.y-37.0)/63.0);
		} else if (in_box(p,vec4(18.0,37.0,105.0,100.0))) {
			q.x = mix(20.0,108.0,(p.x-18.0)/87.0);
			q.y = mix(16.0,80.5,(p.y-37.0)/63.0);
		} else if (p.y>=32.0) {
			q = vec2(110.0,40.0); // unmarked black spacing, no duplicate labels
		}
	}
	// Label and lamp cells remain source-owned. Only the unmarked grey frame
	// between them samples this donor, avoiding invented equipment states.
	return q/vec2(320.0,200.0);
}

bool gunner_instrument(vec2 p) {
	return in_box(p,vec4(11.0,139.0,94.0,174.0)) ||
		in_box(p,vec4(11.0,176.0,94.0,194.0)) ||
		in_box(p,vec4(126.0,136.0,193.0,183.0)) ||
		in_box(p,vec4(124.0,184.0,194.0,197.0)) ||
		in_box(p,vec4(224.0,139.0,265.0,193.0)) ||
		in_box(p,vec4(269.0,139.0,310.0,193.0));
}

// Register each illustrated component separately. A whole-image stretch would
// leave the donor's empty display frames behind the original live instruments.
vec2 gunner_donor(vec2 p) {
	if (!genesis_art || p.y < 123.0) return vec2(p.x,gunner_y(p.y));
	vec2 q = p;
	if (p.x < 103.0) {
		q.x = p.x < 11.0 ? p.x*5.5/11.0 : (p.x < 94.0 ? mix(5.5,101.0,(p.x-11.0)/83.0) : mix(101.0,104.0,(p.x-94.0)/9.0));
		if (p.y < 139.0) q.y = mix(118.0,136.4,(p.y-123.0)/16.0);
		else if (p.y < 174.0) q.y = mix(136.4,166.7,(p.y-139.0)/35.0);
		else if (p.y < 176.0) q.y = mix(166.7,170.4,(p.y-174.0)/2.0);
		else if (p.y < 194.0) q.y = mix(170.4,191.6,(p.y-176.0)/18.0);
		else q.y = mix(191.6,200.0,(p.y-194.0)/6.0);
	} else if (p.x < 216.0) {
		// The heading opening is wider than the orientation screen. Flare the
		// intervening bevel continuously instead of cutting both side rails.
		float heading = smoothstep(178.0,184.0,p.y);
		float l = mix(125.0,110.0,heading);
		float r = mix(195.0,210.0,heading);
		q.x = p.x < 124.0 ? mix(104.0,l,(p.x-103.0)/21.0) : (p.x < 194.0 ? mix(l,r,(p.x-124.0)/70.0) : mix(r,216.0,(p.x-194.0)/22.0));
		if (p.y < 136.0) q.y = mix(118.0,130.3,(p.y-123.0)/13.0);
		else if (p.y < 183.0) q.y = mix(130.3,174.6,(p.y-136.0)/47.0);
		else if (p.y < 184.0) q.y = mix(174.6,179.5,p.y-183.0);
		else if (p.y < 197.0) q.y = mix(179.5,193.3,(p.y-184.0)/13.0);
		else q.y = mix(193.3,200.0,(p.y-197.0)/3.0);
	} else {
		// Register the actual bank surround, including its outer diagonal and
		// screws. Stretching a blank silver strip here severed the side frame.
		if (p.x < 224.0) q.x = mix(216.0,221.5,(p.x-216.0)/8.0);
		else if (p.x < 265.0) q.x = mix(221.5,266.4,(p.x-224.0)/41.0);
		else if (p.x < 269.0) q.x = mix(266.4,270.0,(p.x-265.0)/4.0);
		else if (p.x < 310.0) q.x = mix(270.0,314.3,(p.x-269.0)/41.0);
		else q.x = mix(314.3,320.0,(p.x-310.0)/10.0);
		if (p.y < 139.0) q.y = mix(118.0,128.5,(p.y-123.0)/16.0);
		else if (p.y < 193.0) q.y = mix(128.5,191.7,(p.y-139.0)/54.0);
		else q.y = mix(191.7,200.0,(p.y-193.0)/7.0);
	}
	// The outer diagonal metalwork meets the upper shell at identical x/y.
	// Ease only those sides into the lower anchors. Warping the entire panel's
	// x map vertically would shear its screw heads and internal straight edges.
	float side = 1.0-smoothstep(30.0,45.0,p.x)+smoothstep(278.0,292.0,p.x);
	q.x = mix(q.x,p.x,side*(1.0-smoothstep(123.0,136.0,p.y)));
	return q;
}

// Keep the six upper-shell fasteners rigid while the surrounding plate is
// registered to the PC aperture. Donor and screen centres are precomputed from
// the measured source PNG coordinates (85,27), (1500,27), (18,392), (1567,392),
// (98,560), (1487,560) in 1586x992.
const vec2 GUNNER_SCREW_DONOR[6] = vec2[6](
	vec2(17.150063, 5.443548), vec2(302.648172, 5.443548),
	vec2(3.631778, 79.032258), vec2(316.166456, 79.032258),
	vec2(19.773014, 112.903226), vec2(300.025221, 112.903226)
);
const vec2 GUNNER_SCREW_SCREEN[6] = vec2[6](
	vec2(17.150063, 4.717742), vec2(302.648172, 4.717742),
	vec2(3.631778, 77.699261), vec2(316.166456, 77.699261),
	vec2(19.773014, 113.534562), vec2(300.025221, 113.534562)
);

vec2 gunner_fastener(vec2 p, vec2 donor) {
	for (int i=0; i<6; i++) {
		vec2 d = p - GUNNER_SCREW_SCREEN[i];
		if (abs(d.x)<4.4 && abs(d.y)<(i<4 ? 4.4 : 7.0)) {
			float distance_from_screw = length(d/vec2(1.0,i<4 ? 1.0 : 1.7));
			float weight = 1.0-smoothstep(3.3,4.4,distance_from_screw);
			donor = mix(donor,GUNNER_SCREW_DONOR[i]+d*vec2(1.0,gunner_pixel_aspect),weight);
		}
	}
	return donor;
}

// Composite the 3D world view, station plates and moving driver assembly over
// the original PC framebuffer; Scale3x lives in pc_ega_upscale.gdshader.
void fragment() {
	vec2 pixel = UV * vec2(320.0, 200.0);
	bool inside = all(greaterThanEqual(pixel, camera_rect.xy))
		&& all(lessThan(pixel, camera_rect.xy + camera_rect.zw));
	float ui_val = texture(ui_mask, UV).r;
	if (world_enabled && inside && ui_val < 0.5) {
		vec4 world_col = texture(world_texture, (pixel - camera_rect.xy) / camera_rect.zw);
		if (tactical_grade) world_col.rgb = tactical_grade_colour(world_col.rgb);
		COLOR = world_col;
	} else {
		vec4 result = texture(TEXTURE, UV);
		if (ui_val > 0.5) {
		int plate = int(round(texture(plate_mask, UV).r * 255.0));
		// Legacy pilot retains the lower panel; Genesis art protects live cells.
		// Camera geometry comes from the PC, regardless of the artwork's aperture.
		if (gunner_art_enabled && !inside && (pixel.y < 123.0 || (genesis_art && !gunner_instrument(pixel))) && plate == 1) {
			// Explicit texel centres avoid GPU float rounding choosing the previous
			// row when the piecewise anchor lands exactly on a donor-texel boundary.
			vec2 donor = gunner_donor(pixel);
			vec2 sample_uv;
			if (genesis_art) {
				sample_uv = gunner_fastener(pixel,donor)/vec2(320.0,200.0);
			} else {
				// Legacy pilot retains exact nearest texels despite the linear sampler.
				vec2 dimensions = vec2(textureSize(gunner_art,0));
				sample_uv = (floor(donor/vec2(320.0,200.0)*dimensions+0.0001)+0.5)/dimensions;
			}
			vec4 art = texture(gunner_art,sample_uv);
			if (tactical_armour && genesis_art && pixel.y<123.0 && any(notEqual(tactical_armour_shift,vec2(0.0)))) {
				vec2 moving=tactical_armour_sample(pixel,1.0,ui_mask,plate_mask,driver_assembly_mask,false,tactical_armour_shift);
				if(moving.y<123.0 && !in_box(moving,vec4(camera_rect.xy,camera_rect.xy+camera_rect.zw))) {
					// Fixed fastener centres and original donor alpha preserve coverage.
					vec2 moving_uv=gunner_fastener(pixel,gunner_donor(moving))/vec2(320.0,200.0);
					art.rgb=texture(gunner_art,moving_uv).rgb;
				}
			}
			result.rgb = mix(result.rgb, art.rgb, art.a);
		}
		// Other stations may have cockpit occluders inside their view rectangle.
		// Only proven original UI/plate pixels qualify, so scenery is never covered.
		vec4 art = vec4(0.0);
		bool commander_protected = genesis_art ? commander_instrument(pixel) :
			(in_box(pixel,vec4(15.0,62.0,161.0,160.0)) || in_box(pixel,vec4(0.0,166.0,170.0,200.0)) || in_box(pixel,vec4(190.0,66.0,305.0,195.0)));
		if (station_art_enabled.x > 0.5 && plate == 2 && !commander_protected) {
			vec2 donor = commander_donor(pixel);
			if (genesis_art) {
				float half_texel = min(0.5 / max(float(textureSize(commander_art, 0).y), 1.0), 0.25);
				donor.y = clamp(donor.y * 0.5, half_texel, 0.5 - half_texel);
			}
			art = texture(commander_art,donor);
			if (genesis_art) art = commander_metal(pixel,art);
			if (tactical_armour) {
				art.rgb=field_enamel(art.rgb,pixel,0.18);
				// Transform the upper periscope divider struts from shiny pale pipes
				// into matte CARC cast-steel armor mullions with black EPDM glass gaskets.
				float strut_w=1.0-smoothstep(48.0,54.5,pixel.y);
				if (strut_w>0.001) {
					vec2 px=vec2(1.0/320.0,1.0/200.0);
					float l1=texture(ui_mask,UV-vec2(px.x*1.15,0.0)).r;
					float r1=texture(ui_mask,UV+vec2(px.x*1.15,0.0)).r;
					float l2=texture(ui_mask,UV-vec2(px.x*2.4,0.0)).r;
					float r2=texture(ui_mask,UV+vec2(px.x*2.4,0.0)).r;
					float donor_luma=dot(art.rgb,vec3(0.2126,0.7152,0.0722));
					float grain=field_grain(pixel*6.0)*0.014+field_grain(pixel*14.0)*0.007;
					float brow_ao=mix(0.74,1.0,smoothstep(2.0,16.0,pixel.y));
					vec3 mullion=(vec3(0.068,0.088,0.062)+vec3(0.115,0.130,0.088)*clamp(donor_luma*1.15,0.0,1.0)+grain)*brow_ao;
					// Subtle sunward left bevel catchlight vs right shadow recess on the steel body.
					mullion+=vec3(0.042,0.048,0.034)*(1.0-l2)*l1;
					mullion*=mix(1.0,0.72,(1.0-r2)*r1);
					// Recessed vulcanized black EPDM rubber weather-seal gasket against the glass panes.
					float gasket=1.0-min(l1,r1);
					vec3 seal=vec3(0.030,0.034,0.030)+vec3(0.012,0.014,0.011)*(1.0-l1);
					mullion=mix(mullion,seal,gasket*0.92);
					art.rgb=mix(art.rgb,mullion,strut_w);
				}
			}
		} else if (station_art_enabled.y > 0.5 && plate == 3) {
			vec2 barrel_sample=pixel;
			vec2 donor = tactical_interior ? field_cupola_uv(pixel) : vec2(UV.x,cupola_y(pixel.y)/200.0);
			if(tactical_armour && any(notEqual(tactical_armour_shift,vec2(0.0)))) {
				vec2 moving=tactical_armour_sample(pixel,3.0,ui_mask,plate_mask,driver_assembly_mask,false,tactical_armour_shift);
				barrel_sample=moving;
				donor=tactical_interior ? field_cupola_uv(moving) : vec2(moving.x/320.0,cupola_y(moving.y)/200.0);
			}
			art = armour_paint(sample_station_plate(cupola_art,donor),donor*vec2(320.0,200.0));
			if(tactical_interior)art.rgb=field_round_barrel(art.rgb,barrel_sample,3);
		} else if ((genesis_art || tactical_interior) && cupola_rail_verified && station_art_enabled.y > 0.5 && plate == 0 && cupola_rail_pixel(pixel)) {
			// Complete the existing raised rail, then use its adjacent clean
			// deck material for the PC-owned tapered edge. No world pixels qualify.
			vec2 donor = pixel.x<183.0 ? UV : vec2(190.0/320.0,119.0/200.0);
			if(tactical_interior)donor=field_cupola_uv(donor*vec2(320.0,200.0));
			art = armour_paint(sample_station_plate(cupola_art,donor),donor*vec2(320.0,200.0));
		} else if (station_art_enabled.z > 0.5 && plate == 4 &&
			!in_box(pixel,vec4(53.0,187.0,267.0,200.0))) {
			vec2 barrel_sample=tactical_armour_sample(pixel,4.0,ui_mask,plate_mask,driver_assembly_mask,driver_assembly_enabled,tactical_armour ? tactical_armour_shift : vec2(0.0));
			vec2 donor=driver_donor(barrel_sample);
			art = armour_paint(sample_station_plate(driver_art,donor),donor*vec2(320.0,200.0));
			if(tactical_interior)art.rgb=field_round_barrel(art.rgb,barrel_sample,4);
		} else if (status_art_enabled && plate==5 && !status_live_cell(pixel)) {
			vec2 donor = status_donor(pixel);
			float half_texel = min(0.5 / max(float(textureSize(commander_art, 0).y), 1.0), 0.25);
			donor.y = clamp(0.5+donor.y*0.5, 0.5 + half_texel, 1.0 - half_texel);
			art = texture(commander_art,donor);
		}
		result.rgb = mix(result.rgb,art.rgb,art.a);
		if (driver_assembly_enabled) {
			vec3 claim = round(texture(driver_assembly_mask,UV).rgb*255.0);
			if (claim.b == 255.0) {
				float offset = claim.r+claim.g*256.0-16384.0;
				vec2 moving=tactical_armour_sample(pixel,4.0,ui_mask,plate_mask,driver_assembly_mask,true,tactical_armour ? tactical_armour_shift : vec2(0.0));
				vec2 donor=driver_donor(vec2(moving.x-offset,moving.y));
				vec4 drv_art = armour_paint(sample_station_plate(driver_art,donor),donor*vec2(320.0,200.0));
				if(tactical_interior)drv_art.rgb=field_round_barrel(drv_art.rgb,vec2(moving.x-offset,moving.y),4);
				result.rgb = mix(result.rgb,drv_art.rgb,drv_art.a);
			}
		}
		}
		COLOR = result;
	}
}
