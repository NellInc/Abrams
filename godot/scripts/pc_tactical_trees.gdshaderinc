// Tactical conifer atlas (tools/build_tactical_trees.py), bound to the existing
// modern_tree sampler only in the Tactical daylight program. Self-contained:
// no base-shader functions, so it may precede pc_tactical_polish.gdshaderinc.
// With tactical_tree_atlas_ready false every helper samples the pinned
// illustration exactly as before. No clock, no new geometry or coverage beyond
// the source triangle/stem: the ownership gate still bounds every fragment.
uniform bool tactical_tree_atlas_ready = false;

// Atlas: 8 columns (4 trees x 0/90 degree views) of 512x768 cells, an 8 px
// gutter around legacy UV [0,1]^2. Row 0 albedo+coverage, row 1 companion
// (view normal xy, volumetric sky occlusion, needle translucency).
const vec2 TACTICAL_TREE_ATLAS = vec2(4096.0,1536.0);
const vec2 TACTICAL_TREE_CELL = vec2(512.0,768.0);
const float TACTICAL_TREE_GUTTER = 8.0;
// Every atlas mip level preserves the level-0 opaque crown fraction at this cutoff.
const float TACTICAL_TREE_CUTOFF = 0.5;

// variant in [0,1): cell = floor(variant*8), upper half of each slot mirrors u.
vec2 tactical_tree_cell_uv(vec2 legacy_uv, float variant, float row, out vec2 scale) {
    float slot=clamp(variant,0.0,0.99999)*8.0;
    float cell=floor(slot);
    bool mirror=fract(slot)>=0.5;
    vec2 uv=clamp(vec2(mirror ? 1.0-legacy_uv.x : legacy_uv.x,legacy_uv.y),0.0,1.0);
    vec2 inner=TACTICAL_TREE_CELL-2.0*TACTICAL_TREE_GUTTER;
    scale=vec2(mirror ? -inner.x : inner.x,inner.y)/TACTICAL_TREE_ATLAS;
    vec2 origin=vec2(cell*TACTICAL_TREE_CELL.x,row*TACTICAL_TREE_CELL.y)+TACTICAL_TREE_GUTTER;
    return (origin+uv*inner)/TACTICAL_TREE_ATLAS;
}

// Far crowns keep HEAD's distance behaviour: the effective alpha test eases
// from 0.5 to 0.2 as the footprint grows, so the opaque crown fraction goes
// from 0.68 near to about 0.83/0.89 at mip 5/6 (HEAD: 0.74 near, 0.76/0.84 far);
// a far crown then fills its source triangle instead of outlining underpaint.
// Expressed as an alpha rescale so every caller keeps the fixed 0.5 test.
float tactical_tree_alpha(float alpha, vec2 dx, vec2 dy) {
    vec2 inner=TACTICAL_TREE_CELL-2.0*TACTICAL_TREE_GUTTER;
    float texels=max(length(dx*inner),length(dy*inner));
    float cutoff=mix(TACTICAL_TREE_CUTOFF,0.2,smoothstep(2.0,6.0,log2(max(texels,1.0))));
    return clamp(alpha*TACTICAL_TREE_CUTOFF/cutoff,0.0,1.0);
}

// Albedo (display space, as sampled) and coverage for one legacy-UV point.
vec4 tactical_tree_texel(sampler2D atlas, vec2 legacy_uv, vec2 dx, vec2 dy, float variant) {
    if(!tactical_tree_atlas_ready)return textureGrad(atlas,legacy_uv,dx,dy);
    vec2 scale;
    vec2 uv=tactical_tree_cell_uv(legacy_uv,variant,0.0,scale);
    return textureGrad(atlas,uv,dx*scale,dy*scale);
}

// Companion: image-space normal (x along the sampled image's u, y up, z toward
// the viewer), sky occlusion and translucency. Mirrored cells flip normal x.
vec4 tactical_tree_companion(sampler2D atlas, vec2 legacy_uv, vec2 dx, vec2 dy, float variant) {
    vec2 scale;
    vec2 uv=tactical_tree_cell_uv(legacy_uv,variant,1.0,scale);
    vec4 data=textureGrad(atlas,uv,dx*scale,dy*scale);
    if(!OUTPUT_IS_SRGB)data.rgb=pow(max(data.rgb,vec3(0.0)),vec3(1.0/2.2));
    vec2 n=data.xy*2.0-1.0;
    if(fract(clamp(variant,0.0,0.99999)*8.0)>=0.5)n.x=-n.x;
    return vec4(n,data.z,data.w);
}

float tactical_tree_hash(vec2 p) {
    vec3 p3=fract(vec3(p.xyx)*0.1031);
    p3+=dot(p3,p3.yzx+33.33);
    return fract((p3.x+p3.y)*p3.z);
}

// Placement seed (the existing per-tree UV.x, k/256) to an atlas variant per
// crossed plane: a re-hashed tree species and a quarter-turn, so grid
// neighbours are not twins and the two planes show orthogonal, unmirrored views.
float tactical_tree_variant(float placement, float plane) {
    float k=floor(clamp(placement,0.0,1.0)*256.0+0.5);
    float tree=floor(tactical_tree_hash(vec2(k,17.0))*3.9999);
    float turn=floor(tactical_tree_hash(vec2(k,53.0))*3.9999);
    float o=mod(turn+plane,4.0);
    return (tree*2.0+mod(o,2.0)+(o>=2.0 ? 0.75 : 0.25))/8.0;
}

// Shared light for near trees and horizon ranks. Fixed Tactical sun, a sky
// dome scaled by the baked volumetric occlusion, self-shadowed interior,
// translucent sun-side needle tips and a restrained per-tree colour spread.
// Inputs/outputs are display-space colours; lighting runs in linear light.
vec3 tactical_tree_shade(vec3 albedo, vec4 data, vec3 right, vec3 facing, vec3 to_eye, float seed, float sun_gain, float wrap, float sky_gain) {
    vec3 up=vec3(0.0,0.0,1.0);
    vec2 nxy=data.xy;
    float nz=sqrt(max(1.0-dot(nxy,nxy),0.0));
    vec3 normal=nxy.x*right+nxy.y*up+nz*facing;
    normal=dot(normal,normal)>1e-6 ? normalize(normal) : facing;
    vec3 sun=normalize(vec3(-0.58,0.34,0.74));
    // The bake stores physical sky visibility through the needle volume; its
    // square root is the perceptual occlusion the dome and sun terms use.
    float ao=sqrt(clamp(data.z,0.0,1.0));
    float shadow=smoothstep(0.20,0.80,ao);
    float direct=clamp((dot(normal,sun)+wrap)/(1.0+wrap),0.0,1.0)*shadow;
    float sky=ao*(0.62+0.38*normal.z);
    float behind=max(dot(sun,-to_eye),0.0);
    // Transmission concentrates in thin outer shoots and only toward the sun.
    float glow=data.w*data.w*shadow*(0.10+0.90*behind*behind*behind);
    vec3 base=pow(max(albedo,vec3(0.0)),vec3(2.2));
    float tone=tactical_tree_hash(vec2(seed*256.0,91.0));
    float warm=tactical_tree_hash(vec2(seed*256.0,37.0));
    base*=mix(0.88,1.10,tone)*mix(vec3(0.95,1.0,1.05),vec3(1.05,1.0,0.92),warm);
    // Neutral-cool sun and a blue dome keep sunlit needles conifer blue-green
    // (hue about 95 to 130 degrees) rather than yellow.
    vec3 lit=base*(direct*vec3(0.94,1.00,0.98)*sun_gain+sky*vec3(0.38,0.50,0.66)*sky_gain);
    lit+=base*vec3(0.36,0.60,0.34)*glow*0.40;
    return pow(max(lit,vec3(0.0)),vec3(1.0/2.2));
}

// Near trees: one crossed source plane. face_normal faces the eye (source
// world, z up); dpdx/dpdy are its world position derivatives and dx/dy the
// legacy UV derivatives, all taken before any discard. Returns display colour
// and coverage; discard below TACTICAL_TREE_CUTOFF.
vec4 tactical_tree_fragment(sampler2D atlas, vec2 legacy_uv, vec2 dx, vec2 dy, float placement,
        vec3 face_normal, vec3 dpdx, vec3 dpdy, vec3 to_eye, bool lit) {
    vec3 up=vec3(0.0,0.0,1.0);
    // 10549 lies in the source x-z plane, 10564 in y-z (also for their stems).
    float plane=abs(face_normal.x)>abs(face_normal.y) ? 1.0 : 0.0;
    float variant=tactical_tree_variant(placement,plane);
    vec4 texel=tactical_tree_texel(atlas,legacy_uv,dx,dy,variant);
    texel.a=tactical_tree_alpha(texel.a,dx,dy);
    // One round stem: only the plane nearer face-on draws the trunk. The planes
    // are perpendicular and share an axis, so the oblique stem's projection lies
    // inside the frontal one and no source-owned trunk coverage is lost.
    vec3 other=vec3(-face_normal.y,face_normal.x,0.0);
    float frontal=abs(dot(face_normal.xy,to_eye.xy));
    if(legacy_uv.y>0.805 && frontal<abs(dot(other.xy,to_eye.xy)))texel.a=0.0;
    // A plane seen nearly edge-on is a sliver along the shared axis, inside the
    // frontal plane's crown; it erodes away instead of drawing a lit seam.
    texel.a*=smoothstep(0.12,0.34,frontal/max(length(to_eye.xy),1e-4));
    // Fragments the caller discards skip the companion fetch and the light.
    if(texel.a<TACTICAL_TREE_CUTOFF)return vec4(0.0);
    if(!lit)return texel;
    // Both crossed planes light in one eye-facing frame (as the far ranks do),
    // so where the oblique plane shows through at the axis it matches the
    // frontal crown instead of drawing a sunlit stem-like seam.
    vec3 facing=normalize(vec3(to_eye.xy,0.0)+vec3(0.0,0.0,1e-6));
    vec3 across=normalize(cross(up,facing));
    // The world direction in which legacy u grows (handles mirrored plane UVs and back faces).
    float along=dot(across,dpdx)*dx.x+dot(across,dpdy)*dy.x;
    vec3 right=along<0.0 ? -across : across;
    vec4 data=tactical_tree_companion(atlas,legacy_uv,dx,dy,variant);
    // Near crowns carry full sun on lit boughs (HEAD-level lit-side luminance);
    // the shade side keeps the dome-only light.
    // Mid-distance crowns sample mips whose averaged occlusion mixes in the
    // dark interior and closes the sun gate; light scales with the texel
    // footprint (1x close up, 2x past 32 texels per pixel) so their lit sides
    // match close crowns. The footprint is taken along v, which heading does
    // not foreshorten, so both crossed planes get the same lift; bark is not lifted.
    float v_texels=length(vec2(dx.y,dy.y))*(TACTICAL_TREE_CELL.y-2.0*TACTICAL_TREE_GUTTER);
    float lift=legacy_uv.y>0.805 ? 1.0 : mix(1.0,2.0,smoothstep(1.0,5.0,log2(max(v_texels,1.0))));
    return vec4(tactical_tree_shade(texel.rgb,data,right,facing,to_eye,placement,3.0*lift,0.20,2.0*lift),texel.a);
}

// Distant pine ranks drawn in the sky band: the same atlas, variant mapping
// and light as near trees. to_eye is the horizontal source-world direction
// toward the viewer (for a sky ray d: normalize(vec3(-d.xy,0.0)) in source
// x-east/y-north). Call only when tactical_tree_atlas_ready is true.
// Coverage comes back crisp (anti-aliased about the cutoff), so a caller that
// blends by it shows no sky through half-covered crowns. The colour is a stand
// of trees at the near level with blue held back, since the caller's aerial
// haze toward the horizon air supplies the distance blue.
vec4 tactical_tree_far(sampler2D atlas, vec2 legacy_uv, vec2 dx, vec2 dy, float variant, vec3 to_eye) {
    vec4 texel=tactical_tree_texel(atlas,legacy_uv,dx,dy,variant);
    float cover=smoothstep(0.35,0.65,tactical_tree_alpha(texel.a,dx,dy));
    if(cover<=0.0)return vec4(0.0);
    vec3 facing=normalize(vec3(to_eye.xy,0.0)+vec3(0.0,0.0,1e-6));
    vec3 right=normalize(cross(vec3(0.0,0.0,1.0),facing));
    vec4 data=tactical_tree_companion(atlas,legacy_uv,dx,dy,variant);
    vec3 lit=tactical_tree_shade(texel.rgb,data,right,facing,facing,variant,3.0,0.20,2.0);
    return vec4(lit*vec3(0.98,1.00,0.90),cover);
}
