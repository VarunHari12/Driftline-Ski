// Offline helmet view. Shares the mountain height decoder, textures, pine meshes
// and GL context setup. Only loaded by the POV screen.
const rideVertex=`#version 300 es
precision highp float;
layout(location=0) in vec3 point;
layout(location=1) in vec3 attr;
layout(location=2) in vec4 instance;
uniform vec3 eye,R,U,V,origin;
uniform vec2 focal;
uniform float scale;
uniform highp int pass;
uniform bool shadow;
out vec3 P,A,S;
flat out vec4 O;
void main(){
 P=point;A=attr;S=vec3(0);O=instance;
 if(pass==2){gl_Position=vec4(point.xy,1.,1.);P=V+R*point.x/focal.x+U*point.y/focal.y;return;}
 if(pass==1){float a=instance.x*17.42+instance.z*5.607;float c=cos(a),s=sin(a);P.xz=mat2(c,s,-s,c)*P.xz;P=instance.xyz+P*instance.w;if(A.z<0.)A.z*=.71+.32*point.y;else A*=(.83+.27*fract(a))*(.7+.43*point.y);}
 vec3 L=P-origin;
 vec3 q=vec3(dot(L,vec3(.8,0.,.6)),dot(L,vec3(.36,.8,-.48)),dot(L,vec3(.48,-.6,-.64))*.33)/scale;
 S=.5*q+.5;
 vec3 o=P-eye;float d=dot(o,V);
 gl_Position=shadow?vec4(q,1.):vec4(vec2(dot(o,R),dot(o,U))*focal,d-.36,d);
}`;
const rideFragment=`#version 300 es
precision highp float;
precision highp sampler2DShadow;
in vec3 P,A,S;
flat in vec4 O;
uniform float width,scale;
uniform vec3 eye;
uniform highp int pass;
uniform bool shadow,photo;
uniform sampler2D snow,grain,sprig,surface;
uniform sampler2DShadow depthTex;
out vec4 frag;
const vec3 sun=vec3(-.48,.6,.64);
${solidGLSL}
float grit(vec2 p){return texture(grain,p/256.).r-.5;}
float macro(vec2 p){return textureLod(grain,p/256.,0.).r-.5;}
void main(){
 vec4 leaf=vec4(1.);if(pass==1&&A.z<0.){leaf=texture(sprig,A.xy);if(leaf.a<.39)discard;}
 if(shadow){frag=vec4(1.);return;}
 vec3 o=P-eye; float d=length(o);
 if(pass==2){
  vec3 dir=normalize(P);float y=clamp(dir.y,0.,1.),s=max(0.,dot(dir,sun));
  vec3 sky=mix(vec3(.897,.941,.989),vec3(.077,.373,.661),1.-exp(-y*3.35));
  vec2 h=dir.xz/max(.025,y)*vec2(1.5,4.);
  float veil=smoothstep(.03,.45,macro(h)+.46*macro(3.7*h)+.26*macro(h*9.))*.23*smoothstep(.04,.25,y);
  sky=mix(sky,vec3(1.),veil+.24*pow(s,9.));sky+=vec3(1.,.91,.71)*(.3*pow(s,55.)+.7*pow(s,520.));
  frag=vec4(sky,1.);return;
 }
 if(pass==3){float edge=abs(A.x);float v=smoothstep(0.,1.,A.y);vec3 c=mix(vec3(.035,.72,.79),vec3(.018,.345,.975),v);c=mix(c,vec3(1.,.14,.433),smoothstep(1.,1.68,A.y));frag=vec4(mix(c,vec3(1.),smoothstep(.67,.88,edge)),.86*(1.-smoothstep(32.,78.,d))*smoothstep(1.8,4.,d)*(1.-smoothstep(.9,1.,edge)));return;}
 float sp=max(abs(S.x-.5),abs(S.y-.5));float lit=1.;
 if(sp<.499){float bias=pass==1?.00088:.00118;vec3 q=S-vec3(0.,0.,bias);lit=texture(depthTex,q);if(d<245.){vec3 k=vec3(.00055,.00034,0.);lit=.4*lit+.15*(texture(depthTex,q+k)+texture(depthTex,q-k)+texture(depthTex,q+vec3(-k.y,k.x,0.))+texture(depthTex,q+vec3(k.y,-k.x,0.)));}lit=mix(lit,1.,smoothstep(.44,.499,sp));}
 if(pass==4){frag=vec4(mix(solidColor(P,A,O,eye,1.,lit),vec3(.79,.87,.94),1.-exp(-d*.00042)),1.);return;}
 vec3 col;
 if(pass==1){col=(A.z<0.?leaf.rgb*(-A.z):A)*mix(vec3(.48,.58,.72),vec3(1.04,.95,.89),lit);}
 else{
  vec2 uv=P.xz/width+.5;vec3 image=texture(snow,uv).rgb;
  float cover=photo?(1.-smoothstep(.455,.5,max(abs(uv.x-.5),abs(uv.y-.5)))):0.;
  vec3 n=normalize(A);float slope=n.y;
  vec2 w=mat2(.89,.456,-.456,.89)*P.xz;
  float a=grit(w*.39),b=grit(w*vec2(1.41,3.1)),c=grit(w*vec2(4.,14.)+.88*b);
  float powder=a*.103+b*.134+c*.094;
  float gust=grit(w*vec2(.23,1.23)+a*.64);powder+=gust*.079;
  vec2 snowdrift=vec2(w.x*.67+w.y*.27,w.y*3.68+gust*2.+a*1.3);
  powder+=.069*grit(snowdrift)+.072*grit(snowdrift*vec2(2.2,6.3));
  float light=dot(n,sun);
  float closeUp=1.-smoothstep(16.,100.,d);
  float sparkle=0.;
  if(closeUp>0.){
   float u=grit(w*vec2(17.,61.)+a*2.6),f=grit(w*129.);
   powder+=(u*.082+f*.066)*closeUp;
   sparkle=pow(max(0.,f*2.),14.)*lit*closeUp;
  }
  float s=clamp(.27+.81*light+powder,0.,1.);
  vec3 cold=vec3(.563,.675,.784);vec3 warm=vec3(1.046,1.025,.997);
  vec3 snowpack=mix(cold,warm,s*(.12+.88*lit))*(.971+powder*.29)+sparkle*.24;
  float camRange=smoothstep(34.,820.,d);float base=cover*(.11+.74*camRange);
  snowpack=mix(snowpack,image*(.74+.29*s),base);
  float rock=1.-smoothstep(.61,.79,slope+.32*powder+.05*a-.25*texture(surface,uv).g*(1.-smoothstep(.48,.5,max(abs(uv.x-.5),abs(uv.y-.5)))));
  if(d>320.){
   float k=smoothstep(320.,2650.,d);float ridge=clamp(dot(n,normalize(vec3(-.76,.31,-.62)))*.98+.19+.15*a,0.,1.);
   vec3 alpine=mix(vec3(.39,.492,.61),vec3(1.02,1.012,1.),ridge);
   vec2 q=P.xz*vec2(.034,.026)+P.y*vec2(.008,-.011);
   float big=grit(q*.16),medium=grit(q*.69+big),fine=grit(q*3.7+medium);
   float gully=big*.42+medium*.31+fine*.28;
   float basin=smoothstep(1060.,1620.,P.y+gully*370.);
   float cliffs=1.-smoothstep(.696,.835,n.y+gully*.31);
   alpine=mix(alpine,vec3(.328,.342,.361)*(.7+ridge*.61+gully*.65),cliffs);
   alpine*=mix(vec3(.43,.56,.54),vec3(1.),basin)*(.985+gully*.265);
   if(cover>.5)alpine=mix(alpine,vec3(.46,.59,.61),.2);
   snowpack=mix(snowpack,alpine,k*(1.-cover*.8));
  }
  col=snowpack;
  if(rock>.001){vec2 uvRock=vec2(P.x*.82-P.z*.56,P.y+P.x*.13+P.z*.23);
   float v=grit(uvRock*.64),j=grit(uvRock*vec2(2.3,.77)),f=grit(uvRock*vec2(3.2,16.));
   float band=abs(fract(uvRock.y*.72+v*.8+j*.14+.05*f)-.5);
   float shade=.415+.28*v+.15*j+.17*f-.13*exp(-band*23.)-.09*exp(-abs(j-.13)*28.);
   vec3 stone=mix(vec3(.55,.63,.75),vec3(1.18,1.08,.978),s*lit)*shade;
   col=mix(snowpack,stone,rock);}
 }
 float haze=1.-exp(-d*(.000091+.000064*smoothstep(4300.,12000.,d)));
 frag=vec4(mix(col,vec3(.797,.88,.964),haze),1.);
}`;
// A snow laden branch texture shared by the radial boughs, not a screen-facing sprite.
function needles(){let c=document.createElement('canvas');c.width=384;c.height=256;let pen=c.getContext('2d'),seed=644;
 function random(){seed=(Math.imul(1664525,seed)+1013904223)>>>0;return seed/4294967296}
 function twig(x,y,tx,ty,w,col){pen.strokeStyle=col;pen.lineWidth=w;pen.beginPath();pen.moveTo(x,y);pen.lineTo(tx,ty);pen.stroke()}
 pen.lineCap='round';for(let j=0;j<11;j++){
 let end=260+120*random(),sy=25+48*random(),ey=78+68*random();
 let cols=['#0b271f','#14342b','#214538','#315246','#17362e'];let iced=random()>.61;
 for(let i=0;i<65;i++){let t=i/65,x=end*t,y=mix(sy,ey,t)-25*t*t+sin(t*8+j)*6;let l=(16+95*random())*(1-t*.75),tx=x+l*.41,ty=y+l;
  let shade=cols[Math.floor(random()*cols.length)];twig(x-18,y-6,tx,ty,6,shade);
  for(let k=0;k<14;k++){let u=k/14,a=mix(x,tx,u),b=mix(y,ty,u);twig(a,b,a+5+random()*15,b+(random()-.19)*22,1+2*random(),shade)}
  if(iced&&random()<.72){twig(x-3,y-3,x+10,y+4,7+random()*8,'#7d949d');twig(x-6,y-7,x+7,y,6+random()*6,'#d7e7ed')}
 }}
 for(let i=0;i<60;i++){let x=10+random()*340,y=32+x*.19+random()*38;twig(x-13,y-5,x,y+3,6+random()*7,'#90a4ad');twig(x-13,y-9,x,y-2,3+random()*6,'#e7f1f7')}
 g.activeTexture(g.TEXTURE3);let tex=g.createTexture();g.bindTexture(g.TEXTURE_2D,tex);g.texImage2D(g.TEXTURE_2D,0,g.RGBA,g.RGBA,g.UNSIGNED_BYTE,c);g.texParameteri(g.TEXTURE_2D,g.TEXTURE_WRAP_S,g.CLAMP_TO_EDGE);g.texParameteri(g.TEXTURE_2D,g.TEXTURE_WRAP_T,g.CLAMP_TO_EDGE);g.generateMipmap(g.TEXTURE_2D);g.uniform1i(loc('sprig'),3);g.activeTexture(g.TEXTURE0)}
function spruce(detail,inst){let data=[],seed=86;function rand(){seed=(Math.imul(1664525,seed)+1013904223)>>>0;return seed/4294967296}
 for(let i=0;i<6;i++){let a=i*Math.PI/3,b=a+Math.PI/3;
 for(let [v,h] of [[a,-.15],[b,-.15],[a,.982],[b,-.15],[b,.982],[a,.982]]){let r=(1-h)*.012;data.push(cos(v)*r,h,sin(v)*r,.17,.112,.09)}}
 let n=detail===2?19:12,branches=detail===2?10:7;
 for(let j=0;j<n;j++){let t=j/n,base=.21+.8*t;
 for(let k=0;k<branches;k++){let angle=k*6.283/branches+j*2.4+rand()*.45,c=cos(angle),s=sin(angle),r=(.109+.091*rand())*(1.-t*.84),drop=r*(.15+.61*rand()),rise=base+.045*rand(),shade=.57+rand()*.65,skew=rand()-.5;
 for(let [x,y] of [[0,0],[1,0],[0,1],[0,1],[1,0],[1,1]]){let u=x*r-.009,v=(y-.47)*r*skew;data.push(c*u-s*v,rise-drop*x+(.41-y)*(.035+r*.52),s*u+c*v,x,y,-shade)}
 }}mesh(new Float32Array(data),null,inst)}
let ride,skyMesh,roadMesh,scenery,lightOrigin,lightRadius,track,finishTime,flightContext;
let riderT=0,rideRate=1,running=false,level=false,lineOn=true,turnLook=0,lookTarget=0,quality=1,renderMode='auto',rideWait=null,rideLast=null,lastHint=0,rideIndex=0,frames=0,pacing=17,filmMode=false;
function segment(t){let l=0,r=track.length-1;while(r>l+1){let m=(l+r)>>1;if(track[m][0]<=t)l=m;else r=m}return l}
// Keep camera smoothing, tangents and the line on the same side of every cut.
let breaks=new Set(),bounds=[];
function bound(t){return bounds[segment(t)]}
function atTime(t){let i=segment(t),a=track[i],b=track[i+1],p=track[Math.max(0,i-1)],q=track[Math.min(track.length-1,i+2)],dt=b[0]-a[0],u=clamp((t-a[0])/dt,0,1);
 if(breaks.has(i+1))return a.slice(1,6);
 if(breaks.has(i))p=a;if(breaks.has(i+2))q=b;
 function curve(j){let d=b[j]-a[j];function tangent(v){return v*d<=0?0:2*v*d/(v+d)}let l=p===a?d:tangent((a[j]-p[j])*dt/(a[0]-p[0])),r=q===b?d:tangent((q[j]-b[j])*dt/(q[0]-b[0]));return a[j]+d*u*u*(3-2*u)+u*(1-u)*((1-u)*l-u*r)}
 return [curve(1),curve(2),mix(a[3],b[3],u),mix(a[4],b[4],u),curve(5)]}
function along(t,window){let x=0,z=0;for(let i=-2;i<=2;i++){let p=atTime(clamp(t+i*.105,window[0],window[1])),w=[1,4,6,4,1][i+2];x+=p[0]*w;z+=p[1]*w}return [x/16,z/16]}
function heading(t,window){let a=0;for(let i=-3;i<=3;i++)a+=atTime(clamp(t+i*.21,window[0],window[1]))[4]*[1,6,15,20,15,6,1][i+3];return a/64}
function rider(t,look){let wdw=bound(t),[x,z]=along(t,wdw),[,,speed,alt]=atTime(t),yaw=heading(t+.14,wdw),bank=level?0:clamp((heading(t+.45,wdw)-heading(t-.45,wdw))*speed*.023,-.107,.107),y=height(x,z),tilt=0,hy=0;
 for(let j=-3;j<=3;j++){let u=t+j*.115,w=[1,6,15,20,15,6,1][j+3]/64,[a,b]=along(u,wdw),h=height(a,b),az=heading(u+.16,wdw),dx=cos(az),dz=sin(az);
 hy+=h*w;let reach=clamp(4+speed*.31,5,11),slope=(height(a+reach*dx,b+reach*dz)-height(a-2*dx,b-2*dz))/(reach+2);let [lx,lz]=along(u-.32,wdw),[rx,rz]=along(u+.38,wdw),run=dist(lx-rx,lz-rz);if(run>2.4)slope=mix(slope,(height(rx,rz)-height(lx,lz))/run,.56);tilt+=w*(Math.atan(slope)-.045)}
 let air=0;for(let [at,len] of ride.air){let u=(t-at)/len;if(u>0&&u<1)air=sin(u*Math.PI)**2*Math.min(1.5,1.22625*len*len)}
 hy=Math.max(y+1.43,hy+1.72)+air;let a=yaw+look,p=clamp(tilt,-1.17,.18),c=cos(a),s=sin(a),cp=cos(p),sp=sin(p),u=[-sp*c,cp,-sp*s],r=[-s,0,c];
 return {x,y:hy,z,V:[c*cp,sp,s*cp],R:r.map((v,i)=>v*cos(bank)-u[i]*sin(bank)),U:u.map((v,i)=>v*cos(bank)+r[i]*sin(bank)),speed,alt,bank,air,p}}
// Fixed route-adaptive tiles. Never resample the terrain or move trees while playing.
// Same mapped lifts and buildings as the mountain map. Nearby ones only.
function buildCables(pts){
 const near=(x,z,m)=>pts.some(p=>dist(p[0]-x,p[1]-z)<m),add=o=>{if(o)objects.push(o)};
 for(const w of D.lifts||[]){let R=rigPlan(w,hardware(w));if(!R||!w.path.some((p,i)=>i%6===0&&near(p[0],p[2],1500)))continue;
  let close=w.path.some((p,i)=>i%3===0&&near(p[0],p[2],420));add(buildHardware(R,coveredEnds(w)));add(buildRope(R,true));if(close)add(buildCarriers(R,(x,z)=>near(x,z,420)))}
 buildVillage((D.builds||[]).filter(q=>near((q.x0+q.x1)/2,(q.z0+q.z1)/2,1400)),add)
}

function buildLand(){for(let o of objects){g.deleteVertexArray(o.vao);for(let b of o.buffers)g.deleteBuffer(b)}objects=[];let pts=[],minX=Infinity,minZ=Infinity,maxX=-Infinity,maxZ=-Infinity,road=[],faces=[],prev;
 let corridor=new Set(),key=(x,z)=>Math.floor(x/4)*100000+Math.floor(z/4);
 function station(t,cut=false){let range=bound(t),[x,z,v]=atTime(t),[a,b]=atTime(Math.max(range[0],t-.15)),[c,d]=atTime(Math.min(range[1],t+.15)),s=Math.atan2(d-b,c-a),j=road.length/6;
  if(!prev||dist(x-prev[0],z-prev[1])>7){prev=[x,z];pts.push(prev)}corridor.add(key(x,z));
  minX=Math.min(minX,x);minZ=Math.min(minZ,z);maxX=Math.max(maxX,x);maxZ=Math.max(maxZ,z);
  for(let k of [-1,1]){let u=x-k*.135*sin(s),w=z+k*.135*cos(s);road.push(u,height(u,w)+.092,w,k,v/12,t)}if(j&&!cut)faces.push(j-2,j-1,j,j,j-1,j+1)}
 for(let i=1;i<track.length;i++){let a=track[i-1],b=track[i],n=clamp(Math.ceil(dist(a[1]-b[1],a[2]-b[2])/.6),1,320);if(breaks.has(i))n=1;for(let j=0;j<n;j++)station(mix(a[0],b[0],j/n),j===0&&breaks.has(i-1))}station(finishTime);
 let x=(minX+maxX)/2,z=(minZ+maxZ)/2;lightOrigin=[x,height(x,z),z];lightRadius=Math.max(200,dist(maxX-minX,maxZ-minZ)*.61+95);
 const minStep=pts.length>1200?4:pts.length>510?2:1;
 let tiles=[];function subdivide(x,z,size){let r=size/2,step=size/32,ox=x+r,oz=z+r;if(Math.max(abs(ox),abs(oz))-r>=(far?19200:W/2))return;
 let d=Infinity;for(let p of pts){let u=Math.max(0,abs(p[0]-ox)-r),v=Math.max(0,abs(p[1]-oz)-r);d=Math.min(d,u*u+v*v);if(!d)break}
 let detail=wall&&patches.some(([a,b])=>Math.max(abs(a-ox),abs(b-oz))<r+99)&&pts.length<1100;
 if(step>(detail?.5:minStep)&&(d<(step*17)**2||step>128)){subdivide(x,z,r);subdivide(x+r,z,r);subdivide(x,z+r,r);subdivide(x+r,z+r,r);return}
 tiles.push({x,z,size,step})}
 let half=far?32768:2**Math.ceil(Math.log2(W/2));for(let j of [-half,0])for(let i of [-half,0])subdivide(i,j,half);
 // Match the heights at tile boundaries even where two LODs meet.
 function spacing(x,z,s){let tile=tiles.find(q=>x>=q.x&&z>=q.z&&x<q.x+q.size&&z<q.z+q.size);return tile?Math.max(tile.step,s):s}
 let index=new Uint32Array(32*32*6),k=0;for(let j=0;j<32;j++)for(let i=0;i<32;i++){let l=j*33+i;index.set([l,l+33,l+1,l+1,l+33,l+34],k);k+=6}
 for(let {x,z,step:s,size} of tiles){let r=size*.5,ox=x+r,oz=z+r,arr=new Float32Array(33*33*6),lo=Infinity,hi=-Infinity;
 let left=spacing(x-.25,oz,s),right=spacing(x+size+.25,oz,s),top=spacing(ox,z-.25,s),bottom=spacing(ox,z+size+.25,s);
 for(let j=0;j<=32;j++)for(let i=0;i<=32;i++){let u=x+i*s,v=z+j*s,h=height(u,v),a=i===0?left:i===32?right:s,b=j===0?top:j===32?bottom:s;
 if(a>s&&v%a){let t=Math.floor(v/a)*a;h=mix(height(u,t),height(u,t+a),(v-t)/a)}if(b>s&&u%b){let t=Math.floor(u/b)*b;h=mix(height(t,v),height(t+b,v),(u-t)/b)}
 let e=Math.max(s*.88,wall&&patches.some(([a,b])=>abs(a-u)<96&&abs(b-v)<96)?1:fineZone(u,v)?1.65:Math.min(9,W/N*.76)),w=height(u-e,v),east=height(u+e,v),n=height(u,v-e),south=height(u,v+e),l=(j*33+i)*6;
 arr[l]=u;arr[l+1]=h;arr[l+2]=v;arr[l+3]=(w-east)/(2*e);arr[l+4]=1;arr[l+5]=(n-south)/(2*e);lo=Math.min(h,lo);hi=Math.max(h,hi)}
 mesh(arr,index);Object.assign(objects[objects.length-1],{cx:ox,cy:(hi+lo)*.5,cz:oz,r:dist(r,r,(hi-lo)/2)})}
 let batches=new Map();for(let tree of firs){let [x,y,z,h]=tree;if(x<minX-1730||x>maxX+1730||z<minZ-1730||z>maxZ+1730)continue;
 let d=Infinity;for(let p of pts){let u=x-p[0],v=z-p[1];d=Math.min(d,u*u+v*v);if(d<12)break}if(d>1730**2||d<7)continue;
 if(d<68&&corridor.has(key(x,z)))continue;
 let level=d<52**2?2:d<165**2?1:0;if(!level&&d>460**2&&((x*123)|0)%2)continue;
 let size=[500,150,48][level],id=[level,Math.floor(x/size),Math.floor(z/size)].join();if(!batches.has(id))batches.set(id,{level,pts:[]});batches.get(id).pts.push(...tree)}
 for(let {level,pts} of batches.values()){if(level)spruce(level,pts);else pine(0,pts);let cx=0,cy=0,cz=0,n=pts.length/4;for(let i=0;i<pts.length;i+=4){cx+=pts[i]/n;cy+=(pts[i+1]+8)/n;cz+=pts[i+2]/n}let r=0;for(let i=0;i<pts.length;i+=4)r=Math.max(r,dist(pts[i]-cx,pts[i+1]-cy,pts[i+2]-cz)+21);Object.assign(objects[objects.length-1],{cx,cy,cz,r})}
 buildCables(pts);scenery=objects.slice();mesh(new Float32Array(road),new Uint32Array(faces));roadMesh=objects[objects.length-1];mesh(new Float32Array([-1,-1,0,0,0,0,3,-1,0,0,0,0,-1,3,0,0,0,0]));skyMesh=objects[objects.length-1];
 shadows()}
// Coarser interior for background tiles only. Both densities keep all edge
// vertices so that mixed tiles share a seam. Shared indices, no mesh uploads.
let fastBuffer,fastCount;
function fastIndices(){let ix=[];const id=(x,z)=>x+33*z;
 for(let j=0;j<32;j+=4)for(let i=0;i<32;i+=4){let mid=id(i+2,j+2);
 if(i>0&&j>0&&i<28&&j<28){let a=id(i,j);ix.push(a,a+132,a+4,a+4,a+132,a+136);continue}
 function edge(x,z,dx,dz,outer){let len=outer?1:4;for(let k=0;k<4;k+=len)ix.push(mid,id(x+k*dx,z+k*dz),id(x+(k+len)*dx,z+(k+len)*dz))}
 edge(i,j,0,1,i===0);edge(i,j+4,1,0,j===28);edge(i+4,j+4,0,-1,i===28);edge(i+4,j,-1,0,j===0)}
 fastBuffer=g.createBuffer();fastCount=ix.length;g.bindVertexArray(null);g.bindBuffer(g.ELEMENT_ARRAY_BUFFER,fastBuffer);g.bufferData(g.ELEMENT_ARRAY_BUFFER,new Uint16Array(ix),g.STATIC_DRAW);g.bindBuffer(g.ELEMENT_ARRAY_BUFFER,null)}
function renderObj(o,k,coarse=false){g.uniform1i(loc('pass'),k);g.bindVertexArray(o.vao);if(coarse){g.bindBuffer(g.ELEMENT_ARRAY_BUFFER,fastBuffer);g.drawElements(g.TRIANGLES,fastCount,g.UNSIGNED_SHORT,0);g.bindBuffer(g.ELEMENT_ARRAY_BUFFER,o.buffers[1])}else if(k===2)g.drawArrays(g.TRIANGLES,0,3);else if(o.trees)g.drawArraysInstanced(g.TRIANGLES,0,o.count,o.trees);else g.drawElements(g.TRIANGLES,o.count,g.UNSIGNED_INT,0)}
function shadows(){g.uniform1i(loc('shadow'),1);g.uniform3fv(loc('origin'),lightOrigin);g.uniform1f(loc('scale'),lightRadius);g.activeTexture(g.TEXTURE2);g.bindTexture(g.TEXTURE_2D,null);g.bindFramebuffer(g.FRAMEBUFFER,shadeFB);g.viewport(0,0,1536,1536);g.clear(g.DEPTH_BUFFER_BIT);
 for(let o of scenery)if(dist(o.cx-lightOrigin[0],o.cz-lightOrigin[2])-o.r<lightRadius*2)renderObj(o,o.steel?4:o.trees?1:0);
 g.bindVertexArray(null);g.uniform1i(loc('shadow'),0);g.bindFramebuffer(g.FRAMEBUFFER,null);g.bindTexture(g.TEXTURE_2D,shadeTex);g.activeTexture(g.TEXTURE0)}
function rideSize(film){filmMode=film;B=film?720:innerWidth;H=film?1280:innerHeight;let max=Math.max(B,H),r=film?1:Math.min(devicePixelRatio,(renderMode==='fine'||!running?1760:renderMode==='eco'?780:renderMode==='fast'?850:1340*quality)/max),w=round(B*r),h=round(H*r);
 let canvas=g.canvas;if(canvas.width!==w||canvas.height!==h){canvas.width=w;canvas.height=h}
 const ratio=film?1:Math.min(renderMode==='eco'&&running?1.15:2,devicePixelRatio);if(ctx.canvas.width!==round(B*ratio)||ctx.canvas.height!==round(H*ratio)){ctx.canvas.width=round(B*ratio);ctx.canvas.height=round(H*ratio)}ctx.setTransform(ratio,0,0,ratio,0,0);F=Math.max(H*.63,B*.56);g.viewport(0,0,w,h);g.uniform2f(loc('focal'),2*F/B,2*F/H)}
function drawTips(p,look,t){ctx.clearRect(0,0,B,H);if(abs(look)>1.3)return;let w=Math.min(B,H*.82)/390;ctx.save();ctx.translate(B/2-F*look*.84,H);ctx.scale(w,w);ctx.rotate(p.bank*.43);let v=clamp(p.speed/9,0,1);
 if(ride.deck[3]){drawNose(p,t,w,v);ctx.restore();return}
 for(let sign of [-1,1]){ctx.save();ctx.translate(sign*48+p.bank*60,sin(t*3.2+sign)*1.5*v-6*p.air);ctx.rotate(-sign*.038+p.bank*.62+.004*v*sin(t*3+sign));let L=Math.min(164,H*.22/w)*ride.deck[2];
 ctx.beginPath();ctx.moveTo(-12,32);ctx.lineTo(-10,-L+16);ctx.bezierCurveTo(-10,-L-5,9,-L-5,10,-L+16);ctx.lineTo(12,32);ctx.closePath();ctx.strokeStyle='#172636';ctx.lineWidth=3;ctx.stroke();ctx.clip();ctx.fillStyle=ride.deck[0];ctx.fill();ctx.fillStyle='#0c2137';ctx.fillRect(-13,-L+32,26,L);ctx.fillStyle=ride.deck[1];ctx.fillRect(-13,-L+37,26,L);ctx.fillStyle='#12293f';ctx.beginPath();ctx.moveTo(-11,-L+80);ctx.lineTo(12,-L+53);ctx.lineTo(12,40);ctx.lineTo(-12,40);ctx.fill();ctx.fillStyle='#ebf6ff';ctx.rotate(-.38);ctx.fillRect(-70,-L*.44,124,3);ctx.fillStyle=ride.deck[0];ctx.fillRect(-70,-L*.44+6,124,9);ctx.rotate(.38);let sheen=ctx.createLinearGradient(-12,0,12,0);sheen.addColorStop(0,'#000a');sheen.addColorStop(.14,'#fff4');sheen.addColorStop(.65,'#fff0');sheen.addColorStop(1,'#071933cc');ctx.fillStyle=sheen;ctx.fillRect(-12,-L-4,25,L+25);ctx.restore()}
 ctx.restore()}
// One wide board nose with the leading binding, angled for the rider's stance.
function drawNose(p,t,w,v){let g=ride.deck[3],L=Math.min(178,H*.235/w)*ride.deck[2],a=ride.deck[0],b=ride.deck[1];ctx.save();ctx.translate(g*9+p.bank*58,sin(t*3.2)*1.4*v-6*p.air);ctx.rotate(g*.045+p.bank*.66+.004*v*sin(t*3));
 let shape=()=>{ctx.beginPath();ctx.moveTo(-43,40);ctx.bezierCurveTo(-41,-L*.35,-49,-L*.55,-46,-L+34);ctx.bezierCurveTo(-42,-L-11,42,-L-11,46,-L+34);ctx.bezierCurveTo(49,-L*.55,41,-L*.35,43,40);ctx.closePath()};
 shape();ctx.strokeStyle='#8ea3b4';ctx.lineWidth=4;ctx.stroke();ctx.clip();ctx.fillStyle=a;ctx.fillRect(-60,-L-20,120,L+70);ctx.fillStyle=b;ctx.fillRect(-60,-L-20,120,47);ctx.fillStyle='#102338';ctx.fillRect(-9,-L+27,18,L+30);
 ctx.save();ctx.rotate(-g*.42);ctx.fillStyle='#f2f8ff';ctx.fillRect(-90,-L*.52,180,4);ctx.fillStyle=b;ctx.fillRect(-90,-L*.52+8,180,10);ctx.restore();
 let sheen=ctx.createLinearGradient(-46,0,46,0);sheen.addColorStop(0,'#0008');sheen.addColorStop(.2,'#fff5');sheen.addColorStop(.6,'#fff0');sheen.addColorStop(1,'#071933bb');ctx.fillStyle=sheen;ctx.fillRect(-60,-L-20,120,L+70);
 let up=ctx.createLinearGradient(0,-L-8,0,-L+44);up.addColorStop(0,'#fff7');up.addColorStop(1,'#fff0');ctx.fillStyle=up;ctx.fillRect(-60,-L-20,120,70);
 ctx.save();ctx.translate(0,6);ctx.rotate(-g*.27);ctx.fillStyle='#101d2c';ctx.beginPath();if(ctx.roundRect)ctx.roundRect(-39,-17,78,50,9);else ctx.rect(-39,-17,78,50);ctx.fill();ctx.fillStyle=b;ctx.fillRect(g*16-6,-17,12,50);ctx.restore();ctx.restore()}
function drawRide(t,look){let p=rider(t,look);pose=p;g.clear(g.COLOR_BUFFER_BIT|g.DEPTH_BUFFER_BIT);g.uniform3f(loc('eye'),p.x,p.y,p.z);for(let k of ['R','U','V'])g.uniform3fv(loc(k),p[k]);
 let economical=running&&!filmMode&&(renderMode==='eco'||renderMode==='fast'||(renderMode==='auto'&&quality<.9));let fx=B*.5/F,fy=H*.5/F,ax=dist(1,fx),ay=dist(1,fy);
 for(let o of scenery){let x=o.cx-p.x,y=o.cy-p.y,z=o.cz-p.z;let depth=x*p.V[0]+y*p.V[1]+z*p.V[2];if(depth<-o.r||abs(x*p.R[0]+y*p.R[1]+z*p.R[2])>depth*fx+o.r*ax||abs(x*p.U[0]+y*p.U[1]+z*p.U[2])>depth*fy+o.r*ay)continue;renderObj(o,o.steel?4:o.trees?1:0,economical&&!o.trees&&!o.steel&&depth-o.r>185)}
 g.depthFunc(g.LEQUAL);renderObj(skyMesh,2);g.depthFunc(g.LESS);
 if(lineOn){g.enable(g.BLEND);g.blendFuncSeparate(g.SRC_ALPHA,g.ONE_MINUS_SRC_ALPHA,g.ONE,g.ONE_MINUS_SRC_ALPHA);g.depthMask(false);renderObj(roadMesh,3);g.depthMask(true);g.disable(g.BLEND)}
 g.bindVertexArray(null);drawTips(p,look,t);frames++;return p}
function rideWake(){if(rideWait===null&&!filmMode)rideWait=requestAnimationFrame(rideStep)}
function rideStep(ms){rideWait=null;if(filmMode||document.hidden)return;if(running&&rideLast!==null&&ms-rideLast<(renderMode==='eco'?31:15)){rideWake();return}let dt=rideLast===null?0:Math.max(0,ms-rideLast);rideLast=ms;
 if(running){riderT=Math.min(finishTime,riderT+dt*rideRate*.001);if(riderT>=finishTime)running=false;
 if(dt&&renderMode==='auto'){pacing=pacing*.92+.08*Math.min(dt,100);if(frames%24===0){let q=quality;if(pacing>24)quality=Math.max(.61,quality-.14);else if(pacing<18)quality=Math.min(1,quality+.06);if(q!==quality)rideSize(false)}}}
 turnLook=mix(turnLook,lookTarget,1-Math.exp(-clamp(dt,8,80)/78));if(abs(turnLook-lookTarget)<.001)turnLook=lookTarget;
 let eye=drawRide(riderT,turnLook);if(!painted){painted=true;$('loading').hidden=true;send('ready')}
 if(!running||ms-lastHint>(renderMode==='eco'?248:145)){send('tick:'+rideIndex+':'+riderT+':'+Number(running));lastHint=ms}
 if(window.rideHud)window.rideHud(eye,riderT,running);if(running||turnLook!==lookTarget)rideWake();else rideLast=null}
function rideControl(state){let size=filmMode||running!==state.play||renderMode!==state.mode;if(!running||!state.play||rideRate!==state.rate)rideLast=null;
 if(state.t!==undefined)riderT=clamp(state.t,0,finishTime);running=state.play;level=state.stable;lineOn=state.trail;rideRate=state.rate;lookTarget=state.look;renderMode=state.mode;rideIndex=state.id;if(size)rideSize(false);rideWake()}
function rideLoad(next){running=false;rideLast=null;quality=1;ride=next;track=next.fix;finishTime=track[track.length-1][0];turnLook=lookTarget=0;
 breaks=new Set(next.cuts||[]);bounds=[];let first=0;
 for(let end of [...breaks,track.length]){let range=[track[first][0],track[end-1][0]];for(let i=first;i<end;i++)bounds.push(range);first=end}
 for(let j=1;j<track.length;j++){if(breaks.has(j))continue;let last=track[j-1][5],a=track[j][5]-last;track[j][5]=last+Math.atan2(sin(a),cos(a))}
 buildLand();rideSize(false);rideControl(ride.state||{t:ride.t||0,play:false,stable:false,trail:true,rate:1,look:0,mode:'auto',id:0})}
function rideBoot(){for(let el of document.body.children)if(!['stage','loading'].includes(el.id)&&!el.hasAttribute('data-preview'))el.hidden=true;
 startGPU();g.activeTexture(g.TEXTURE1);g.generateMipmap(g.TEXTURE_2D);g.texParameteri(g.TEXTURE_2D,g.TEXTURE_MIN_FILTER,g.LINEAR_MIPMAP_LINEAR);g.activeTexture(g.TEXTURE0);
 fastIndices();needles();grove();rideLoad(D.ride);D.ride=true;window.addEventListener('resize',()=>{if(!filmMode){rideSize(false);rideWake()}});document.addEventListener('visibilitychange',()=>{if(document.hidden){running=false;rideLast=null}else rideWake()})}
// Readback is reserved for a paused, explicit share. No pixels cross the
// WebView bridge during playback. One portrait frame at a time for the encoder.
function rideShot(t,png){if(!filmMode){running=false;rideSize(true);flightContext=document.createElement('canvas');flightContext.width=B;flightContext.height=H}
 drawRide(t,0);let c=flightContext.getContext('2d');c.drawImage(g.canvas,0,0);c.drawImage(ctx.canvas,0,0);return flightContext.toDataURL(png?'image/png':'image/jpeg',.949).split(',')[1]}
