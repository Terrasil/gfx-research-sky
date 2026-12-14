        // Independent, matched LGARR study; historical suite remains unchanged.
        std::vector<PublicationCase> makeLgarrCases(bool full,bool smoke) const {
            std::vector<PublicationCase> cases;
            const auto group=[&](PublicationCase base, bool quality, bool capture) {
                base.quality=quality; base.capture=capture;
                const std::array<int,8> methods{2,9,6,7,8,11,10,12};
                // Quality order keeps both independent references available in memory.
                // Timing order alternates to reduce directional drift.
                if(quality) {
                    for(int m:methods) {auto c=base;c.method=m;cases.push_back(c);}
                } else {
                    std::array<int,7> order{2,6,7,8,11,10,12};
                    if(base.repeat%2)std::reverse(order.begin(),order.end());
                    for(int m:order) {auto c=base;c.method=m;cases.push_back(c);}
                }
            };
            int id=0;
            for(int mode:{4,5,6}) {
                for(int atlas : (full?std::vector<int>{512,1024}:std::vector<int>{1024}))
                for(float tolerance : (full?std::vector<float>{0.05f,0.10f,0.20f}:std::vector<float>{0.10f}))
                for(int pose=0;pose<(full?3:1);++pose) {
                    PublicationCase c; c.skyMode=mode;c.sweep="lgarr_quality";
                    c.groupId=c.sweep;c.pairId="quality-"+std::to_string(id++);
                    c.atlasWidth=atlas;c.reuseTolerance=tolerance;c.step=pose;
                    c.targetWidth=smoke?320:640;c.targetHeight=smoke?180:360;
                    c.skyRadius=pose==2?30.0f:300.0f;
                    c.cameraOffsetX=pose==1?4.0f:0.0f;c.cameraHeight=pose==1?2.0f:0.0f;
                    c.sphereX=pose==1?1.5f:0.0f;c.time=pose==1?28.0f:12.0f;
                    c.warmupFrames=smoke?3:8;c.sampleFrames=smoke?4:8;
                    group(c,true,atlas==1024 && tolerance==0.10f && pose==0);
                }
            }
            if(!smoke) {
                const auto resolutions=full?std::vector<std::pair<int,int>>{{1280,720},{1920,1080},{2560,1440},{3840,2160}}
                                           :std::vector<std::pair<int,int>>{{1280,720},{1920,1080}};
                for(int mode:{4,5,6}) for(auto [width,height]:resolutions)
                for(int pose=0;pose<(full?2:1);++pose)
                for(bool reflections:{false,true}) for(int repeat=0;repeat<2;++repeat) {
                    PublicationCase c;c.skyMode=mode;c.sweep="lgarr_timing";c.groupId=c.sweep;
                    c.pairId="timing-"+std::to_string(id++);c.targetWidth=width;c.targetHeight=height;
                    c.skyRadius=pose==1?30.0f:300.0f;c.cameraHeight=pose==1?2.0f:0.0f;
                    c.step=pose;c.repeat=repeat;c.reflectionsEnabled=reflections;
                    c.warmupFrames=16;c.sampleFrames=40;group(c,false,false);
                }
            }
            return cases;
        }

        void openLgarrLogs() {
            lgarrCasesLog_.open(publicationOutput_/"lgarr_cases.csv",std::ios::trunc);
            lgarrMetrics_.open(publicationOutput_/"lgarr_quality.csv",std::ios::trunc);
            lgarrReuse_.open(publicationOutput_/"lgarr_reuse.csv",std::ios::trunc);
            lgarrStages_.open(publicationOutput_/"lgarr_stages.csv",std::ios::trunc);
            rayWork_.open(publicationOutput_/"ray_work.csv",std::ios::trunc);
            if(!lgarrCasesLog_ || !lgarrMetrics_ || !lgarrReuse_ || !lgarrStages_ || !rayWork_)throw std::runtime_error("Cannot create LGARR logs");
            lgarrCasesLog_<<"case_id,pair_id,sweep,method,sky_mode,width,height,atlas_width,atlas_height,atlas_bytes,tolerance,camera_height,time,sky_radius,camera_offset_x,sphere_x,reflections,expected_samples,quality,capture\n";
            for(const auto& c:publicationCases_) {
                const bool atlas=c.method>=6&&c.method<=8;
                lgarrCasesLog_<<caseId(c)<<','<<c.pairId<<','<<c.sweep<<','<<methodId(c)<<','<<SKY_MODE_IDS[c.skyMode]<<','
                    <<c.targetWidth<<','<<c.targetHeight<<','<<c.atlasWidth<<','<<c.atlasWidth/2<<','
                    <<(atlas?std::size_t(c.atlasWidth)*c.atlasWidth/2*16:0)<<','<<c.reuseTolerance<<','
                    <<c.cameraHeight<<','<<c.time<<','<<c.skyRadius<<','<<c.cameraOffsetX<<','<<c.sphereX<<','
                    <<c.reflectionsEnabled<<','<<c.sampleFrames<<','<<c.quality<<','<<c.capture<<'\n';
            }
            lgarrCasesLog_.flush();
            lgarrMetrics_<<"case_id,pair_id,method,reference,region,pixels,mae,rmse,relative_rmse,max_abs,psnr_db,invalid_channels\n";
            lgarrReuse_<<"case_id,pair_id,method,region,pixels,cloud_eligible,cloud_reused,aurora_eligible,aurora_reused\n";
            lgarrStages_<<"case_id,sample,total_ms,atlas_ms,resolve_ms\n";
            rayWork_<<"case_id,pair_id,method,region,pixels,light_marches,light_sites,aurora_coordinates,aurora_steps\n";
            publicationManifest_<<"lgarr_schema=4\nlgarr_reconstruction=periodic_bilinear\nlgarr_cloud_tolerance_scale=0.65\nlgarr_blend_start=0.60\nlgarr_reused_counts=direct_evaluation_skipped\nlgarr_proposed=factorized-ray\nray_factorized_light_budget=6\nray_aurora_support_sigma=6\nray_aurora_pre_cull=bounded_center_and_variation\nray_adaptive_gate=midpoint_optical_response_upper_bound_at_midpoint_only\nray_optical_tolerance_scale=0.5\nray_aurora_shared_boundary=1\nlgarr_atlas_regenerated_each_frame=1\nlgarr_atlas_format=2xRGBA16F\nlgarr_atlas_build_timed=1\nlgarr_gate=heuristic_not_error_bound\nlgarr_footprint=1/render_height\nlgarr_high_reference=256view_16light_1stride_512aurora\nlgarr_quality=matched_origin_aware_and_high_sample\nray_diagnostics=quality_cases_only_rgba16f\nlgarr_memory=atlas_payload_excludes_driver_overhead\n";
        }

        void finishLgarrCase(const PublicationCase& c,int width,int height) {
            const std::size_t n=std::size_t(width)*height;
            std::vector<float> depth(n);
            glGetTextureImage(sceneTarget_.depth(),0,GL_DEPTH_COMPONENT,GL_FLOAT,
                static_cast<GLsizei>(n*sizeof(float)),depth.data());
            // Read only once after timing, never inside the GPU timestamp interval.
            if(c.method>=6 && c.method<=8) {
                const auto reuse=readTextureRgba(postTarget_.color(3),width,height);
                for(int region=0;region<2;++region) {
                    std::uint64_t count=0,ce=0,cr=0,ae=0,ar=0;
                    for(std::size_t i=0;i<n;++i) {
                        if((depth[i]>=0.999999f)!=(region==0))continue;
                        ++count;cr+=reuse[i*4]>0.5f;ar+=reuse[i*4+1]>0.5f;
                        ce+=reuse[i*4+2]>0.5f;ae+=reuse[i*4+3]>0.5f;
                    }
                    lgarrReuse_<<caseId(c)<<','<<c.pairId<<','<<methodId(c)<<','<<(region==0?"sky":"objects")<<','
                        <<count<<','<<ce<<','<<cr<<','<<ae<<','<<ar<<'\n';
                }
                lgarrReuse_.flush();
            }
            if(!c.quality)return;
            if(c.method==2 || c.method==10 || c.method==11 || c.method==12) {
                const auto work=readTextureRgba(postTarget_.color(3),width,height);
                for(int region=0;region<2;++region) {
                    std::uint64_t count=0,lightMarches=0,lightSites=0,auroraCoordinates=0,auroraSteps=0;
                    for(std::size_t i=0;i<n;++i) {
                        if((depth[i]>=0.999999f)!=(region==0))continue;
                        ++count;
                        lightMarches+=std::uint64_t(std::lround(work[i*4]));
                        lightSites+=std::uint64_t(std::lround(work[i*4+1]));
                        auroraCoordinates+=std::uint64_t(std::lround(work[i*4+2]));
                        auroraSteps+=std::uint64_t(std::lround(work[i*4+3]));
                    }
                    rayWork_<<caseId(c)<<','<<c.pairId<<','<<methodId(c)<<','<<(region==0?"sky":"objects")<<','
                        <<count<<','<<lightMarches<<','<<lightSites<<','<<auroraCoordinates<<','<<auroraSteps<<'\n';
                }
                rayWork_.flush();
            }
            auto image=readTextureRgba(postTarget_.color(2),width,height);
            if(c.method==2){lgarrPair_=c.pairId;lgarrExact_=std::move(image);lgarrHigh_.clear();return;}
            if(lgarrPair_!=c.pairId || lgarrExact_.size()!=image.size())throw std::runtime_error("Missing LGARR matched reference");
            const auto compare=[&](const std::vector<float>& ref,const char* reference) {
                for(int region=0;region<3;++region) {
                    double sum=0,sq=0,refSq=0,peak=0,maxAbs=0;std::uint64_t count=0,invalid=0;
                    for(std::size_t i=0;i<n;++i) {
                        if(region!=2 && (depth[i]>=0.999999f)!=(region==0))continue;
                        ++count;
                        for(int k=0;k<3;++k){
                            const double a=image[4*i+k],b=ref[4*i+k];
                            if(!std::isfinite(a)||!std::isfinite(b)){++invalid;continue;}
                            const double delta=std::abs(a-b);sum+=delta;sq+=delta*delta;refSq+=b*b;
                            peak=std::max(peak,std::abs(b));maxAbs=std::max(maxAbs,delta);
                        }
                    }
                    const double channels=double(3*count-invalid),nan=std::numeric_limits<double>::quiet_NaN();
                    const double rmse=channels>0?std::sqrt(sq/channels):nan;
                    const double psnr=channels>0?(sq==0?std::numeric_limits<double>::infinity():20*std::log10(std::max(peak,1e-12)/rmse)):nan;
                    lgarrMetrics_<<caseId(c)<<','<<c.pairId<<','<<methodId(c)<<','<<reference<<','
                        <<(region==0?"sky":region==1?"objects":"full")<<','<<count<<','<<std::setprecision(12)
                        <<(channels>0?sum/channels:nan)<<','<<rmse<<','
                        <<(channels>0?rmse/std::max(std::sqrt(refSq/channels),1e-12):nan)<<','<<maxAbs<<','<<psnr<<','<<invalid<<'\n';
                }
            };
            compare(lgarrExact_,"matched-direct");
            if(c.method==9)lgarrHigh_=std::move(image);
            else {
                if(lgarrHigh_.size()!=image.size())throw std::runtime_error("Missing high-sample reference");
                compare(lgarrHigh_,"high-sample");
            }
            lgarrMetrics_.flush();
        }
