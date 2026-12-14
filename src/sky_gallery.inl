        int landscape_=0, exportStep_=0;
        bool saveClean_=false;
        gfx::research::Shader coastShader_;
        gfx::research::Mesh coast_,lake_;
        gfx::research::Framebuffer mirror_;
        glm::mat4 coastModel_{1.f};
        std::filesystem::path exportDir_;
        std::ofstream galleryLog_;
        const char* sceneTag() const {return landscape_==1?"balloon-lake":"aurora-fjord";}
        void setLandscape(int index){
            bool change=(landscape_!=0)!=(index!=0);
            landscape_=index;
            if(change&&!loadSkyShader())throw std::runtime_error("Sky shader failed");
            resetBenchmarkParameters();
            record_=nullTest_=animateSky_=false;
            method_=METHOD_ORIGIN_AWARE_FIXED_DISTANCE;
            objectReflections_=true;
            if(!index){
                skyMode_=4;skyRadius_=6000.f;camera_.set_target(cameraBaseTarget_);
                camera_.set_pitch(.12f);return;
            }
            if(!coastShader_.id()){
                const gfx::research::ShaderFile files[]={
                    {gfx::research::ShaderStage::Vertex,root_/"shaders/landscape.vert"},
                    {gfx::research::ShaderStage::Fragment,root_/"shaders/landscape.frag"}};
                if(!coastShader_.load(files))throw std::runtime_error("Landscape shader failed");
                lake_=gfx::research::make_plane(240.f,12);
            }
            const bool polar=index==2;
            skyMode_=polar?6:4;cloudCoverage_=.692f;cloudDensity_=1.21f;cloudScale_=1.08f;
            skyRadius_=fieldScaleRadius_=30.f;
            const float yaw=polar?1.065f:-1.45f, pitch=polar?-.247f:-.135f;
            sunElevation_=polar?.392f:.271f;
            volume_.coverage=polar?0.f:.127f;
            volume_.scale=.88f;
            volume_.density=1.31f;
            volume_.detail=.45f;
            volume_.weather=.13f;
            volume_.cloudSamples=80;
            volume_.auroraSamples=176;
            volume_.auroraHeight=2.9f;
            volume_.auroraIntensity=polar?4.6f:1.15f;
            volume_.atmosphereExposure=.075f;volume_.turbidity=2.55f;volume_.auroraWidth=.043f;volume_.auroraBase=1.47f;
            starIntensity_=6.2f;
            const glm::vec3 origin{4.2f,0.f,4.7f};
            coastModel_=glm::rotate(glm::translate(glm::mat4(1),origin),yaw,glm::vec3(0,1,0));
            camera_.set_yaw(yaw);camera_.set_pitch(pitch);
            camera_.set_distance(7.f);camera_.set_fov(54.f);
            camera_.set_target({0,0,0});
            camera_.set_target(origin+glm::vec3(0,1.15f,0)-camera_.position());
            landscape::Builder{}.build(polar,coast_);
        }
        void drawLandscape(const glm::mat4& vp){
            if(!mirror_.id()){
                const gfx::research::ColorAttachmentDesc desc[]={{GL_RGBA16F,GL_LINEAR,GL_LINEAR}};
                if(!mirror_.create(renderWidth_,renderHeight_,desc,true))throw std::runtime_error("Mirror allocation failed");
            }else if(mirror_.width()!=renderWidth_||mirror_.height()!=renderHeight_) {
                if(!mirror_.resize(renderWidth_,renderHeight_))throw std::runtime_error("Mirror resize failed");
            }
            coastShader_.bind();
            coastShader_.set_mat4("uModel",coastModel_);
            coastShader_.set_mat4("uVP",vp);
            coastShader_.set_vec3("uEye",camera_.position());
            coastShader_.set_int("uPolar",landscape_==2);
            coastShader_.set_int("uMirror",7);
            glBindTextureUnit(7,0);
            mirror_.bind();
            const float clear[]={0,0,0,0};
            glClearBufferfv(GL_COLOR,0,clear);glClear(GL_DEPTH_BUFFER_BIT);
            coastShader_.set_int("uPass",1);coast_.draw();
            sceneTarget_.bind();
            coastShader_.set_int("uPass",0);coast_.draw();
            glBindTextureUnit(7,mirror_.color());
            coastShader_.set_int("uPass",2);lake_.draw();
            glBindTextureUnit(7,0);
        }
        void beginShot(){
            if(!exportStep_){
                exportDir_=launchOptions_.galleryRoot/("sky-"+std::to_string(std::chrono::system_clock::now().time_since_epoch().count()));
                std::filesystem::create_directories(exportDir_);
                galleryLog_.open(exportDir_/"frames.csv");
                galleryLog_<<"scene,sky,method,width,height,time,eye_x,eye_y,eye_z,yaw,pitch,fov,R,S,coverage,steps,light,aurora,sunElevation,auroraIntensity,starIntensity,exposure,cloudCoverage,cloudDensity,cloudScale,auroraWidth,auroraBase,auroraHeight,volumeScale,volumeDensity,volumeDetail,weather,turbidity\n";
            }
            const int count=launchOptions_.lgarrGallery?8:(launchOptions_.single?1:4);
            if(exportStep_%count==0)setLandscape(exportStep_/count+1);
            if(launchOptions_.lgarrGallery){
                constexpr std::array<int,8> methods{2,6,7,8,11,10,12,9};
                method_=methods[exportStep_%count];
                if(method_==9){volume_.cloudSamples=256;volume_.lightSamples=16;volume_.emptyStep=1;volume_.auroraSamples=512;}
            }else method_=launchOptions_.single ? 2:exportStep_%count;
        }
        std::array<std::vector<glm::vec4>,3> storedGallery_;
        std::ofstream galleryError_;
        void compareGallery(){
            // The fourth rendering evaluates the *same* origin-aware method
            // using rasterized world positions instead of depth inversion.
            const auto n=std::size_t(renderWidth_)*renderHeight_;
            auto rgba=[&](GLuint tex,std::vector<glm::vec4>& out){
                out.resize(n);
                glGetTextureImage(tex,0,GL_RGBA,GL_FLOAT,GLsizei(n*sizeof(glm::vec4)),out.data());
            };
            if(method_<3){rgba(postTarget_.color(2),storedGallery_[method_]);return;}
            std::vector<glm::vec4> reference,base;
            rgba(postTarget_.color(2),reference);
            rgba(sceneTarget_.color(),base);
            std::vector<float> depth(n);
            glGetTextureImage(sceneTarget_.depth(),0,GL_DEPTH_COMPONENT,GL_FLOAT,GLsizei(n*sizeof(float)),depth.data());
            if(!galleryError_.is_open()){
                galleryError_.open(exportDir_/"differences.csv");
                galleryError_<<"scene,method,region,pixels,linear_rgb_rmse_to_explicit_origin_aware\n";
            }
            for(int m=0;m<3;m++)for(int region=0;region<2;region++){
                std::size_t count=0;
                double total=0;
                for(std::size_t i=0;i<n;++i){
                    bool sky=depth[i]>=.999999f;
                    bool lake=!sky&&base[i].a>.7f&&base[i].a<.8f;
                    if(!(region==0?sky:lake))continue;
                    glm::dvec3 d=glm::dvec3(storedGallery_[m][i])-glm::dvec3(reference[i]);
                    total+=glm::dot(d,d);
                    ++count;
                }
                if(!count||!std::isfinite(total))throw std::runtime_error("Invalid gallery region");
                galleryError_<<sceneTag()<<','<<methodId(m)<<','<<(region?"lake":"sky")<<','<<count<<','
                             <<std::setprecision(10)<<std::sqrt(total/(3.*count))<<std::endl;
            }
            if(!galleryError_)throw std::runtime_error("Could not save gallery differences");
        }
        void compareLgarrGallery(){
            auto image=readTextureRgba(postTarget_.color(2),renderWidth_,renderHeight_);
            if(method_==2){lgarrExact_=std::move(image);return;}
            const auto base=readTextureRgba(sceneTarget_.color(0),renderWidth_,renderHeight_);
            const std::size_t n=std::size_t(renderWidth_)*renderHeight_;
            if(lgarrExact_.size()!=image.size())throw std::runtime_error("Missing landscape reference");
            std::vector<float> depth(n);
            glGetTextureImage(sceneTarget_.depth(),0,GL_DEPTH_COMPONENT,GL_FLOAT,GLsizei(n*sizeof(float)),depth.data());
            if(!galleryError_.is_open()){
                galleryError_.open(exportDir_/"lgarr_differences.csv");
                galleryError_<<"scene,method,region,pixels,linear_rgb_rmse_to_matched_direct\n";
            }
            for(int region=0;region<2;++region){
                std::size_t count=0;double sum=0;
                for(std::size_t i=0;i<n;++i){
                    const bool sky=depth[i]>=.999999f;
                    const bool lake=!sky&&base[4*i+3]>.7f&&base[4*i+3]<.8f;
                    if(!(region==0?sky:lake))continue;
                    ++count;for(int k=0;k<3;++k){double d=double(image[4*i+k])-lgarrExact_[4*i+k];sum+=d*d;}
                }
                if(!count||!std::isfinite(sum))throw std::runtime_error("Invalid LGARR landscape region");
                galleryError_<<sceneTag()<<','<<methodId(method_)<<','<<(region==0?"sky":"lake")<<','<<count<<','<<std::setprecision(12)<<std::sqrt(sum/(3.*count))<<std::endl;
            }
        }
        void saveShot(bool batch){
            const auto time=std::to_string(std::chrono::system_clock::now().time_since_epoch().count());
            const std::string stem=std::string(landscape_?sceneTag():"studio")+"-"+methodId(method_)+(batch?"":"-"+time);
            const auto path=(batch?exportDir_:launchOptions_.galleryRoot)/(stem+".png");
            glBindFramebuffer(GL_READ_FRAMEBUFFER,postTarget_.id());
            glReadBuffer(GL_COLOR_ATTACHMENT0);
            if(!gfx::research::save_framebuffer_png(path,renderWidth_,renderHeight_))throw std::runtime_error("PNG export failed");
            gfx::research::Framebuffer::bind_default();
            if(!batch)return;
            if(launchOptions_.lgarrGallery) compareLgarrGallery();
            else if(!launchOptions_.single)compareGallery();
            const auto eye=camera_.position();
            galleryLog_<<sceneTag()<<','<<SKY_MODE_IDS[skyMode_]<<','<<methodId(method_)<<','<<renderWidth_<<','<<renderHeight_
                <<','<<frozenTime_<<','<<eye.x<<','<<eye.y<<','<<eye.z<<','<<camera_.yaw()<<','<<camera_.pitch()<<','<<camera_.fov()
                <<','<<skyRadius_<<','<<skyRadius_<<','<<volume_.coverage<<','<<(skyMode_>=4&&volume_.coverage>0?volume_.cloudSamples:0)<<','<<(skyMode_>=4&&volume_.coverage>0?volume_.lightSamples:0)
                <<','<<(skyMode_==6?volume_.auroraSamples:0)<<','<<sunElevation_<<','<<volume_.auroraIntensity<<','<<starIntensity_<<','<<volume_.atmosphereExposure<<','<<cloudCoverage_<<','<<cloudDensity_<<','<<cloudScale_
                <<','<<volume_.auroraWidth<<','<<volume_.auroraBase<<','<<volume_.auroraHeight<<','<<volume_.scale<<','<<volume_.density
                <<','<<volume_.detail<<','<<volume_.weather<<','<<volume_.turbidity<<std::endl;
            if(!galleryLog_)throw std::runtime_error("Gallery metadata write failed");
            std::cout<<path.string()<<std::endl;
            if(++exportStep_==(launchOptions_.lgarrGallery?16:(launchOptions_.single?2:8)))close();
        }
