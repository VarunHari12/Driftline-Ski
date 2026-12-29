"""Regenerate the Baker pack (Python 3, requests, numpy, pillow). Map data © OpenStreetMap contributors, ODbL; elevations Mapzen Terrain Tiles / USGS."""
import requests, io, math, json, pathlib, sys
from xml.etree import ElementTree as ET
import numpy as np
from PIL import Image
out=pathlib.Path('assets/baker');out.mkdir(exist_ok=True,parents=True)
def read(url):
 r=requests.get(url,timeout=40,headers={'User-Agent':'Driftline offline pack generator 1.0'});r.raise_for_status();return r.content
root=ET.fromstring(pathlib.Path(sys.argv[1]).read_bytes() if len(sys.argv)>1 else read('https://api.openstreetmap.org/api/0.6/map?bbox=-121.71,48.835,-121.62,48.89'))
pts={n.get('id'):[float(n.get('lat')),float(n.get('lon'))] for n in root.findall('node')}; ways=[]
for n in root.findall('way'):
 t={i.get('k'):i.get('v') for i in n.findall('tag')};lift=t.get('aerialway') in ['chair_lift','rope_tow']
 if not lift and t.get('piste:type')!='downhill':continue
 p=[pts[i.get('ref')] for i in n.findall('nd')];
 if any(abs(a-48.8555)>.0215 or abs(b+121.665)>.032 for a,b in p):continue
 if p[0]==p[-1] or t.get('area')=='yes':continue
 ways.append({'id':int(n.get('id')),'n':t.get('piste:name',t.get('name','')),'k':'l' if lift else 'p','d':t.get('aerialway' if lift else 'piste:difficulty',''),'c':sum(p,[])})
print(len(ways),min(min(w['c'][::2]) for w in ways),max(max(w['c'][::2]) for w in ways),min(min(w['c'][1::2]) for w in ways),max(max(w['c'][1::2]) for w in ways));(out/'ways.json').write_text(json.dumps({'ways':ways},separators=(',',':')))
# Square 4800m centered on the ski area; row 0 is north.
lat,lon=48.8555,-121.665;delta=np.linspace(-2400,2400,321);z=13;size=256*2**z
px=(lon+delta/(111320*math.cos(math.radians(lat)))+180)/360*size-.5
py=(1-np.arcsinh(np.tan(np.radians(lat-delta/111320)))/math.pi)*size/2-.5
x0,y0=int(px.min()//256),int(py.min()//256);xx=range(x0,int((px.max()+1)//256)+1);yy=range(y0,int((py.max()+1)//256)+1);m=np.empty((len(yy)*256,len(xx)*256))
for y in yy:
 for x in xx:
  a=np.array(Image.open(io.BytesIO(read(f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png'))).convert('RGB'),float); j=(y-y0)*256;i=(x-x0)*256;m[j:j+256,i:i+256]=a[:,:,0]*256+a[:,:,1]+a[:,:,2]/256-32768
px-=x0*256;py-=y0*256;v=np.array([np.interp(px,np.arange(len(row)),row) for row in m]);v=np.array([np.interp(py,np.arange(len(col)),col) for col in v.T]).T
print('DEM',v.min(),v.max());assert 400<v.min()<1200 and 1550<v.max()<2600
(out/'terrain.bin').write_bytes(np.round(v*10).astype('<i2').tobytes())
