import os,ctypes as C,pathlib
os.environ['EGL_PLATFORM']='surfaceless';os.environ['MESA_GL_VERSION_OVERRIDE']='4.6';os.environ['MESA_GLSL_VERSION_OVERRIDE']='460'
e=C.CDLL('libEGL.so.1'); g=C.CDLL('libGL.so.1'); I=C.c_int; P=C.c_void_p; U=C.c_uint

def sig(lib,n,rest,args):
 f=getattr(lib,n); f.restype=rest;f.argtypes=args;return f
get=sig(e,'eglGetDisplay',P,[P]); init=sig(e,'eglInitialize',I,[P,C.POINTER(I),C.POINTER(I)]); bind=sig(e,'eglBindAPI',I,[U]); choose=sig(e,'eglChooseConfig',I,[P,C.POINTER(I),C.POINTER(P),I,C.POINTER(I)]); create=sig(e,'eglCreateContext',P,[P,P,P,C.POINTER(I)]); current=sig(e,'eglMakeCurrent',I,[P,P,P,P]);
d=get(None);a=I();b=I();assert init(d,C.byref(a),C.byref(b));assert bind(0x30A2);cfg=P();num=I();assert choose(d,(I*5)(0x3040,8,0x3033,1,0x3038),C.byref(cfg),1,C.byref(num)) and num.value
ctx=create(d,cfg,None,(I*7)(0x3098,4,0x30FB,6,0x30FD,1,0x3038));assert ctx;assert current(d,None,None,ctx)
print(sig(g,'glGetString',C.c_char_p,[U])(0x1F02).decode(),sig(g,'glGetString',C.c_char_p,[U])(0x1F01).decode())
cs=sig(g,'glCreateShader',U,[U]);ss=sig(g,'glShaderSource',None,[U,I,C.POINTER(C.c_char_p),C.POINTER(I)]);co=sig(g,'glCompileShader',None,[U]);iv=sig(g,'glGetShaderiv',None,[U,U,C.POINTER(I)]);log=sig(g,'glGetShaderInfoLog',None,[U,I,C.POINTER(I),C.c_char_p]);cp=sig(g,'glCreateProgram',U,[]);attach=sig(g,'glAttachShader',None,[U,U]);link=sig(g,'glLinkProgram',None,[U]);pi=sig(g,'glGetProgramiv',None,[U,U,C.POINTER(I)]);pl=sig(g,'glGetProgramInfoLog',None,[U,I,C.POINTER(I),C.c_char_p]);
def compile(src,kind):
 s=cs(kind);raw=C.c_char_p(src.encode());ss(s,1,C.byref(raw),None);co(s);ok=I();iv(s,0x8B81,C.byref(ok));buf=C.create_string_buffer(8192);log(s,8192,None,buf);assert ok.value,buf.value.decode();return s

root=pathlib.Path(__file__).resolve().parents[1]/'shaders'
def expand(p):
 return '\n'.join(expand(p.parent/line.split('"')[1]) if line.startswith('#include "') else line for line in p.read_text().splitlines())
vs=compile((root/'fullscreen.vert').read_text(),0x8B31)
src=expand(root/'sky.frag');programs=[]
for gallery in (False,True):
 frag=compile(src.replace('#version 460 core','#version 460 core\n#define SKY_GALLERY 1') if gallery else src,0x8B30)
 pr=cp();attach(pr,vs);attach(pr,frag);link(pr);ok=I();pi(pr,0x8B82,C.byref(ok));buf=C.create_string_buffer(8192);pl(pr,8192,None,buf);assert ok.value,buf.value.decode();programs.append(pr)
print('Studio and gallery shaders compiled and linked.')
# Actual shader execution with deterministic, generated noise and both sky/object pixels.
import numpy as np
F=C.c_float
fn=lambda n,r,a:sig(g,n,r,a)
gen=fn('glGenTextures',None,[I,C.POINTER(U)]); bindtex=fn('glBindTexture',None,[U,U]); active=fn('glActiveTexture',None,[U]); param=fn('glTexParameteri',None,[U,U,I]); image2=fn('glTexImage2D',None,[U,I,I,I,I,I,U,U,P]); image3=fn('glTexImage3D',None,[U,I,I,I,I,I,I,U,U,P]);
genfb=fn('glGenFramebuffers',None,[I,C.POINTER(U)]); bindfb=fn('glBindFramebuffer',None,[U,U]); attachtex=fn('glFramebufferTexture2D',None,[U,U,U,U,I]); check=fn('glCheckFramebufferStatus',U,[U]); buffers=fn('glDrawBuffers',None,[I,C.POINTER(U)]); readbuffer=fn('glReadBuffer',None,[U]);
use=fn('glUseProgram',None,[U]); ul=fn('glGetUniformLocation',I,[U,C.c_char_p]); uniform1i=fn('glUniform1i',None,[I,I]); uniform1f=fn('glUniform1f',None,[I,F]); uniform2f=fn('glUniform2f',None,[I,F,F]); uniform3f=fn('glUniform3f',None,[I,F,F,F]); uniform4f=fn('glUniform4f',None,[I,F,F,F,F]); uniform4i=fn('glUniform4i',None,[I,I,I,I,I]); matrix=fn('glUniformMatrix4fv',None,[I,I,C.c_ubyte,P]); viewport=fn('glViewport',None,[I,I,I,I]); draw=fn('glDrawArrays',None,[U,I,I]); read=fn('glReadPixels',None,[I,I,I,I,U,U,P]); error=fn('glGetError',U,[])
genvao=fn('glGenVertexArrays',None,[I,C.POINTER(U)]); bindvao=fn('glBindVertexArray',None,[U]); vao=U();genvao(1,C.byref(vao));bindvao(vao)
texs=(U*14)();gen(14,texs)
def texture2(slot,w,h,data=None,internal=0x8814,fmt=0x1908):
 active(0x84C0+slot%8);bindtex(0x0DE1,texs[slot]);param(0x0DE1,0x2801,0x2600);param(0x0DE1,0x2800,0x2600);param(0x0DE1,0x2802,0x812F);param(0x0DE1,0x2803,0x812F)
 image2(0x0DE1,0,internal,w,h,0,fmt,0x1406,None if data is None else data.ctypes.data)
def bindslot(slot,tex,target=0x0DE1):
 active(0x84C0+slot);bindtex(target,texs[tex] if tex is not None else 0)
def framebuffer(indices):
 f=U();genfb(1,C.byref(f));bindfb(0x8D40,f)
 for i,t in enumerate(indices):attachtex(0x8D40,0x8CE0+i,0x0DE1,texs[t],0)
 buffers(len(indices),(U*len(indices))(*(0x8CE0+i for i in range(len(indices)))))
 assert check(0x8D40)==0x8CD5
 return f
w,h=96,54;aw,ah=128,64
base=np.full((h,w,4),.15,np.float32);base[:,:,3]=1
normal=np.tile(np.array([.5,1,.5,.1],np.float32),(h,w,1));depth=np.ones((h,w),np.float32);depth[:h//2]=.4
texture2(0,w,h,base);texture2(1,w,h,normal);texture2(2,w,h,depth,0x822E,0x1903);texture2(3,w,h,base)
# Smooth spatial noise texture, independent of production noise generation.
z,y,x=np.mgrid[:32,:32,:32]/32; noise=np.stack([.75+.22*np.sin(2*np.pi*x)*np.cos(2*np.pi*z),.5+.4*np.cos(2*np.pi*y)],axis=-1).astype('f')
for slot in (4,5):
 active(0x84C0+slot);bindtex(0x806F,texs[slot]);param(0x806F,0x2801,0x2601);param(0x806F,0x2800,0x2601)
 for axis in (0x2802,0x2803,0x8072):param(0x806F,axis,0x2901)
 image3(0x806F,0,0x8230,32,32,32,0,0x8227,0x1406,noise.ctypes.data)
for i in (6,7):texture2(i,aw,ah,internal=0x881A)
for i in (8,9,10,11):texture2(i,w,h)
atlas=framebuffer([6,7]);post=framebuffer([8,9,10,11]);pr=programs[0];use(pr)
def setu(name,val):
 loc=ul(pr,name.encode());
 if isinstance(val,int):uniform1i(loc,val)
 elif isinstance(val,float):uniform1f(loc,val)
 else: {2:uniform2f,3:uniform3f,4:uniform4f}[len(val)](loc,*val)
for i,name in enumerate(['uSceneColor','uNormalRoughness','uDepth','uWorldPosition','uCloudShape','uCloudDetail','uCloudAtlas','uAuroraAtlas']):setu(name,i)
for i in range(4):bindslot(i,i)
for i in (4,5):bindslot(i,i,0x806F)
mat=np.eye(4,dtype='f');matrix(ul(pr,b'uInvViewProjection'),1,0,mat.ctypes.data)
for name,val in dict(uEye=(0,.2,-1),uSkyCenter=(0,0,0),uSkyRadius=30.,uFieldScaleRadius=30.,uSunElevation=.58,uCloudCoverage=.52,uCloudScale=1.,uCloudDensity=1.,uStarIntensity=1.,uAuroraIntensity=1.,uLocalInfluence=1.,uTime=12.,uObjectReflections=1,uVolumeField=(1.25,.5,2,.28),uVolumeShape=(.25,.02,1.3,.8),uVolumeOptics=(.65,.35,.8,2.07),uVolumeMotion=(12,4,.8,.2),uVolumeSampling=(.12,.15),uAtmosphere=(2.5,1,.3,.3),uAtmosphereNorm=(1,1,1,.035),uAuroraVolume=(1.2,2.4,.035,.08),uVolumeAuroraIntensity=1.15,uCacheFootprint=1/h).items():setu(name,val)
uniform4i(ul(pr,b'uVolumeBudget'),16,2,1,16)
def render(mode,method,tolerance=.15,enabled=True):
 setu('uSkyMode',mode);setu('uMethod',method);setu('uReuseTolerance',float(tolerance));setu('uCacheEnabled',0);setu('uCachePass',0)
 if method in (6,7,8) and enabled:
  bindslot(6,None);bindslot(7,None);bindfb(0x8D40,atlas);viewport(0,0,aw,ah);setu('uCachePass',1);draw(4,0,3)
  bindfb(0x8D40,post);bindslot(6,6);bindslot(7,7);setu('uCachePass',0);setu('uCacheEnabled',1)
 else:bindfb(0x8D40,post)
 viewport(0,0,w,h);draw(4,0,3)
 results=[]
 for i in (2,3):
  readbuffer(0x8CE0+i);arr=np.zeros((h,w,4),np.float32);read(0,0,w,h,0x1908,0x1406,arr.ctypes.data);results.append(arr)
 assert error()==0
 assert all(np.isfinite(a).all() for a in results)
 return results
for mode in (4,5,6):
 reference,_=render(mode,2)
 strict,diag=render(mode,8,0.)
 assert np.max(np.abs(reference-strict))<2e-6, (mode,np.max(np.abs(reference-strict)))
 assert not np.any(diag[:,:,:2]),mode
 for m in (6,7,8,11,10,12):
  out,diag=render(mode,m,.15)
  assert (diag[:,:,:2]<=diag[:,:,2:]+1e-6).all()
  rmse=np.sqrt(np.mean((out[:,:,:3]-reference[:,:,:3])**2))
  print('mode',mode,'method',m,'RMSE',float(rmse),'cloud/aurora accepted',diag[:,:,:2].sum(axis=(0,1)).tolist(),'eligible',diag[:,:,2:].sum(axis=(0,1)).tolist())
 for m in (10,11,12):
  strict,_=render(mode,m,0.)
  assert np.max(np.abs(reference-strict))<2e-4,(mode,m,np.max(np.abs(reference-strict)))
print('Execution: 3 modes; atlas zero-tolerance matches direct within 2e-6; ray zero-tolerance and shared-boundary within 2e-4 in this fixture.')

# Additional production-budget pilot: execute the actual noise generator at a
# reduced 64^3 resolution, not the production 128^3 allocation. Time draw +
# synchronization separately from readback. CPU software renderer only.
import time, csv, statistics
noise_size=64
compute=compile((root/'cloud_noise.comp').read_text(),0x91B9)
noise_prog=cp();attach(noise_prog,compute);link(noise_prog);ok=I();pi(noise_prog,0x8B82,C.byref(ok));assert ok.value
bind_image=fn('glBindImageTexture',None,[U,U,I,C.c_ubyte,I,U,U]);dispatch=fn('glDispatchCompute',None,[U,U,U]);barrier=fn('glMemoryBarrier',None,[U]);finish=fn('glFinish',None,[])
for i in (4,5):
 bindslot(i,i,0x806F);image3(0x806F,0,0x822B,noise_size,noise_size,noise_size,0,0x8227,0x1401,None)
 bind_image(i-4,texs[i],0,1,0,0x88B9,0x822B)
use(noise_prog);dispatch(noise_size//8,noise_size//8,noise_size//8);barrier(0xffffffff);finish();assert error()==0
use(pr);w,h=192,108
base=np.full((h,w,4),.15,np.float32);base[:,:,3]=1
normal=np.tile(np.array([.5,1,.5,.1],np.float32),(h,w,1));depth=np.ones((h,w),np.float32);depth[:h//2]=.4
for slot,data in [(0,base),(1,normal),(3,base)]:texture2(slot,w,h,data)
texture2(2,w,h,depth,0x822E,0x1903)
for i in (8,9,10,11):texture2(i,w,h)
post=framebuffer([8,9,10,11]);
for i in range(4):bindslot(i,i)
for i in (4,5):bindslot(i,i,0x806F)
mat=np.eye(4,dtype='f');mat[2,2]=-1;matrix(ul(pr,b'uInvViewProjection'),1,0,mat.ctypes.data)
setu('uEye',(0,.2,1));setu('uCacheFootprint',1/h);setu('uVolumeField',(1.25,.42,2,.28));uniform4i(ul(pr,b'uVolumeBudget'),64,6,2,128)
raw=[];summary=[]
for mode in (4,5,6):
 setu('uRayDiagnostics',1);reference,ref_counts=render(mode,2,.10)
 assert np.all(ref_counts[:,:,0]==ref_counts[:,:,1]);assert np.all(ref_counts[:,:,2]==ref_counts[:,:,3]*3)
 # Matched direct and shared-boundary paths should preserve all visible features.
 ablation,ab_counts=render(mode,11,.10)
 assert np.max(np.abs(reference-ablation))<2e-3,(mode,np.max(np.abs(reference-ablation)))
 assert np.all(ab_counts[:,:,0]==ab_counts[:,:,1]);assert np.all(ab_counts[:,:,2]==ab_counts[:,:,3]*2+(ab_counts[:,:,3]>0))
 factorized,fc=render(mode,12,.10)
 assert np.max(np.abs(reference-factorized))<2e-3,(mode,np.max(np.abs(reference-factorized)))
 assert np.all(fc[:,:,0]==fc[:,:,1]);assert np.all(fc[:,:,2]<=fc[:,:,3]*3)
 frmse=float(np.sqrt(np.mean((factorized[:,:,:3]-reference[:,:,:3])**2)))
 fmax=float(np.max(np.abs(factorized[:,:,:3]-reference[:,:,:3])))
 summary.append(dict(mode=mode,method='factorized-ray',tolerance=0.,rmse=frmse,max_abs=fmax,direct_light_marches=float(ref_counts[:,:,0].sum()),method_light_marches=float(fc[:,:,0].sum()),direct_aurora_coordinates=float(ref_counts[:,:,2].sum()),method_aurora_coordinates=float(fc[:,:,2].sum())))
 print('Factorized ray RMSE',mode,frmse,'max',fmax,'coordinates',float(fc[:,:,2].sum()),flush=True)
 for tol in (.05,.10,.20):
  out,counts=render(mode,10,tol)
  assert np.all(counts[:,:,2]<=counts[:,:,3]*3)
  rmse=float(np.sqrt(np.mean((out[:,:,:3]-reference[:,:,:3])**2)));maxerr=float(np.max(np.abs(out[:,:,:3]-reference[:,:,:3])))
  lc=float(ref_counts[:,:,0].sum());la=float(counts[:,:,0].sum());ac=float(ref_counts[:,:,2].sum());aa=float(counts[:,:,2].sum())
  summary.append(dict(mode=mode,method='adaptive-ray',tolerance=tol,rmse=rmse,max_abs=maxerr,direct_light_marches=lc,method_light_marches=la,direct_aurora_coordinates=ac,method_aurora_coordinates=aa))
  print('Ray pilot',summary[-1],flush=True)
 setu('uRayDiagnostics',0);setu('uCachePass',0);setu('uCacheEnabled',0);setu('uSkyMode',mode);setu('uReuseTolerance',.10);bindfb(0x8D40,post);viewport(0,0,w,h)
 for m in (2,11,10,12):
  setu('uMethod',m);draw(4,0,3);finish()
 for rep in range(7):
  for m in ((2,11,10,12) if rep%2==0 else (12,10,11,2)):
   setu('uMethod',m);finish();t=time.perf_counter();draw(4,0,3);finish();raw.append(dict(mode=mode,method=m,repeat=rep,wall_ms=(time.perf_counter()-t)*1000))
 med={m:statistics.median(v['wall_ms'] for v in raw if v['mode']==mode and v['method']==m) for m in (2,11,10,12)}
 print('Software pilot median draw+finish ms:',mode,med,'adaptive speedup',med[2]/med[10],'factorized speedup',med[2]/med[12],flush=True)
output=pathlib.Path(__file__).resolve().parents[1]/'results'/'verification';output.mkdir(parents=True,exist_ok=True)
for name,rows in [('ray_pilot_quality.csv',summary),('ray_pilot_timing.csv',raw)]:
 with (output/name).open('w',newline='') as f:
  writer=csv.DictWriter(f,fieldnames=rows[0].keys());writer.writeheader();writer.writerows(rows)
