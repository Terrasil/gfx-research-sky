// Layer-Guided Adaptive Radiance Reuse (experimental).
// A fresh, camera-origin hemispherical atlas is evaluated every frame.
// Volumetric cloud transfer (premultiplied radiance, transmittance) and
// aurora emission are stored independently. No temporal history.
vec3 atlasDirection(vec2 uv) {
    float phi=(uv.x*2.0-1.0)*PI, elevation=uv.y*PI*0.5;
    float c=cos(elevation);
    return vec3(c*cos(phi),sin(elevation),c*sin(phi));
}
vec2 atlasUV(vec3 d) {
    return vec2(fract(atan(d.z,d.x)/(2.0*PI)+0.5),asin(clamp(d.y,0.0,1.0))/(PI*0.5));
}
vec2 atHeight(vec3 o,vec3 d,float h) { return o.xz+(h-o.y)*d.xz/d.y; }
ivec2 wrapAtlas(ivec2 p,ivec2 size) { return ivec2((p.x%size.x+size.x)%size.x,clamp(p.y,0,size.y-1)); }
float max4(vec4 x) { return max(max(x.x,x.y),max(x.z,x.w)); }
// The controls retain nearest-neighbor sampling. The proposed method uses
// periodic bilinear reconstruction and a continuous confidence transition.
float layerGeometryError(vec3 o,vec3 d,vec3 camera,vec3 ref,float footprint,
                         vec2 heights,float featureScale,float phaseError) {
    // Avoid singular layer intersections for unsupported grazing taps.
    if(ref.y<=0.10) return 1e4;
    float e=max(length(atHeight(o,d,heights.x)-atHeight(camera,ref,heights.x)),
                length(atHeight(o,d,heights.y)-atHeight(camera,ref,heights.y)));
    float optical=abs(ref.y/d.y-1.0);
    float angular=length(d-ref);
    float fp=abs(footprint-uCacheFootprint)*(heights.y-min(o.y,camera.y))/min(d.y,ref.y);
    return max(e,fp)*featureScale+optical+angular*phaseError;
}
// Returns reuse weight: 0 = direct; 1 = atlas only; in between = both.
// This indicator is empirical, not a rigorous radiance error bound.
float reuseLayer(sampler2D atlas,vec3 o,vec3 d,float footprint,vec2 heights,
                 float featureScale,float phaseError,bool aurora,out vec4 value) {
    vec3 camera=(uEye-uSkyCenter)/max(uFieldScaleRadius,1e-4);
    if(d.y<=0.10 || o.y>=heights.x || camera.y>=heights.x) return 0.0;
    float mid=(heights.x+heights.y)*0.5;
    vec3 target=vec3(0,mid,0); target.xz=atHeight(o,d,mid);
    vec3 lookup=uMethod==6?d:normalize(target-camera);
    if(lookup.y<=0.10) return 0.0;
    ivec2 size=textureSize(atlas,0);
    vec2 uv=atlasUV(lookup);
    if(uMethod!=8) {
        ivec2 id=wrapAtlas(ivec2(floor(uv*vec2(size))),size);
        vec3 ref=atlasDirection((vec2(id)+0.5)/vec2(size));
        if(ref.y<=0.10) return 0.0;
        value=texelFetch(atlas,id,0);
        return 1.0;
    }
    float tolerance=uReuseTolerance*(aurora?1.0:0.65);
    if(tolerance<=0.0) return 0.0;
    // Center-based texel coordinates: continuous across cell edges and the
    // azimuth seam. The elevation index is clamped, not wrapped.
    vec2 texel=uv*vec2(size)-0.5;
    ivec2 base=ivec2(floor(texel)); vec2 f=fract(texel);
    vec4 weights=vec4((1.0-f.x)*(1.0-f.y),f.x*(1.0-f.y),(1.0-f.x)*f.y,f.x*f.y);
    vec4 taps[4]; float geometry=0.0;
    value=vec4(0.0);
    for(int k=0;k<4;++k) {
        ivec2 id=wrapAtlas(base+ivec2(k&1,k>>1),size);
        vec3 ref=atlasDirection((vec2(id)+0.5)/vec2(size));
        taps[k]=texelFetch(atlas,id,0);
        value+=weights[k]*taps[k];
        geometry+=weights[k]*layerGeometryError(o,d,camera,ref,footprint,heights,featureScale,phaseError);
    }
    if(geometry>=tolerance) return 0.0;
    // Weighted local deviation goes to zero for a disappearing corner.
    // Unlike a max over changing neighbors, it avoids hard cell boundaries.
    float variation=0.0;
    for(int k=0;k<4;++k) variation+=weights[k]*max4(abs(taps[k]-value));
    float err=geometry+variation;
    // Fade back to the exact evaluator over the upper 40% of the budget.
    // Only the transition band executes both paths.
    return 1.0-smoothstep(0.60*tolerance,tolerance,err);
}
vec3 cachedSky(vec3 origin,vec3 d,vec3 q,float footprint) {
    bool night=uSkyMode!=4;
    vec3 background=night?nightBase(d,q,false):volumeAtmosphere(d);
    vec3 o=(origin-uSkyCenter)/max(uFieldScaleRadius,1e-4);
    if(uSkyMode==6 && d.y>0.0 && uVolumeAuroraIntensity>0.0) {
        vec4 a; oReuse.a=1;
        float w=reuseLayer(uAuroraAtlas,o,d,footprint,vec2(uAuroraVolume.x,uAuroraVolume.x+uAuroraVolume.y),
                           1.0/max(uAuroraVolume.z,0.002),0.5,true,a);
        if(w>=1.0) { background+=a.rgb; oReuse.g=1; }
        else { vec3 exact=volumetricAurora(d,q,footprint); background+=w>0.0?mix(exact,a.rgb,w):exact; }
    }
    if(d.y<=0.10 || uVolumeField.y<=0.0 || uVolumeField.z<=0.0) return background;
    vec4 c; oReuse.b=1;
    float w=reuseLayer(uCloudAtlas,o,d,footprint,vec2(0.35,0.35+uVolumeField.w),
                       uVolumeField.x*max(uVolumeOptics.w,1.0),2.0,false,c);
    if(w>=1.0) oReuse.r=1;
    else { vec4 exact=cloudLayer(background,d,q,footprint,night); c=w>0.0?mix(exact,c,w):exact; }
    return background*c.a+c.rgb;
}
