"""python test.py PATH_TO_ENGINE_REPO [--baseline]"""
import json,subprocess as sp,sys,tempfile,csv
from pathlib import Path
import numpy as np
import mesa
base=Path(__file__).resolve().parent
D={k:(Path(sys.argv[1])/p).read_text() for k,p in json.loads((base/'paths.json').read_text()).items()}
before='--baseline' in sys.argv
def mapping():
 t=D['1']
 t=t[t.index('enum class TextureColorSpace'):t.index('//---',t.index('enum class TextureColorSpace'))]
 h='\n'.join(line for line in D['h'].splitlines() if not line.startswith('#include "'))
 limited='OhosColorSpaceIsLimitedRgb' if 'OhosColorSpaceIsLimitedRgb' in h else 'OhosColorSpaceIsLimitedHdr'
 assert limited+'(' in D['20'] and limited+'(' in D['gen']
 code='#include <iostream>\n#define FML_OS_OHOS 1\nnamespace impeller {\n'+t+'}\n'+h+'''
int main(){
 using namespace impeller;
 for(int i=0;i<=25;i++){
   auto c=flutter::OhosColorSpaceToTextureColorSpace(i);
   std::cout<<i<<" "<<TextureTransfer(c)<<" "<<TextureUsesDisplayP3(c)
            <<" "<<flutter::'''+limited+'''(i)<<" "<<int(c)<<std::endl;
 }
}'''
 with tempfile.TemporaryDirectory() as td:
  exe=td+'/mapping'
  sp.run(['g++','-std=c++17','-x','c++','-','-o',exe],input=code,text=True,check=True)
  return {a:(b,c,d,e) for a,b,c,d,e in (map(int,l.split()) for l in sp.check_output([exe],text=True).splitlines())}
M=mapping()
def source(k):
 tail=D[k][D[k].index('  if (frag_info.output_mode'):].replace('f16vec4','vec4')
 return '''#version 310 es
precision highp float;
precision highp int;
layout(local_size_x=1) in;
layout(std430,binding=0) buffer Data {vec4 data[];};
struct Info {float alpha; int source_transfer; int source_primaries; int source_limited_10bit;
 int output_mode; float source_color_space; float target_color_space;};
'''+D['cs'].replace('#include <impeller/types.glsl>','')+D['g']+'''
void main(){
 int i=int(gl_GlobalInvocationID.x)*3;
 vec4 sampled=data[i],a=data[i+1],b=data[i+2];
 Info frag_info=Info(a.x,int(a.y),int(a.z),int(a.w),int(b.x),b.y,b.z);
 vec4 frag_color;
'''+tail.rstrip()[:-1]+'data[i]=frag_color; }'
def row(id,rgb,mode=1,alpha=1,opacity=1,bits=8,target=None):
 tr,p,l,cs=M[id]
 dst=(0 if mode==0 else 1) if target is None else target
 src=dst if mode==1 or cs>2 else cs
 return [*(np.broadcast_to(rgb,(3,))*alpha),alpha,opacity,tr,p,(1 if bits==10 else 2)*l,mode,src,dst,0]
# Independent reference from D65 xy primaries, normalized Y=1.
def xyz(xy):
 x,y=np.array(xy).T
 mat=np.array([x/y,np.ones(3),(1-x-y)/y])
 return mat*np.linalg.solve(mat,[.3127/.329,1,.3583/.329])
R=xyz([[.64,.33],[.3,.6],[.15,.06]])
P=xyz([[.68,.32],[.265,.69],[.15,.06]])
B=xyz([[.708,.292],[.17,.797],[.131,.046]])
A=.17883277
b=1-4*A
c=.5-A*np.log(4*A)
def inv(x):
 return np.where(x<=.5,x*x/3,(np.exp((x-c)/A)+b)/12)
W=inv(.75)**1.2
def display(x):
 s=inv(np.array(x))
 return s*(B[1]@s)**.2/W
def hlg(w):
 d=np.maximum(w,0)*W
 s=d*max(1e-30,B[1]@d)**(-1/6)
 return np.where(s<=1/12,np.sqrt(3*s),A*np.log(np.maximum(1e-30,12*s-b))+c)
def lin(s):
 return np.sign(s)*np.where(abs(s)<=.04045,abs(s)/12.92,((abs(s)+.055)/1.055)**2.4)
def enc(s):
 return np.sign(s)*np.where(abs(s)<=.0031308,12.92*abs(s),1.055*abs(s)**(1/2.4)-.055)
def lab(w):
 t=B@w/(B@np.ones(3))
 f=np.where(t>(6/29)**3,np.cbrt(t),t*(29/6)**2/3+4/29)
 return np.array([116*f[1]-16,500*(f[0]-f[1]),200*(f[1]-f[2])])
def pq(n):
 y=(n/10000)**(2610/16384)
 return ((3424/4096+2413/128*y)/(1+2392/128*y))**(2523/32)
cases={}
def add(name,args,w):
 cases[name]=(args,hlg(w))
for id,mat in [(23,P),(24,R),(25,B)]:
 for x in [0,.018,.18,.5,.75,1,128/255,512/1023,2]:
  add(f'{id}-gray-{x}',row(id,x),np.full(3,x))
 for j,v in enumerate([[1,0,0],[0,1,0],[0,0,1],[.8,.35,.1]]):
  add(f'{id}-color-{j}',row(id,v),np.linalg.solve(B,mat@v))
for id in [13,14,15,16,17,18,19,20,21,22]:
 for bits,lo,hi in [(8,16,235),(10,64,940)]:
  for code in [lo,hi]:
   if id in [20,22] and code==hi: continue
   w=(1/W if id>=19 else 1) if code==hi else 0
   add(f'{id}-{bits}-{code}',row(id,code/(2**bits-1),bits=bits),np.full(3,w))
for id in [9,11,10,12]:
 mat=P if id in [11,12] else B
 for n in [.1,203,1000]:
  x=pq(n) if id in [10,12] else hlg(np.full(3,n/203))[0]
  if x<=1:add(f'{id}-{n}',row(id,x),np.full(3,n/203))
 v=np.array([.7,.5,.3])
 if id in [9,11]:
  s=np.linalg.solve(B,mat@inv(v))
  w=s*(B[1]@s)**.2/W
 else:
  w=np.linalg.solve(B,mat@np.array([1,.5,.1]))
  v=pq(np.array([1,.5,.1])*203)
 add(f'{id}-color',row(id,v),w)
v=np.array([.8,.35,.1])
for id,mat in [(3,P),(4,R)]:
 add(f'{id}-sdr',row(id,v),np.linalg.solve(B,mat@lin(v)))
for x in np.linspace(0,1,257):
 add('ramp'+str(x),row(25,x),np.full(3,x))
testrows=[r for r,ref in cases.values()]
special=[row(3,v,0,.5,.5),row(3,[1,0,0],2),row(15,235/255,0),
 row(23,1,0),row(9,.75,1,.5,.5),row(3,v,1,0),row(4,v,0,.5,.5,target=2),
 row(14,16/255,2),row(25,.5,2),row(3,[1,0,0]),row(9,.9,2),row(9,.9),
 row(23,v,1,.5,.5),row(3,v,1,.5,.5),row(4,.5),row(9,.75,0)]
for k in ['6','7','8']:
 result=mesa.run(source(k),testrows+special).astype(float)
 if k=='6': first=result
 else: np.testing.assert_allclose(result,first,atol=1e-6)
s=result[len(cases):]
back=mesa.run(source('6'),[row(4,s[i,:3].astype('f2').astype(float)) for i in (1,8,10)])
def pr(name,v): print(name,np.round(v,7))
errs=[]
with open(('baseline' if before else 'patched')+'.csv','w') as f:
 out=csv.writer(f)
 out.writerow(['case','actualR','actualG','actualB','refR','refG','refB','Y203','refY203','DE76','maxSignalError'])
 for (name,(_,ref)),got in zip(cases.items(),result):
  u=display(got[:3]); w=display(ref)
  e=max(abs(got[:3]-ref));errs.append((e,name))
  data=[*got[:3],*ref,203*(B[1]@u),203*(B[1]@w),np.linalg.norm(lab(u)-lab(w)),e]
  out.writerow([name,*data])
  if name in ['25-gray-0.5','23-color-3','25-color-0','25-color-3','15-8-235','15-8-16','3-sdr']:pr(name,data)
print(len(cases),'HLG cases, worst',sorted(errs,reverse=True)[:5])
pr('SDR P3 premul',s[0]);pr('expected',np.clip(enc(np.linalg.solve(R,P@lin(v))),0,1)*.25)
pr('P3 red F16 input',s[1]);pr('F16 re-read',back);pr('direct',s[[9,8,11]])
pr('SDR limited white',s[2]);pr('HLG quarter',s[4])
if before:
 assert abs(result[list(cases).index('25-gray-0.5'),0]-.469)<.002 and s[1,1]==0 and s[2,0]<.93
else:
 assert all(M[i][2]==(13<=i<=22) for i in M)
 assert max(errs)[0]<.0004
 close=lambda x,y:np.testing.assert_allclose(x,y,atol=.0004)
 close(s[0,:3],np.clip(enc(np.linalg.solve(R,P@lin(v))),0,1)*.25)
 close(s[6,:3],enc(np.linalg.solve(P,R@lin(v)))*.25)
 close(s[1,:3],enc(np.linalg.solve(R,P[:,0])))
 close(s[2:4],1);close(s[4],[.1875]*3+[.25]);close(s[5],0);close(s[7,:3],0)
 close(s[8,:3],enc(np.array(.5)))
 close(s[12,:3],hlg(np.linalg.solve(B,P@v))*.25)
 close(s[13,:3],hlg(np.linalg.solve(B,P@lin(v)))*.25)
 close(s[14,:3],hlg(lin(np.full(3,.5))))
 close(s[15,:3],enc(np.array(.75)))
 close(back[1,:3],hlg(np.full(3,.5)));close(back[2],s[11])
 assert np.max(abs(back[0]-s[9]))<.01
print('PASS', 'baseline reproduction' if before else 'regression')
bounds=mesa.run(source('6'),[row(i,[.75,0,0],0,.5,.5) for i in [11,10]]+[row(3,[1,0,0],0,.5,.5)])
pr('bounded SDR premul',bounds)
if before: assert bounds[1,0]>.5 and bounds[2,0]>.25
else:
 assert np.all(bounds>=0) and np.all(bounds[:,:3]<=bounds[:,3:])
 close(bounds[1:],[ [.25,0,0,.25] ]*2)
# Quantized RGB, including 2-bit alpha, with binary16 sampler and output rounding.
qrows=[]; qrefs=[]; labels=[]
for id in [3,4,9,10,11,12,14,15,19,20,21,22,23,24,25]:
 for bits in [8,10]:
  top=2**bits-1
  lo,span=((16,219) if bits==8 else (64,876)) if 13<=id<=22 else (0,top)
  for t in [0,.18,.5,.75,1]:
   raw=round(lo+t*span)
   u=(raw-lo)/span
   if id in (10,12,20,22):
    p=u**(32/2523)
    Y=10000*(max(p-3424/4096,0)/(2413/128-2392/128*p))**(16384/2610)/203
   elif id in (9,11,19,21):Y=inv(u)**1.2/W
   elif id>=23:Y=u
   else:Y=lin(np.array(u))
   qrefs.append(hlg(np.full(3,Y))[0])
   qrows.append(row(id,float(np.float16(raw/top)),bits=bits))
   labels.append([id,bits,raw])
qgot=mesa.run(source('6'),qrows)[:,0].astype('f2').astype(float)
quant=lambda x:np.rint(np.clip(x,0,1)*1023).astype(int)
diff=abs(quant(qgot)-quant(qrefs))
with open(('base' if before else 'fixed')+'-unorm.csv','w') as f:
 out=csv.writer(f)
 out.writerow(['id','bits','code','actual10','ref10','absError10'])
 out.writerows(np.column_stack((labels,quant(qgot),quant(qrefs),diff)))
print('150 half-rounded cases max code delta',diff.max(),labels[diff.argmax()])
if not before: assert diff.max()<=2
for a2 in [0,1,2,3]:
 a=a2/3
 rgba=row(9,.75,1,a,.5,bits=10)
 rgba[:3]=[round(a*.75*1023)/1023]*3
 rgba[:4]=np.float16(rgba[:4])
 pixel=mesa.run(source('6'),[rgba])[0]
 np.testing.assert_allclose(pixel,[.375*a]*3+[.5*a],atol=.0006)
print('PASS quantization and A2')
for i,j in [(0,9),(2,11)]:
 print('F16 deltaE76',i,np.linalg.norm(lab(display(back[i,:3].astype(float)))-lab(display(s[j,:3]))))
for block in D['enc'].split('switch (')[1:]:
 if not block.startswith(('desc.color_space)', 'texture->GetTextureDescriptor().color_space)')):continue
 for name in ['kLinearP3','kLinearBT2020','kLinearSRGB']:
  assert ('TextureColorSpace::'+name+':' in block.split('}')[0]) == (not before)
print('PASS metadata switch coverage')
