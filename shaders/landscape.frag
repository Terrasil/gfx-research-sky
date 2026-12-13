#version 460 core
in vec3 world;
in vec3 rgb;
layout(location=0) out vec4 base;
layout(location=1) out vec4 surface;
layout(location=2) out vec4 position;
uniform vec3 uEye;
uniform int uPass,uPolar;
uniform sampler2D uMirror;
void main(){
    vec3 n=vec3(0,1,0);
    if(uPass!=2){
        if(world.y<0.) discard;
        float d=length(world-uEye);
        vec3 mist=uPolar!=0 ? vec3(.019,.065,.150):vec3(1.48,.665,.265);
        float fog=smoothstep(9.,68.,d)*(uPolar!=0?.54:.49);
        vec3 lit=rgb;
        if(uPolar==0){
            lit*=vec3(1.22,1.02,.92);
            lit+=vec3(.105,.026,.008)*smoothstep(14.,42.,d);
        }else{
            lit*=vec3(.81,1.,1.16);
            lit+=vec3(.016,.06,.09)*smoothstep(18.,43.,d);
        }
        base=vec4(mix(lit,mist,fog),1.);
        surface=vec4(.5,1.,.5,1.);
    }else{
        vec2 p=world.xz;
        vec2 phase=vec2(dot(p,vec2(4.,12.)),dot(p,vec2(-7.,21.)));
        vec2 w=sin(phase)*exp(-.1*fwidth(phase))+.31*sin(phase*1.59)*exp(-.23*fwidth(phase));
        float amp=uPolar!=0?.0038:.0063;
        n=normalize(vec3((w.x-w.y)*amp,1.,(w.y+w.x)*amp*1.5));
        vec2 uv=gl_FragCoord.xy/vec2(textureSize(uMirror,0));
        vec4 mirror=texture(uMirror,clamp(uv+n.xz*vec2(.34,.52),.001,.999));
        vec3 water=uPolar!=0 ? vec3(.002,.021,.054):vec3(.018,.194,.29);
        base=vec4(water*.27+mirror.rgb*.73,.73*(1.-mirror.a));
        surface=vec4(.5*n+.5,.03);
    }
    position=vec4(world,1.);
}
