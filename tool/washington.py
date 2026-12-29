"""Rebuild the 10-area atlas using python, requests, rasterio, numpy, Pillow, scipy.
Usage: python tool/washington.py CACHE_DIR [Baker.osm]. See ATLAS.md for licenses."""
from pathlib import Path
import sys, math, json, requests, time, rasterio, numpy as np
from scipy.ndimage import map_coordinates
from PIL import Image
from xml.etree import ElementTree as ET
cache=Path(sys.argv[1]);cache.mkdir(exist_ok=True);out=Path('assets/baker')
# square metres, center, z9 ski-data tile and publisher
areas=[('Mt. Baker',48.8555,-121.665,4800,'','www.mtbaker.us/snow-report/'),('Crystal Mountain',46.932,-121.485,6500,'83_180','www.crystalmountainresort.com/the-mountain/mountain-report-and-webcams'),('Stevens Pass',47.735,-121.088,5200,'83_178','www.stevenspass.com/the-mountain/mountain-conditions/lift-and-terrain-status.aspx'),('Mission Ridge',47.28,-120.41,5400,'84_179','www.missionridge.com/mountain-report/'),('White Pass',46.628,-121.39,5500,'83_180','skiwhitepass.com/the-mountain/hours-and-lifts'),('Alpental',47.442,-121.438,3300,'83_179','www.summitatsnoqualmie.com/alpental/mountain-report'),('Summit at Snoqualmie',47.403,-121.41,5900,'83_179','www.summitatsnoqualmie.com/mountain-report'),('Mt. Spokane',47.928,-117.106,5300,'89_178','www.mtspokane.com/trail-reports/'),('49 Degrees North',48.291,-117.556,5500,'88_177','www.ski49n.com/mountain-info/trail-status'),('Loup Loup',48.395,-119.91,3400,'85_177','skitheloup.org/mountain/conditions-weather/')]
def fetch(name,url):
 p=cache/name
 if not p.exists():
  r=requests.get(url,timeout=90,headers={'User-Agent':'Driftline personal offline map builder'});r.raise_for_status()
  if r.status_code!=200:raise ValueError('Source not ready, wait then retry '+url)
  p.write_bytes(r.content);time.sleep(.3)
 return p

def grid(n):
 delta=np.linspace(-w/2,w/2,n);return lat-delta/111320,lon+delta/scale

def raster(path,n,bands):
 yy,xx=grid(n)
 with rasterio.open(path) as t:
  x=((xx-t.transform.c)/t.transform.a).astype(int);y=((yy-t.transform.f)/t.transform.e).astype(int)
  assert x.min()>=0 and x.max()<t.width and y.min()>=0 and y.max()<t.height
  d=t.read(bands,window=((y.min(),y.max()+1),(x.min(),x.max()+1)))
  return d[:,y[:,None]-y.min(),x[None,:]-x.min()]
meta=[]
for index,(name,lat,lon,w,key,url) in enumerate(areas):
 scale=111320*math.cos(math.radians(lat));tag=f'N{int(lat//3)*3:02}W{-int(lon//3)*3:03}'
 path=fetch(tag+'.tif',f'https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/ESA_WorldCover_10m_2021_v200_{tag}_Map.tif');mask=raster(path,481,[1])[0]==10
 (out/f'forest{index}.bin').write_bytes(np.packbits(mask,bitorder='little').tobytes());
 if index==0:
  root=ET.parse(sys.argv[2] if len(sys.argv)>2 else fetch('baker.osm','https://api.openstreetmap.org/api/0.6/map?bbox=-121.71,48.835,-121.62,48.89'))
  pts={n.get('id'):[float(n.get('lat')),float(n.get('lon'))] for n in root.findall('node')};cliffs=[]
  for way in root.findall('way'):
   if way.find("tag[@k='natural'][@v='cliff']") is None:continue
   nodes=[pts[n.get('ref')] for n in way.findall('nd')];cliffs.append(dict(id=way.get('id'),points=nodes))
  (out/'cliffs.json').write_text(json.dumps(cliffs,separators=(',',':')));heights=np.fromfile(out/'terrain.bin','<i2')/10
  ways=json.loads((out/'ways.json').read_text())['ways']
 else:
  tile=json.loads(fetch('9_'+key,'https://falllineapp.co.uk/api/pistes/9/'+key.replace('_','/')).read_bytes())
  ways=[q for q in tile['ways'] if not q.get('a') and any(abs(a-lat)*111320<w/2 and abs(b-lon)*scale<w/2 for a,b in zip(q['c'][::2],q['c'][1::2]))]
  (out/f'lines{index}.json').write_text(json.dumps({'ways':ways},separators=(',',':')))
  yy,xx=grid(321);x=(xx+180)/360*2**20-.5;y=(1-np.arcsinh(np.tan(np.radians(yy)))/math.pi)*2**19-.5
  a=int(x.min()//256);b=int(y.min()//256);tiles=[]
  for j in range(b,int((y.max()+1)//256)+1):
   row=[]
   for i in range(a,int((x.max()+1)//256)+1):
    f=fetch(f'12_{i}_{j}',f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/12/{i}/{j}.png');s=np.array(Image.open(f).convert('RGB'),float);row.append(s[:,:,0]*256+s[:,:,1]+s[:,:,2]/256-32768)
   tiles.append(np.hstack(row))
  heights=map_coordinates(np.vstack(tiles),np.meshgrid(y-b*256,x-a*256,indexing='ij'),order=1)
  assert 100<heights.min()<heights.max()<4000
  (out/f'height{index}.bin').write_bytes(np.round(heights*10).astype('<i2').tobytes())
 print(name,len(ways),round(mask.mean(),2),int(heights.min()),int(heights.max()),flush=True)
 meta.append(dict(name=name,lat=lat,lon=lon,width=w,report='https://'+url,low=int(np.percentile(heights,20)),high=int(np.percentile(heights,85))))
(out/'atlas.json').write_text(json.dumps(meta,indent=1));lat,lon,w=areas[0][1:4];scale=111320*math.cos(math.radians(lat))
f=fetch('baker_rgb.tif','https://esa-worldcover-s2.s3.eu-central-1.amazonaws.com/rgbnir/2021/N48/ESA_WorldCover_10m_2021_v200_N48W122_S2RGBNIR.tif');rgb=raster(f,481,[3,2,1]).transpose(1,2,0);print(np.percentile(rgb,(2,50,98),axis=(0,1)))
(out/'sentinel.bin').write_bytes((255*np.clip((rgb.astype(float)-80)/2700,0,1)**.64).astype('uint8').tobytes())
