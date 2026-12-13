#version 460 core
layout(location=0) in vec3 position;
layout(location=1) in vec3 radiance;
out vec3 world;
out vec3 rgb;
uniform mat4 uModel, uVP;
uniform int uPass;
void main(){
    world=(uModel*vec4(position,1)).xyz;
    rgb=radiance;
    vec3 q=world;
    if(uPass==1)q.y=-q.y;
    gl_Position=uVP*vec4(q,1);
}
