// Single diffuse return from the ground and a hot local source. Samples live
// on the authored surface; camera motion only changes the glossy lobe.
uniform int patch_count=0;
uniform int patch_quality=0;
uniform vec4 patch_centres[16];
uniform vec4 patch_normals[16];
uniform float patch_light[16];
uniform mat3 patch_basis;
uniform vec4 return_tint=vec4(0.);
uniform vec4 return_fire=vec4(0.);

vec3 surface_return(vec3 p,vec3 face,vec3 eye,float rough,float ao,bool glass,inout vec3 sheen) {
    vec3 local=transpose(patch_basis)*face;
    float weights=0.0;
    vec2 transfer=vec2(0.);
    for(int i=0;i<patch_count;i++){
        vec4 centre=patch_centres[i];
        vec4 sample_n=patch_normals[i];
        vec3 separation=(p-centre.xyz)/centre.w;
        float d2=dot(separation,separation);
        float cosine=dot(sample_n.xyz,local);
        if(d2>=1. || cosine<=0.) continue;
        float plane=abs(dot(separation,sample_n.xyz));
        float w=exp(-3.0*d2)*cosine*cosine*(1.-smoothstep(.60,1.,d2))*(1.-smoothstep(.12,.55,plane));
        transfer+=w*vec2(sample_n.w,patch_light[i]);
        weights+=w;
    }
    float open=(transfer.x+0.14)/(weights+0.16);
    float visible=transfer.y/(weights+0.08);
    vec3 to_fire=patch_basis*(return_fire.xyz-p);
    vec3 l=to_fire*inversesqrt(max(0.0001,dot(to_fire,to_fire)));
    float side=clamp(0.56-0.54*face.z,0.,1.);
    vec3 soil=return_tint.rgb*side*(0.18+0.21*open)*ao;
    vec3 flame=vec3(1.,.32,.062)*return_fire.w*visible*max(dot(face,l),0.);
    if(patch_quality==2) {
        vec3 r=reflect(-eye,face);
        float earth=1.-smoothstep(-0.38,0.08,r.z);
        float sunspot=pow(max(dot(r,l),0.),mix(42.,5.,rough));
        sheen+=(0.073*return_tint.rgb*earth*open+flame*(0.10+0.84*sunspot))*(glass ? 1.0 : 0.18*(1.-rough));
    }
    return soil+flame*1.45;
}
