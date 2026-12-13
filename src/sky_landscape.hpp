#pragma once

#include <gfx/research/mesh.hpp>
#include <glm/geometric.hpp>
#include <cmath>
#include <array>
#include <vector>
#include <algorithm>
#include <cstdint>

namespace landscape {
using V=glm::vec3;
using Mesh=gfx::research::Mesh;
constexpr float tau=6.28318530718f;
// The landscape VAO uses location 1 for linear radiance, not for unit normals.
// All vertices are in local view-aligned coordinates. The lake is y=0.
struct Builder {
    std::vector<gfx::research::Vertex> v;
    std::vector<std::uint32_t> ix;
    std::uint32_t seed=9821;
    float rnd() {
        seed=1664525u*seed+1013904223u;
        return float(seed>>8)/16777216.f;
    }
    void tri(V a,V b,V c,V rgb) {
        auto n=std::uint32_t(v.size());
        for(V p:{a,b,c}) v.push_back({p,rgb,{}});
        ix.insert(ix.end(),{n,n+1,n+2});
    }
    void quad(V a,V b,V c,V d,V rgb){tri(a,b,c,rgb);tri(a,c,d,rgb);}
    void box(V p,V size,V c) {
        V a=p-size*.5f,x(size.x,0,0),y(0,size.y,0),z(0,0,size.z);
        quad(a+z,a+x+z,a+x+y+z,a+y+z,c);
        quad(a,a+x,a+x+y,a+y,c*.8f);
        quad(a,a+y,a+y+z,a+z,c*.62f);
        quad(a+x,a+x+y,a+x+y+z,a+x+z,c*.78f);
        quad(a+y,a+y+x,a+y+x+z,a+y+z,c*1.12f);
        quad(a,a+x,a+x+z,a+z,c*.45f);
    }
    void stem(V a,V b,float r,V c) {
        V w=glm::normalize(b-a);
        V x=r*glm::normalize(glm::cross(w,V(0,0,1))),z=glm::cross(x,w);
        quad(a-x,b-x,b+x,a+x,c);
        quad(a-z,b-z,b+z,a+z,c);
    }
    void ring(V p,float r,float t,float h,int n,V c,float stretch=1.f) {
        auto q=[&](int i,float d,float ht){float a=tau*(i%n)/n;return p+V(d*std::cos(a),ht,d*stretch*std::sin(a));};
        for(int i=0;i<n;++i){
            auto a=q(i,r,0),b=q(i+1,r,0),e=q(i,t,h),d=q(i+1,t,h);
            V tint=c*(.74f+.22f*std::sin((i+.5f)*tau/n-.82f));
            tri(a,b,d,tint);
            if(t>0){tri(d,e,a,tint);tri(q(0,0,h),e,d,c*1.18f);}
        }
    }
    void balloon(V p,float radius,int scheme) {
        const V ink{.018f,.038f,.065f}, ivory{1.7f,1.42f,.91f};
        const V fabric=std::array<V,3>{V(1.60f,.068f,.022f),V(.018f,.385f,.54f),V(1.95f,.48f,.017f)}[scheme];
        auto skin=[&](int i,int j) {
            float angle=tau*(i%96)/96.f;
            float t=-1.38f+2.9504f*j/32.f;
            float r=std::cos(t)*(.945f+.105f*std::sin(t))*(1.f-.033f*std::cos(16*angle));
            return p+radius*V(r*std::cos(angle),1.2f*std::sin(t)+.18f*std::cos(t),r*std::sin(angle));
        };
        for(int i=0;i<96;i++) for(int j=0;j<32;j++){
            auto a=skin(i,j),b=skin(i+1,j),c=skin(i+1,j+1),d=skin(i,j+1);
            V n=glm::normalize(glm::cross(d-a,b-a));
            float sun=std::max(0.f,glm::dot(n,V(-.76f,.58f,.29f)));
            V rgb=(i/6%2==0?fabric:ivory);
            if(j==3||j==5||j==25)rgb=ink;
            else if(j==4||j==24)rgb=V(1.9f,.8f,.065f);
            else if(j<3||j>25)rgb=fabric;
            quad(a,b,c,d,rgb*(.42f+sun*.86f)*(.92f+.08f*std::sin(i*tau/6)));
        }
        auto at=[&](float x,float y){return p+V(x,y,0)*radius;};
        for(float s:{-1.f,1.f})stem(at(s*.143f,-1.15f),at(s*.10f,-1.46f),.009f*radius,ink);
        box(at(0,-1.54f),radius*V(.235f,.18f,.18f),{.36f,.118f,.046f});
        box(at(0,-1.45f),radius*V(.256f,.04f,.21f),ink);
        box(at(0,-1.23f),radius*V(.118f,.074f,.075f),{3.f,.47f,.05f});
    }
    void mountains(bool polar) {
        for(int layer=0;layer<3;layer++){
            float z=-58.f+layer*11.f;
            V ridge=polar?std::array<V,3>{V(.055f,.112f,.208f),V(.026f,.060f,.116f),V(.008f,.025f,.050f)}[layer]:
                          std::array<V,3>{V(.23f,.426f,.636f),V(.152f,.30f,.39f),V(.083f,.195f,.19f)}[layer];
            for(int i=-11;i<12;i++){
                float u=i*.147f+.073f*layer, depth=-z+5*rnd(), x=u*depth;
                float height=depth*((polar?.10f:.055f)+(.035f+.122f*rnd())*std::min(1.f,std::abs(u)*1.53f)-layer*.035f);
                height=std::max(height,1.1f);
                V peak(x,height,-depth);
                const float w=depth*(.18f+.13f*rnd());
                for(int k=0;k<8;k++){
                    auto foot=[&](int j){return V(x+w*(j*.25f-1),-.23f,-depth+(.1f+.24f*std::sin(j*.392699f))*w);};
                    V a=foot(k),b=foot(k+1);
                    float shade=.68f+.22f*rnd()+.26f*float(k<4);
                    float snow=.27f+.18f*rnd();
                    V h=glm::mix(peak,a,snow),t=glm::mix(peak,b,.36f);
                    if(polar && layer<2){
                        tri(peak,h,t,shade*V(.125f,.207f,.321f));
                        quad(h,t,b,a,shade*ridge);
                    }else tri(peak,a,b,shade*ridge);
                }
            }
        }
    }
    void pine(V p,float h,bool snow) {
        V c=snow?V(.005f,.035f,.043f):V(.018f,.141f,.077f);
        box(p+V(0,h*.21f,0),V(.065f,.45f,.065f)*h,c*.43f);
        for(int i=0;i<3;i++){
            float r=h*(.216f-i*.038f);
            V q=p+V(0,h*(.18f+.195f*i),0);
            ring(q,r,0,h*.46f,7,c*(.64f+i*.21f));
            if(snow)ring(q+V(0,h*.103f,0),.81f*r,0,h*.365f,7,V(.060f,.111f,.158f)*(1.f+.25f*i));
        }
    }
    void cottage(V p,float s) {
        auto q=[&](float x,float y,float z){return p+V(x,y,z)*s;};
        const V wall{.125f,.022f,.012f},trim{.29f,.215f,.174f},glow{4.7f,1.17f,.12f},snow{.21f,.31f,.43f};
        box(q(0,.35f,0),s*V(1.24f,.70f,.91f),wall);
        tri(q(-.62f,.70f,.455f),q(.62f,.70f,.455f),q(0,1.27f,.455f),wall);
        for(float sign:{-1.f,1.f}) {
            float x=sign*.719f;
            for(float dh:{0.f,.066f})
                quad(q(0,1.27f+dh,.56f),q(x,.636f+dh,.56f),q(x,.636f+dh,-.56f),q(0,1.27f+dh,-.56f),dh>0?snow:V(.014f,.012f,.02f));
            quad(q(0,1.27f,.56f),q(x,.636f,.56f),q(x,.702f,.56f),q(0,1.336f,.56f),trim);
            box(q(sign*.586f,.35f,.456f),s*V(.045f,.70f,.04f),trim);
            box(q(sign*.369f,.355f,.47f),s*V(.282f,.32f,.034f),trim);
            for(float dx:{-.064f,.064f})for(float dy:{-.071f,.071f})
                box(q(sign*.369f+dx,.355f+dy,.49f),s*V(.108f,.124f,.02f),glow);
        }
        box(q(0,.266f,.47f),s*V(.222f,.53f,.04f),V(.027f,.012f,.009f));
        box(q(0,.875f,.47f),s*V(.19f,.17f,.033f),glow);
        box(q(.376f,1.15f,-.21f),s*V(.156f,.541f,.16f),V(.034f,.028f,.039f));
        box(q(.376f,1.42f,-.21f),s*V(.19f,.068f,.192f),snow);
    }
    void build(bool polar,Mesh& mesh){
        v.clear();ix.clear();seed=9821;
        mountains(polar);
        for(int side:{-1,1})for(int j=0;j<8;j++){
            float d=8.f+2.7f*j;
            float x=side*d*(.80f-.056f*j+.035f*rnd());
            V shore{x,-.53f,-d};
            float r=2.2f+.38f*j;
            ring(shore,r,r*.75f,.63f+.14f*j,13,polar?V(.018f,.033f,.052f):V(.385f,.137f,.042f));
            ring(shore+V(0,.63f+.14f*j,0),r*.754f,r*.4f,.42f+.04f*j,13,polar?V(.14f,.22f,.33f):V(.28f,.42f,.055f));
            for(int k=0;k<21;k++){
                V a=shore+V((rnd()-.54f)*1.15f*r,1.008f+.16f*j,(rnd()-.5f)*r*.9f);
                pine(a,(.6f+1.6f*rnd())*(polar?1.f:.61f),polar);
            }
        }
        if(polar) {
            ring({-4.1f,-.66f,-7.2f},2.68f,2.1f,.88f,14,{.025f,.037f,.062f},.70f);
            ring({-4.1f,.2f,-7.2f},2.19f,1.9f,.095f,14,{.194f,.28f,.42f},.70f);
            cottage({-2.85f,.29f,-6.76f},1.20f);
            cottage({-4.89f,.29f,-7.11f},.87f);
            for(float x:{-2.68f,-3.18f}){
                for(float z:{-5.0f,-5.51f,-6.0f})box({x,.067f,z},{.06f,.32f,.06f},{.062f,.033f,.022f});
            }
            box({-2.93f,.196f,-5.6f},{.62f,.064f,1.33f},{.13f,.073f,.032f});
        }else {
            balloon({-5.13f,5.08f,-11.9f},1.65f,0);
            balloon({1.76f,4.58f,-16.2f},1.28f,1);
            balloon({9.81f,6.31f,-20.4f},1.03f,2);
            balloon({-3.41f,4.15f,-22.f},.79f,2);
        }
        mesh.upload(v,ix);
    }
};
}
