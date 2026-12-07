shader_type canvas_item;
render_mode unshaded;
uniform sampler2D map_pixels : filter_nearest, repeat_disable;
uniform sampler2D surface_pixels : filter_nearest, repeat_disable;
uniform vec2 grid_size = vec2(144.0,96.0);
uniform bool local_map = false;
uniform vec4 marker_0;
uniform vec4 marker_1;
uniform vec4 marker_colour_0;
uniform vec4 marker_colour_1;

vec3 cartography(vec3 c) {
	ivec3 rgb=ivec3(round(c*255.0));
	if (rgb==ivec3(0)) return vec3(0.035,0.055,0.042);
	if (rgb==ivec3(255)) return vec3(0.94,0.94,0.81);
	if (rgb==ivec3(170)) return vec3(0.82,0.79,0.63);
	if (rgb==ivec3(85)) return vec3(0.55,0.60,0.46);
	if (rgb==ivec3(85,85,255)) return vec3(0.16,0.35,0.43);
	if (rgb==ivec3(85,255,255)) return vec3(0.48,0.82,0.79);
	if (rgb==ivec3(170,0,0)) return vec3(0.88,0.39,0.28);
	if (rgb==ivec3(170,85,0)) return vec3(0.49,0.36,0.20);
	if (rgb==ivec3(0,170,0)) return vec3(0.19,0.29,0.23);
	if (rgb==ivec3(85,255,85)) return vec3(0.64,0.85,0.45);
	if (rgb==ivec3(255,255,85)) return vec3(0.91,0.77,0.40);
	if (rgb==ivec3(255,85,85)) return vec3(1.0,0.62,0.50);
	if (rgb==ivec3(0,0,170)) return vec3(0.19,0.28,0.60);
	// Derived only from complete source-phased black/brown or gray/brown periods.
	if (rgb==ivec3(85,43,0)) return vec3(0.40,0.34,0.22);
	if (rgb==ivec3(128,85,43)) return vec3(0.56,0.50,0.36);
	return c;
}

bool same(vec3 a,vec3 b) { return distance(a,b)<0.001; }
bool inside(vec2 p,vec4 r) { return all(greaterThanEqual(p,r.xy)) && all(lessThan(p,r.zw)); }
vec4 cell(vec2 at) {
	return texture(surface_pixels,clamp((at+0.5)/grid_size,vec2(0.5)/grid_size,vec2(1.0)-vec2(0.5)/grid_size));
}
float corner_field(vec2 f,vec2 at,vec2 corner,vec3 positive) {
	vec2 away=mix(f,vec2(1.0)-f,corner);
	vec4 x0=cell(at+vec2(mix(-1.0,2.0,corner.x),0.0));
	vec4 x1=cell(at+vec2(mix(-1.0,2.0,corner.x),1.0));
	vec4 y0=cell(at+vec2(0.0,mix(-1.0,2.0,corner.y)));
	vec4 y1=cell(at+vec2(1.0,mix(-1.0,2.0,corner.y)));
	// Keep diagonal runs straight. At a bend/cap, join the next source edge
	// tangentially instead of leaving a 45-degree corner between patches.
	float bend_x=(min(x0.a,x1.a)>0.99 && same(x0.rgb,positive) && same(x1.rgb,positive))?0.0:1.0;
	float bend_y=(min(y0.a,y1.a)>0.99 && same(y0.rgb,positive) && same(y1.rgb,positive))?0.0:1.0;
	float t=clamp(away.x-away.y+0.5,0.0,1.0);
	// Quintic Hermite: same source-edge midpoints and endpoint tangents as the
	// cubic, with zero endpoint curvature where the next patch is straight.
	// The contour stays in this corner's half-cell; checker/multi-class vetoes
	// below still protect junctions, crossings and open one-cell corridors.
	float t2=t*t, t3=t2*t, t4=t3*t, t5=t4*t;
	float boundary=0.5+bend_x*(t-6.0*t3+8.0*t4-3.0*t5)
		+bend_y*(4.0*t3-7.0*t4+3.0*t5);
	float slope=bend_x*(1.0-18.0*t2+32.0*t3-15.0*t4)
		+bend_y*(12.0*t2-28.0*t3+15.0*t4);
	return (boundary-away.x-away.y)/sqrt(2.0*(1.0+slope*slope));
}
float print_hash(vec2 p) {
	vec3 q=fract(vec3(p.xyx)*0.1031);
	q+=dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}
float print_grain(vec2 p) {
	vec2 at=floor(p), f=fract(p);
	f=f*f*(3.0-2.0*f);
	return mix(mix(print_hash(at),print_hash(at+vec2(1,0)),f.x),
		mix(print_hash(at+vec2(0,1)),print_hash(at+vec2(1,1)),f.x),f.y)-0.5;
}
vec3 material_ink(vec3 raw,float grain) {
	vec3 colour=cartography(raw);
	ivec3 rgb=ivec3(round(raw*255.0));
	// Multi-scale field-printed NATO paper stock texture on accepted source materials.
	// Carries no elevation, objects, flow direction or additional tactical information.
	if (rgb==ivec3(0,170,0)) colour+=grain*vec3(0.016,0.022,0.014);
	if (rgb==ivec3(170,85,0) || rgb==ivec3(85,43,0) || rgb==ivec3(128,85,43)) colour+=grain*vec3(0.024,0.020,0.013);
	if (rgb==ivec3(170)) colour=vec3(0.88,0.855,0.725)+grain*vec3(0.012,0.011,0.008);
	if (rgb==ivec3(85)) colour=vec3(0.59,0.64,0.51)+grain*vec3(0.010,0.011,0.008);
	if (rgb==ivec3(85,85,255)) colour=vec3(0.115,0.285,0.365)+grain*vec3(0.006,0.011,0.012);
	return colour;
}
float water_shore_proximity(vec2 at_cell, vec2 local_f) {
	// Continuous shoreline distance across interior and boundary water cells,
	// eliminating the inverted dark-moat step at 1-cell grid boundaries.
	float nearest_land=2.4;
	for (int dy=-1; dy<=1; dy++) {
		for (int dx=-1; dx<=1; dx++) {
			if (dx==0 && dy==0) continue;
			vec4 nb=cell(at_cell+vec2(float(dx),float(dy)));
			ivec3 nrgb=ivec3(round(nb.rgb*255.0));
			if (nb.a<0.99 || nrgb!=ivec3(85,85,255)) {
				vec2 edge_pt=clamp(local_f,vec2(float(dx),float(dy)),vec2(float(dx)+1.0,float(dy)+1.0));
				nearest_land=min(nearest_land,length(local_f-edge_pt));
			}
		}
	}
	return nearest_land;
}
vec3 water_bathymetry(vec3 deep_col, float shore_dist, float width) {
	// Shallow pale-turquoise coastal shelf grading smoothly into deep navy-teal center.
	vec3 shallow=vec3(0.24,0.47,0.53);
	float shelf=1.0-smoothstep(0.0,0.95,shore_dist);
	vec3 col=mix(deep_col,shallow,shelf*0.72);
	float echo_t=(shore_dist-0.38)/0.13;
	float echo=exp(-(echo_t*echo_t));
	col=mix(col,vec3(0.42,0.67,0.68),echo*0.28);
	float bank_line=1.0-smoothstep(width*0.40,width*1.65,shore_dist);
	return mix(col,vec3(0.62,0.85,0.81),bank_line*0.78);
}
vec3 edged(vec3 raw,float distance_to_edge,float width,float grain) {
	vec3 colour=material_ink(raw,grain);
	ivec3 rgb=ivec3(round(raw*255.0));
	float line=1.0-smoothstep(width*0.45,width*1.75,distance_to_edge);
	// Crisp NATO road casing outlines on grey/white highways.
	if (rgb==ivec3(170) || rgb==ivec3(85)) colour=mix(colour,colour*0.44,line*0.86);
	// Warm dark-sepia topographic hill-contour ink + subtle interior ridge warmth.
	if (rgb==ivec3(170,85,0) || rgb==ivec3(85,43,0) || rgb==ivec3(128,85,43)) {
		colour=mix(colour,colour*1.09,smoothstep(width*2.5,width*8.0,distance_to_edge)*0.48);
		colour=mix(colour,colour*0.60,line*0.72);
	}
	if (rgb==ivec3(85,85,255)) colour=water_bathymetry(colour,distance_to_edge,width);
	return colour;
}

void fragment() {
	vec2 p=UV*vec2(144.0,96.0);
	vec4 footprint=vec4(min(marker_0.xy,marker_1.xy),max(marker_0.zw,marker_1.zw));
	vec2 half_extent=max((footprint.zw-footprint.xy)*0.5,vec2(1e-4));
	vec2 q=(p-(footprint.xy+footprint.zw)*0.5)/half_extent;
	float radius=length(q);
	// Evaluate derivatives before varying branches, keeping marker edges
	// independent of neighbouring terrain shading in compact WebGL views.
	float marker_aa=max(fwidth(radius)*0.55,0.01);
	vec2 sample_position=UV*grid_size-0.5;
	vec2 at=floor(sample_position);
	vec2 f=fract(sample_position);
	vec4 a=cell(at), b=cell(at+vec2(1,0)), c=cell(at+vec2(0,1)), d=cell(at+vec2(1,1));
	// Explicit texel centres also remain exact when WebGL shares this texture
	// with the TextureRect's differently filtered default sampler.
	vec3 original=cartography(texture(map_pixels,(floor(p)+0.5)/vec2(144.0,96.0)).rgb);
	vec4 nearest_cell=cell(floor(UV*grid_size));
	vec3 nearest=nearest_cell.rgb;
	vec3 colour=cartography(nearest);
	float linen=(print_grain(p*vec2(3.6,0.75))+print_grain(p*vec2(0.75,3.6)))*0.24;
	float grain=print_grain(p*0.9)*0.56+print_grain(p*2.6+vec2(7.3,4.1))*0.30+linen;
	bool material_owned=nearest_cell.a>0.99;
	vec2 nearest_at=floor(UV*grid_size);
	vec2 nearest_f=fract(UV*grid_size);
	if (material_owned) {
		colour=material_ink(nearest,grain);
		if (ivec3(round(nearest*255.0))==ivec3(85,85,255)) {
			float shore_d=water_shore_proximity(nearest_at,nearest_f);
			colour=water_bathymetry(colour,shore_d,0.025);
		}
	}
	// Protected patches keep their nearest-cell footprint and styled palette.
	// Falling back to the full raw raster here reintroduced nearby stipple.
	bool safe=min(min(a.a,b.a),min(c.a,d.a))>0.99;
	bool contour=false;
	float field=0.0;
	vec3 positive=a.rgb, negative=a.rgb;
	if (safe) {
		vec3 other=!same(a.rgb,b.rgb)?b.rgb:(!same(a.rgb,c.rgb)?c.rgb:d.rgb);
		bool two=(same(b.rgb,a.rgb)||same(b.rgb,other)) && (same(c.rgb,a.rgb)||same(c.rgb,other)) && (same(d.rgb,a.rgb)||same(d.rgb,other));
		bool ba=same(b.rgb,a.rgb), ca=same(c.rgb,a.rgb), da=same(d.rgb,a.rgb);
		int count=1+int(ba)+int(ca)+int(da);
		bool diagonal=(count==2 && da);
		if (two && count<4 && !diagonal) {
			contour=true;
			positive=a.rgb;negative=other;
			if (count==1 || count==3) {
				vec2 corner=vec2(0);
				if (count==3) {
					positive=other;negative=a.rgb;
					corner=!ba?vec2(1,0):(!ca?vec2(0,1):vec2(1,1));
				}
				field=corner_field(f,at,corner,positive);
			} else field=ba?0.5-f.y:0.5-f.x;
		} else if (two && diagonal) {
			// Smooth saddle resolution on diagonal 2-class corners (curved riverbanks/lakes).
			contour=true;
			positive=a.rgb;negative=other;
			float sup_a=float(same(cell(at+vec2(-1,0)).rgb,a.rgb))+float(same(cell(at+vec2(0,-1)).rgb,a.rgb))
				+float(same(cell(at+vec2(2,1)).rgb,a.rgb))+float(same(cell(at+vec2(1,2)).rgb,a.rgb));
			float sup_b=float(same(cell(at+vec2(2,0)).rgb,other))+float(same(cell(at+vec2(1,-1)).rgb,other))
				+float(same(cell(at+vec2(-1,1)).rgb,other))+float(same(cell(at+vec2(0,2)).rgb,other));
			float diag_d=sup_a>=sup_b ? (0.5-abs(f.x-f.y))*0.7071 : (abs(f.x+f.y-1.0)-0.5)*0.7071;
			field=diag_d;
		} else if (!two) {
			// Clean 3-class junction boundary (e.g. road/river/hill corner) without square drops.
			vec3 q_col=(f.x<0.5) ? (f.y<0.5 ? a.rgb : c.rgb) : (f.y<0.5 ? b.rgb : d.rgb);
			vec3 opp_x=(f.x<0.5) ? (f.y<0.5 ? b.rgb : d.rgb) : (f.y<0.5 ? a.rgb : c.rgb);
			vec3 opp_y=(f.y<0.5) ? (f.x<0.5 ? c.rgb : d.rgb) : (f.x<0.5 ? a.rgb : b.rgb);
			float dx=abs(0.5-f.x);
			float dy=abs(0.5-f.y);
			bool diff_x=!same(q_col,opp_x);
			bool diff_y=!same(q_col,opp_y);
			if (diff_x || diff_y) {
				contour=true;
				positive=q_col;
				if (diff_x && (!diff_y || dx<=dy)) { negative=opp_x; field=dx; }
				else { negative=opp_y; field=dy; }
			}
		}
	}
	// Evaluate the field derivative after all lanes reconverge. Derivatives
	// inside the per-pixel contour branch have undefined GLSL behaviour.
	float field_width=fwidth(field);
	if (contour) {
		float aa=clamp(field_width*0.6,0.001,0.06);
		float line_width=clamp(field_width,0.006,0.075);
		colour=mix(edged(negative,abs(field),line_width,grain),edged(positive,abs(field),line_width,grain),smoothstep(-aa,aa,field));
	}
	// LOCAL has no terrain evidence beneath the player, so this stencil uses
	// exact current source texels rather than the cache's transparent sentinel.
	if (local_map && inside(p,vec4(69.0,45.0,75.0,51.0))) colour=original;
	vec2 grid=abs(fract(p/24.0+0.5)-0.5)*24.0;
	float rule_width=max(max(fwidth(p).x,fwidth(p).y)*(material_owned?0.85:0.55),1e-4);
	float rule=1.0-smoothstep(0.0,rule_width,min(grid.x,grid.y));
	// Crisp NATO UTM grid rules + subtle intersection tick crosshairs + folded map creases
	// + soft warm cupola map-lamp vignette (strictly on accepted material stock).
	float cross_tick=(1.0-smoothstep(0.0,rule_width*1.25,min(grid.x,grid.y)))*(1.0-smoothstep(1.2,2.4,max(grid.x,grid.y)));
	colour=mix(colour,colour*(material_owned?1.16:1.08),rule*(material_owned?0.40:0.42));
	if (material_owned) {
		colour=mix(colour,colour*1.24+vec3(0.02,0.025,0.015),cross_tick*0.48);
		float fx=min(abs(p.x-48.0),abs(p.x-96.0))/1.35;
		float fy=abs(p.y-48.0)/1.35;
		float fold_x=exp(-(fx*fx));
		float fold_y=exp(-(fy*fy));
		float fold=clamp(fold_x+fold_y,0.0,1.0);
		colour*=1.0-fold*0.055;
		vec2 vuv=UV*2.0-1.0;
		float lamp=1.0-clamp(dot(vuv,vuv)*0.11,0.0,0.18);
		colour*=mix(vec3(0.95,0.96,0.97),vec3(1.03,1.02,0.98),lamp);
	}
	COLOR=vec4(colour,1.0);
	// Only the observed player primitive has a proven identity. Its modern
	// point stays within the original footprint. Unknown marks remain source ink.
	if (inside(p,footprint)) {
		if (same(marker_colour_0.rgb,marker_colour_1.rgb) && length(marker_colour_0.rgb)>0.001) {
			float point=1.0-smoothstep(0.86-marker_aa,0.99,radius);
			// The dark keyline belongs to the marker, never inferred terrain.
			COLOR=vec4(mix(vec3(0.025,0.042,0.032),marker_colour_0.rgb,point),1.0);
		} else {
			// Black/blinking and asymmetric source rows retain their exact writes.
			if (inside(p,marker_0)) COLOR=marker_colour_0;
			if (inside(p,marker_1)) COLOR=marker_colour_1;
		}
	}
}
