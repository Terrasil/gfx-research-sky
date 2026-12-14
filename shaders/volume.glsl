// Procedural volumetric cloud evaluator.
// Reference: Schneider and Vos, SIGGRAPH 2015. See docs/IMPLEMENTATION.md.
uniform sampler3D uCloudShape;
uniform sampler3D uCloudDetail;
uniform ivec4 uVolumeBudget;  // view, light, empty stride, aurora samples
uniform vec4 uVolumeField;   // scale, coverage, density, depth / R
uniform vec4 uVolumeShape;   // detail, softness, self shadow, type
uniform vec4 uVolumeOptics;  // anisotropy, multiple scatter, powder, detail scale
uniform vec4 uVolumeMotion;  // wind X, wind Z, evolution, weather
uniform vec2 uVolumeSampling; // light cone, deterministic jitter
uniform vec4 uAtmosphere;    // turbidity, zenith luminance, x, y
uniform vec4 uAtmosphereNorm;
uniform vec4 uAuroraVolume;  // base / R, height / R, curtain width / R, speed
uniform float uVolumeAuroraIntensity;

float perez(float ct,float gamma,float cg,vec4 abcd,float e) {
    return (1.0+abcd.x*exp(abcd.y/max(ct,0.03)))
        *(1.0+abcd.z*exp(abcd.w*gamma)+e*cg*cg);
}
vec3 volumeAtmosphere(vec3 direction) {
    float cg=clamp(dot(direction,sunDirection()),-1.0,1.0), gamma=acos(cg), t=uAtmosphere.x;
    float Y=uAtmosphere.y*uAtmosphereNorm.x*perez(direction.y,gamma,cg,
        vec4(0.1787*t-1.4630,-0.3554*t+0.4275,-0.0227*t+5.3251,0.1206*t-2.5771),-0.0670*t+0.3703);
    float x=uAtmosphere.z*uAtmosphereNorm.y*perez(direction.y,gamma,cg,
        vec4(-0.0193*t-0.2592,-0.0665*t+0.0008,-0.0004*t+0.2125,-0.0641*t-0.8989),-0.0033*t+0.0452);
    float y=uAtmosphere.w*uAtmosphereNorm.z*perez(direction.y,gamma,cg,
        vec4(-0.0167*t-0.2608,-0.0950*t+0.0092,-0.0079*t+0.2102,-0.0441*t-1.6537),-0.0109*t+0.0529);
    vec3 xyz=vec3(x,max(y,0.001),max(1.0-x-y,0.0))*(max(Y,0.0)/max(y,0.001));
    vec3 rgb=max(vec3(dot(vec3(3.2406,-1.5372,-0.4986),xyz),dot(vec3(-0.9689,1.8758,0.0415),xyz),
        dot(vec3(0.0557,-0.2040,1.0570),xyz)),vec3(0))*uAtmosphereNorm.w;
    rgb/=1.0+dot(rgb,vec3(0.2126,0.7152,0.0722));
    float disc=smoothstep(cos(radians(0.55)),cos(radians(0.42)),cg);
    
#ifdef SKY_GALLERY
    // Gallery-only dawn illumination. Keep the same Perez sky and integrated cloud ray.
    float altitude=smoothstep(.035,.52,direction.y);
    float c=max(cg,0.);
    float low=exp(-max(direction.y,0.)*5.6);
    vec3 clearSky=mix(vec3(.28,.62,.86),vec3(.014,.24,.68),altitude);
    rgb=mix(clearSky,rgb*vec3(.29,.64,1.24),.4);
    rgb=mix(rgb,vec3(2.65,.96,.29),low*(.18+.82*pow(c,5.)));
    rgb+=vec3(2.3,.96,.33)*(pow(c,29.)*.43+pow(c,230.)*.98);
    rgb+=vec3(1.,.88,.6)*smoothstep(cos(.016),cos(.014),cg)*14.;
#else
    rgb+=vec3(1.0,0.86,0.62)*(disc*5.0+pow(max(cg,0.0),32.0)*0.12);
#endif

    return mix(vec3(0.09,0.08,0.07),rgb,smoothstep(-0.25,0.0,direction.y));
}

float volumeShapeSignal(vec3 p,float height) {
    if(height<=0.0 || height>=1.0) return 0.0;
    float bottom=mix(0.06,0.14,uVolumeShape.w), top=mix(0.52,0.76,uVolumeShape.w);
    float profile=smoothstep(0.0,bottom,height)*(1.0-smoothstep(top,1.0,height));
    return textureLod(uCloudShape,p,0.0).r*profile;
}
float volumeRefine(vec3 p,float height,float density,float footprint,float intervalFootprint) {
    if(density<=0.0) return 0.0;
    float detailFootprint=max(footprint,intervalFootprint)*(uVolumeOptics.w/2.07);
    float detailWeight=1.0-smoothstep(0.004,0.025,detailFootprint);
    if(detailWeight>0.0 && uVolumeShape.x>0.0) {
        vec2 fine=textureLod(uCloudDetail,p*uVolumeOptics.w+vec3(0.31,0.57,0.11),0.0).rg;
        float erosion=dot(fine,vec2(0.7,0.3));
        erosion=mix(1.0-erosion,erosion,smoothstep(0.0,0.25,height));
        erosion*=uVolumeShape.x*detailWeight*(1.0-density);
        density=max((density-erosion)/max(1.0-erosion,0.01),0.0);
    }
    return density*smoothstep(0.0,max(uVolumeShape.y,0.001),density);
}
float volumeDensity(vec3 p,float height,float coverage,bool detail,float footprint,float interval) {
    float density=clamp((volumeShapeSignal(p,height)-(1.0-coverage))/max(coverage,0.001),0.0,1.0);
    return detail ? volumeRefine(p,height,density,footprint,interval) : density;
}
// Specialized, algebraically factorized six-sample light cone.
// Integrates the same quadrature nodes and weights as the generic evaluator.
float lightNode(vec3 p,float height,float coverage,float thickness,float footprint,
                float extent,vec3 node,float weight,bool detail) {
    vec3 offset=node*extent;
    return volumeDensity(p+offset,height+offset.y/thickness,coverage,detail,footprint,
                         0.5*weight*extent)*weight;
}
struct LightCone6 { vec3 a,b,c,d,e,f; };
LightCone6 makeLightCone6(vec3 light,vec3 right,vec3 up) {
    // Fixed midpoint offsets of the quadratic intervals. The rotation
    // sequence is invariant across all view samples on the ray.
    vec2 c=vec2(1,0);
    mat2 rotation=mat2(-0.737368878,0.675490294,-0.675490294,-0.737368878);
    // Match the sign convention of the generic rotation exactly.
    LightCone6 n;
    n.a=(light+(right*c.x+up*c.y)*uVolumeSampling.x)*(1.0/72.0);c=rotation*c;
    n.b=(light+(right*c.x+up*c.y)*uVolumeSampling.x)*(5.0/72.0);c=rotation*c;
    n.c=(light+(right*c.x+up*c.y)*uVolumeSampling.x)*(13.0/72.0);c=rotation*c;
    n.d=(light+(right*c.x+up*c.y)*uVolumeSampling.x)*(25.0/72.0);c=rotation*c;
    n.e=(light+(right*c.x+up*c.y)*uVolumeSampling.x)*(41.0/72.0);c=rotation*c;
    n.f=(light+(right*c.x+up*c.y)*uVolumeSampling.x)*(61.0/72.0);
    return n;
}
float lightDepth6(vec3 p,float height,float coverage,float thickness,float footprint,vec3 light,LightCone6 n) {
    if(uRayDiagnostics!=0) oReuse.r+=1.0;
    float extent=min((1.0-height)*thickness/max(light.y,0.08),thickness*4.0);
    float sum=lightNode(p,height,coverage,thickness,footprint,extent,n.a,1.0/36.0,true)
             +lightNode(p,height,coverage,thickness,footprint,extent,n.b,3.0/36.0,true)
             +lightNode(p,height,coverage,thickness,footprint,extent,n.c,5.0/36.0,false)
             +lightNode(p,height,coverage,thickness,footprint,extent,n.d,7.0/36.0,false)
             +lightNode(p,height,coverage,thickness,footprint,extent,n.e,9.0/36.0,false)
             +lightNode(p,height,coverage,thickness,footprint,extent,n.f,11.0/36.0,false);
    return sum*extent*(18.0*uVolumeField.z/thickness)*uVolumeShape.z;
}
float volumeLightDepth(vec3 p,float height,float coverage,float thickness,float footprint,
                    vec3 light,vec3 right,vec3 up) {
    if(uRayDiagnostics!=0) oReuse.r+=1.0;
    float extent=min((1.0-height)*thickness/max(light.y,0.08),thickness*4.0);
    int samples=clamp(uVolumeBudget.y,1,16);
    float sum=0.0;
    vec2 coneDirection=vec2(1,0);
    for(int i=0;i<samples;++i) {
        float a=float(i)/float(samples),b=float(i+1)/float(samples);
        float first=a*a*extent,last=b*b*extent,offset=(first+last)*0.5;
        vec3 cone=(right*coneDirection.x+up*coneDirection.y)*(offset*uVolumeSampling.x);
        sum+=volumeDensity(p+light*offset+cone,height+(light.y*offset+cone.y)/thickness,
            coverage,i<2,footprint,0.5*(last-first))*(last-first);
        coneDirection=vec2(-0.737368878*coneDirection.x-0.675490294*coneDirection.y,
            0.675490294*coneDirection.x-0.737368878*coneDirection.y);
    }
    return sum*(18.0*uVolumeField.z/thickness)*uVolumeShape.z;
}
float volumePhase(float cosine,float g) {
    float denominator=max(1.0+g*g-2.0*g*cosine,0.01);
    return (1.0-g*g)/(denominator*sqrt(denominator));
}
vec4 cloudLayer(vec3 background,vec3 direction,vec3 samplePosition,float angularFootprint,bool night) {
    if(direction.y<=0.10 || uVolumeField.y<=0.0 || uVolumeField.z<=0.0) return vec4(0,0,0,1);
    vec3 xi=(queryPosition(direction,samplePosition)-uSkyCenter)/max(uFieldScaleRadius,1e-4);
    vec2 slope=direction.xz/max(direction.y,0.10);
    vec2 projected=(xi.xz+(vec2(0.35)-xi.yy)*slope)*uVolumeField.x;
    float originHeight=xi.y-direction.y;
    float firstHeight=clamp((originHeight-0.35)/uVolumeField.w,0.0,1.0);
    if(firstHeight>=1.0) return vec4(0,0,0,1);
    // Wind is in world units per second, matching the world-coordinate convention.
    vec3 motion=vec3(uVolumeMotion.x,-uVolumeMotion.z,uVolumeMotion.y)
        *(uTime*uVolumeField.x/max(uFieldScaleRadius,1e-4));
    vec3 start=vec3(projected.x,0,projected.y)-motion;
    float thickness=uVolumeField.w*uVolumeField.x;
    vec3 segment=vec3(slope.x,1.0,slope.y)*thickness;
    float footprint=angularFootprint*uVolumeField.x*0.35/(direction.y*direction.y);
    float weather=clamp((textureLod(uCloudShape,vec3(start.x*0.17,0.37,start.z*0.17),0.0).r-0.45)*2.5,0.0,1.0);
    float coverage=clamp(uVolumeField.y+(weather-0.5)*uVolumeMotion.w,0.001,0.995);
    int samples=clamp(uVolumeBudget.x,8,256);
    float stepLength=length(segment)*(1.0-firstHeight)/float(samples);
    float extinction=18.0*uVolumeField.z/thickness;
    vec3 light=night ? moonDirection() : sunDirection();
    vec3 right=normalize(cross(light,abs(light.y)>0.98 ? vec3(0,0,1) : vec3(0,1,0)));
    vec3 up=cross(right,light);
    bool factorized=(uMethod==10 || uMethod==12) && uVolumeBudget.y==6;
    LightCone6 lightCone;
    if(factorized)lightCone=makeLightCone6(light,right,up);
    float cosine=dot(direction,light);
    float phase=0.55+0.45*mix(volumePhase(cosine,uVolumeOptics.x),volumePhase(cosine,-0.25),0.18);
    float powderView=1.0-smoothstep(-0.1,0.7,cosine);
    vec3 sunlight=night ? vec3(0.13,0.17,0.28) : vec3(1.0,0.93,0.79);
    vec3 ambient=night ? vec3(0.018,0.027,0.052) : vec3(0.26,0.32,0.42);
    float jitter=0.5+(hash13(vec3(floor(projected*2048.0),5.0))-0.5)*uVolumeSampling.y;
    float transmittance=1.0;
    vec3 radiance=vec3(0);
    int emptyStep=max(uVolumeBudget.z,1), i=0,emptyCount=0;
    bool fine=emptyStep==1;
    // Per-ray light-depth anchors. The view integral and its origin are unchanged.
    // No inter-pixel radiance or texture cache is used in method 10.
    bool adaptiveLight=uMethod==10 && uReuseTolerance>0.0 && uVolumeShape.z>0.0;
    int anchorStart=-1,anchorMid=-1,anchorEnd=-1;
    float depthStart=0.0,depthMid=0.0,depthEnd=0.0;
    bool interpolateLight=false;
    float lightTolerance=0.5*uReuseTolerance;
    int anchorSpan=stepLength*max(uVolumeOptics.w,1.0)*8.0<0.5 ? 8 : 4;
    while(i<samples) {
        float height=mix(firstHeight,1.0,(float(i)+jitter)/float(samples));
        vec3 p=start+segment*height;
        float signal=volumeShapeSignal(p,height);
        if(!fine) {
            if(signal>max(1.0-coverage-0.03,0.0)) {
                fine=true;i=max(i-emptyStep+1,0);emptyCount=0;continue;
            }
            i+=emptyStep;continue;
        }
        float base=clamp((signal-(1.0-coverage))/max(coverage,0.001),0.0,1.0);
        float density=volumeRefine(p,height,base,footprint,0.5*stepLength);
        ++i;
        if(density<=0.0001) { if(++emptyCount>=4 && emptyStep>1) fine=false;continue; }
        emptyCount=0;
        float attenuation=exp(-density*extinction*stepLength);
        float lightDepth=0.0;
        if(uVolumeShape.z>0.0) {
            if(uRayDiagnostics!=0) oReuse.g+=1.0;
            int j=i-1;
            if(!adaptiveLight) {
                lightDepth=factorized?lightDepth6(p,height,coverage,thickness,footprint,light,lightCone)
                    :volumeLightDepth(p,height,coverage,thickness,footprint,light,right,up);
            } else if(j>anchorEnd) {
                // Avoid expensive lookahead when near the end of the ray or
                // when the remaining transmittance is already small.
                lightDepth=factorized?lightDepth6(p,height,coverage,thickness,footprint,light,lightCone):volumeLightDepth(p,height,coverage,thickness,footprint,light,right,up);
                anchorStart=j;anchorMid=j;anchorEnd=j;depthStart=lightDepth;
                interpolateLight=false;
                int span=min(anchorSpan, samples-1-j);
                span-=span%2;
                if(span>=4 && transmittance>0.05) {
                    anchorMid=j+span/2;anchorEnd=j+span;
                    float hm=mix(firstHeight,1.0,(float(anchorMid)+jitter)/float(samples));
                    float he=mix(firstHeight,1.0,(float(anchorEnd)+jitter)/float(samples));
                    depthMid=factorized?lightDepth6(start+segment*hm,hm,coverage,thickness,footprint,light,lightCone):volumeLightDepth(start+segment*hm,hm,coverage,thickness,footprint,light,right,up);
                    depthEnd=factorized?lightDepth6(start+segment*he,he,coverage,thickness,footprint,light,lightCone):volumeLightDepth(start+segment*he,he,coverage,thickness,footprint,light,right,up);
                    // Test curvature in the optical response, not the raw RGB.
                    // Include all extinction scales used by single/multiple scattering.
                    float prediction=0.5*(depthStart+depthEnd);
                    // For a in (0,1], |exp(-a*x)-exp(-a*y)| <=
                    // |x-y|/(1+min(x,y)); avoids six exponential evaluations.
                    float error=abs(depthMid-prediction)/(1.0+min(depthMid,prediction));
                    // Midpoint residual is a heuristic, not a certified bound.
                    interpolateLight=error<=lightTolerance;
                }
            } else if(j==anchorStart) lightDepth=depthStart;
            else if(j==anchorMid) lightDepth=depthMid;
            else if(j==anchorEnd) lightDepth=depthEnd;
            else if(interpolateLight) {
                if(j<anchorMid) lightDepth=mix(depthStart,depthMid,float(j-anchorStart)/float(anchorMid-anchorStart));
                else lightDepth=mix(depthMid,depthEnd,float(j-anchorMid)/float(anchorEnd-anchorMid));
            } else lightDepth=factorized?lightDepth6(p,height,coverage,thickness,footprint,light,lightCone):volumeLightDepth(p,height,coverage,thickness,footprint,light,right,up);
        }
        float single=exp(-lightDepth);
        float multiple=uVolumeOptics.y*(0.45*exp(-lightDepth*0.25)+0.15*exp(-lightDepth*0.0625));
        float powder=mix(1.0,0.5+0.5*(1.0-exp(-density*6.0)),uVolumeOptics.z*powderView);
        vec3 source=ambient*mix(0.42,1.2,height)+sunlight*(single+multiple)*phase*powder*1.8;
        radiance+=transmittance*(1.0-attenuation)*source;
        transmittance*=attenuation;
        float brightest=max(max(background.r,background.g),max(background.b,0.0625));
        if(transmittance<min(0.008,0.0005/brightest)) {transmittance=0.0;break;}
    }
    float opacity=1.0-transmittance;
    if(opacity<=0.0001) return vec4(0,0,0,1);
    vec3 cloudColor=radiance/opacity;
    cloudColor=min(cloudColor,vec3(0.5))+(1.0-exp(-max(cloudColor-0.5,vec3(0))*2.0))*0.5;
    float haze=(1.0-smoothstep(0.08,0.24,direction.y))*0.35;
    vec3 fog=night ? vec3(0.025,0.045,0.085) : volumeAtmosphere(vec3(direction.x,0,direction.z));
    
#ifdef SKY_GALLERY
    if(!night){
        float nearSun=pow(max(cosine,0.),4.);
        float bright=smoothstep(.09,.83,dot(cloudColor,vec3(.22,.72,.06)));
        vec3 shadow=mix(vec3(.17,.28,.54),vec3(.49,.26,.38),nearSun);
        vec3 highlight=mix(vec3(2.3,1.85,1.38),vec3(4.8,2.06,.69),nearSun);
        cloudColor=mix(shadow,highlight,bright);
        cloudColor+=vec3(2.5,1.33,.6)*pow(max(cosine,0.),24.)*(1.-opacity);
    }
    cloudColor=mix(cloudColor,fog,haze);
#else
    cloudColor=mix(cloudColor,fog,haze);
#endif

    float fade=smoothstep(0.10,0.18,direction.y);
    return vec4(cloudColor*opacity*fade,mix(1.0,transmittance,fade));
}
vec3 volumeClouds(vec3 background,vec3 direction,vec3 samplePosition,float angularFootprint,bool night) {
    vec4 layer=cloudLayer(background,direction,samplePosition,angularFootprint,night);
    return background*layer.a+layer.rgb;
}

// Lawlor and Genetti (2011): emissive footprint multiplied by altitude profiles,
// integrated along a spatial ray. Procedural advection replaces their fluid/spline data.
// These are scaled research-scene heights, not a magnetospheric particle simulation.
bool auroraInterval(vec3 origin,vec3 direction,out float begin,out float end) {
    if(abs(direction.y)<1e-6) return false;
    float a=(uAuroraVolume.x-origin.y)/direction.y;
    float b=(uAuroraVolume.x+uAuroraVolume.y-origin.y)/direction.y;
    begin=max(min(a,b),0.0); end=max(a,b);
    return end>begin;
}
float auroraCoordinate(vec2 p,vec2 drift) {
    if(uRayDiagnostics!=0) oReuse.b+=1.0;
    vec2 flow=textureLod(uCloudDetail,vec3(p*0.12+drift,0.37),0.0).rg-0.5;
    
#ifdef SKY_GALLERY
    float warp=.86*sin(p.x*1.26+uTime*uAuroraVolume.w)+.25*sin(p.x*3.13+flow.x*1.2);
#else
    float warp=0.80*sin(p.x*0.8+uTime*uAuroraVolume.w)+0.35*sin(p.x*2.3+flow.x*3.0);
#endif

    return p.y+warp+flow.y*0.45;
}
float auroraErf(float value) {
    // Abramowitz-Stegun 7.1.26. Used to integrate a thin Gaussian curtain
    // over the whole march interval instead of occasionally missing it.
    float x=abs(value),t=1.0/(1.0+0.3275911*x);
    float polynomial=((((1.061405429*t-1.453152027)*t+1.421413741)*t-0.284496736)*t+0.254829592)*t;
    return sign(value)*(1.0-polynomial*exp(-x*x));
}
float curtainInterval(float distance,float interval,float width) {
    float extent=abs(interval);
    if(extent<width*0.1) return exp(-0.5*distance*distance/(width*width));
    float scale=0.70710678118/width;
    float first=(distance-0.5*extent)*scale,last=(distance+0.5*extent)*scale;
    return max(1.2533141373*width/extent*(auroraErf(last)-auroraErf(first)),0.0);
}
float auroraFootprint(vec2 horizontal,vec2 interval,float pixelRadius,bool sharedBoundary,inout bool previousValid,inout float previousBoundary) {
    
#ifdef SKY_GALLERY
    // Rotate curtain and sample interval together in the fixed world frame.
    float azimuth=1.16;
    vec2 cs=vec2(cos(azimuth),sin(azimuth));
    mat2 toLocal=mat2(cs,vec2(-cs.y,cs.x));
    vec2 p=toLocal*horizontal*.65,halfStep=toLocal*interval*.325;
#else
    vec2 p=horizontal*0.65,halfStep=interval*0.325;
#endif

    vec2 drift=vec2(uTime*uAuroraVolume.w*0.18,-uTime*uAuroraVolume.w*0.07);
    float originalWidth=max(uAuroraVolume.z*0.65,0.002);
    float width=sqrt(originalWidth*originalWidth+pixelRadius*pixelRadius/12.0);
    bool prune=uMethod==10 || uMethod==12;
    if(prune) {
        // Bound both the warp of the center and the variation between
        // endpoints. Normalized noise channels are in [0,1].
#ifdef SKY_GALLERY
        float centerBound=2.435;
        float variation=2.0*abs(halfStep.y)+min(1.72,2.1672*abs(halfStep.x))+0.50+0.45+min(2.20,0.968*abs(halfStep.x));
        float nearest=min(abs(p.y+3.6),min(abs(p.y+6.35),abs(p.y+9.1)));
#else
        float centerBound=2.475;
        float variation=2.0*abs(halfStep.y)+min(1.60,1.28*abs(halfStep.x))+0.70+0.45+min(2.20,0.968*abs(halfStep.x));
        float nearest=min(abs(p.y+4.0),min(abs(p.y+8.5),abs(p.y+13.0)));
#endif
        float margin=1e-4*(1.0+abs(p.y)+variation+width);
        if(nearest>centerBound+0.5*variation+6.0*width+margin) {
            previousValid=false;return 0.0;
        }
    }
    float coordinate=auroraCoordinate(p,drift);
    float firstCoordinate=sharedBoundary && previousValid ? previousBoundary : auroraCoordinate(p-halfStep,drift);
    float lastCoordinate=auroraCoordinate(p+halfStep,drift);
    previousBoundary=lastCoordinate;previousValid=true;
    float footprint=0.0;
    for(int curtain=0;curtain<3;++curtain) {
        
#ifdef SKY_GALLERY
    float offset=-3.6-float(curtain)*2.75,phase=float(curtain)*2.3;
#else
    float offset=-4.0-float(curtain)*4.5,phase=float(curtain)*2.3;
#endif

        // The curtain center has amplitude 1.10 and derivative <= 1.10*0.44.
        // Bound the integration interval before evaluating the trigonometric
        // endpoints or fetching the streak texture. The integral is an
        // average of a Gaussian; beyond 6 sigma its value is <= exp(-18).
        float intervalBound=abs(lastCoordinate-firstCoordinate)+min(2.20,0.968*abs(halfStep.x));
        float support=0.5*intervalBound+6.0*width+1e-4*(1.0+abs(coordinate)+intervalBound+width);
        if(prune && abs(coordinate-offset)>1.10+support)continue;
        float center=offset+1.10*sin(p.x*0.44+phase);
        if(prune && abs(coordinate-center)>support)continue;
        float first=firstCoordinate-(offset+1.10*sin((p.x-halfStep.x)*0.44+phase));
        float last=lastCoordinate-(offset+1.10*sin((p.x+halfStep.x)*0.44+phase));
        float streak=textureLod(uCloudShape,vec3(p.x*0.70+drift.x,0.19+float(curtain)*0.11,0.51),0.0).r;
        
#ifdef SKY_GALLERY
    float rays=(.36+1.2*streak*streak)*(1.-float(curtain)*.27);
#else
    float rays=0.28+1.2*streak*streak;
#endif

        footprint+=curtainInterval(coordinate-center,last-first,width)*rays*(originalWidth/width);
    }
    return footprint;
}
vec3 volumetricAurora(vec3 direction,vec3 samplePosition,float angularFootprint) {
    vec3 q=(queryPosition(direction,samplePosition)-uSkyCenter)/max(uFieldScaleRadius,1e-4);
    vec3 origin=q-direction; // Equals (o-s0)/R for the origin-aware representation.
    float begin,end;
    if(!auroraInterval(origin,direction,begin,end) || uVolumeAuroraIntensity<=0.0) return vec3(0);
    int samples=clamp(uVolumeBudget.w,16,512);
    float stepLength=(end-begin)/float(samples);
    vec3 radiance=vec3(0);
    // Midpoint height profiles with segment-integrated curtain footprints.
    // Sampling is deterministic and independent of screen coordinates.
    bool sharedBoundary=uMethod==10 || uMethod==11 || uMethod==12;
    float previousBoundary=0.0;bool previousValid=false;
    for(int i=0;i<samples;++i) {
        if(uRayDiagnostics!=0) oReuse.a+=1.0;
        float distance=begin+(float(i)+0.5)*stepLength;
        vec3 p=origin+direction*distance;
        float h=clamp((p.y-uAuroraVolume.x)/uAuroraVolume.y,0.0,1.0);
        float pixelRadius=angularFootprint*distance*0.65;
        float flux=auroraFootprint(p.xz,direction.xz*stepLength,pixelRadius,sharedBoundary,previousValid,previousBoundary);
        float green=exp(-pow(abs(h-0.25)/0.19,2.0));
        float violet=exp(-pow(abs(h-0.075)/0.055,2.0));
        float red=exp(-pow(abs(h-0.74)/0.25,2.0))*0.24;
        
#ifdef SKY_GALLERY
    vec3 emission=vec3(.033,1.,.49)*green+vec3(.18,.11,.73)*violet+vec3(.69,.17,.98)*red;
        emission+=vec3(.01,.47,.59)*exp(-pow(abs(h-.47)/.22,2.));
#else
    vec3 emission=vec3(0.08,1.0,0.32)*green+vec3(0.43,0.10,0.90)*violet+vec3(1.0,0.08,0.12)*red;
#endif

        float envelope=smoothstep(0.0,0.035,h)*(1.0-smoothstep(0.90,1.0,h));
        radiance+=emission*(flux*envelope*stepLength);
    }
    return radiance*(uVolumeAuroraIntensity*2.2/uAuroraVolume.y)*smoothstep(0.0,0.08,direction.y);
}
