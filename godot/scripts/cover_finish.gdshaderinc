uniform sampler2D varnish : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
// Two padded bands: painted surface above, clay below. Take gradients
// before mirroring so opposite sides of a fold never cancel. Reflect
// their signs too, preserving the anisotropic sampling direction.
vec3 finish_sample(vec2 uv,float band){
    vec2 fold=2.0*fract(uv*0.5)-1.0;
    vec2 span=vec2(0.97,0.47);
    vec2 atlas=vec2(0.015,0.015+band)+(1.0-abs(fold))*span;
    vec2 slope=(1.0-2.0*step(vec2(0.0),fold))*span;
    return textureGrad(varnish,atlas,dFdx(uv)*slope,dFdy(uv)*slope).rgb;
}
