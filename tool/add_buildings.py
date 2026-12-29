#!/usr/bin/env python3
"""Add buildings, lodges, marked lift towers and seat counts for one mountain.

Data © OpenStreetMap contributors, ODbL. One bounded Overpass request, only with
--fetch. The response is cached; the app itself never queries this service.

  python tool/add_buildings.py mountain.json $WORK/built --fetch
  python tool/add_buildings.py mountain.json $WORK/built --apply assets/baker

mountain.json needs key, name, lat, lon and width in metres: the exact same center
and width as the terrain pack. A US state or Canada export filtered with osmium can
replace the request: save it as $WORK/built/osm.json with way/relation geometry.
"""
import argparse,collections,json,math,re,zlib
from pathlib import Path

def box(r):
    h=r['width']/2;a=h/111320;b=h/(111320*math.cos(math.radians(r['lat'])));return f"{r['lat']-a:.5f},{r['lon']-b:.5f},{r['lat']+a:.5f},{r['lon']+b:.5f}"
def query(r):
    b=box(r);n='lodge|chalet|hut|cabin|patrol|yurt|day ?use|warming|restaurant|grill|cafe|café|refuge|base ?camp|ski|outpost|haus|relais|gondola|summit|top of'
    return f'''(way[aerialway]({b});)->.l;way[landuse=winter_sports]({b})->.z;
way.l;out tags geom({b});
(way(around.l:220)[building]({b});rel(around.l:220)[building]({b});way[building][name~"{n}",i]({b});rel[building][name~"{n}",i]({b});way[tourism~"hut|chalet"]({b}););out tags geom({b});
(node(around.l:30)[aerialway]({b});node(around.l:450)[amenity~"^(restaurant|cafe|bar|pub|fast_food|food_court|toilets|first_aid|ski_school|ski_rental|ranger_station|shelter)$"]({b});node(around.l:450)[shop~"ski|sports|rental"]({b});node[tourism~"hut|information"]({b});node(around.l:450)[emergency]({b});node(around.l:450)[building]({b}););out tags geom;'''
RIDE={'chair_lift','gondola','cable_car','mixed_lift','t-bar','j-bar','platter','drag_lift','rope_tow','magic_carpet','funicular'}
num=lambda s:float(m[0]) if (m:=re.match(r'\s*[\d.]+',str(s or ''))) and re.fullmatch(r'\d+(\.\d+)?',m[0].strip()) else None
def height(t):
    s=str(t.get('height','')).lower();v=num(s)
    if v and ("'" in s or 'ft' in s):v*=.3048
    if v and 2<=v<=90:return round(v*10),1
    v=num(t.get('building:levels'))
    if v and .5<=v<=30:return round((v*3.15+1.2)*10),1
    return 0,0
def area(p):return sum(a[0]*b[1]-b[0]*a[1] for a,b in zip(p,p[1:]+p[:1]))/2
def inside(p,x,z):
    r=False
    for (a,b),(c,d) in zip(p,p[1:]+p[:1]):
        if (b>z)!=(d>z) and x<(c-a)*(z-b)/(d-b)+a:r=not r
    return r
def seg(x,z,a,b):
    dx,dz=b[0]-a[0],b[1]-a[1];u=max(0,min(1,((x-a[0])*dx+(z-a[1])*dz)/(dx*dx+dz*dz or 1)));return math.hypot(x-a[0]-u*dx,z-a[1]-u*dz)
def simple(p,tol=.45):
    ok=True
    while ok and len(p)>4:
        ok=False
        for i in range(len(p)):
            if seg(*p[i],p[i-1],p[(i+1)%len(p)])<tol:p=p[:i]+p[i+1:];ok=True;break
    return p
FOOD={'restaurant','cafe','bar','pub','fast_food','food_court'}
def kind(t):
    n=t.get('name','').lower();b=t.get('building','');am=t.get('amenity','');to=t.get('tourism','');sh=t.get('shop','')
    if re.search(r'patrol|first aid|rescue',n) or am=='first_aid' or t.get('emergency') in('ski_patrol','mountain_rescue','first_aid'):return 'P'
    if t.get('aerialway')=='station' or b=='transportation' or re.search(r'\b(terminal|lift station|mid ?station|top station|bottom station)\b',n):return 'T'
    if to in('hotel','motel','hostel','apartment','guest_house') or b in('hotel','apartments') or re.search(r'\b(hotel|inn|condo\w*|suites|resort & spa|residences|townho\w+|apartments)\b',n):return 'G'
    if re.search(r'\blodge\b',n) and to not in('hotel','motel'):return 'L'
    if to in('alpine_hut','wilderness_hut') or b in('hut','cabin','ger','tent') or re.search(r'\b(hut|yurt|cabin|warming|refuge|shelter)\b',n) or am=='shelter':return 'H'
    if am in FOOD or re.search(r'\b(restaurant|grill\w*|cafe|café|bistro|saloon|pub|bar|tavern|kitchen|pizz\w+|bbq|eatery|cantina|cafeteria|brew\w*)\b',n):return 'F'
    if re.search(r'\b(lodge|chalet|haus|base ?camp|day ?use|skier services|ski center|guest services|outpost|roundhouse|relais|clubhouse)\b',n):return 'L'
    if am in('ski_school','ski_rental') or sh in('ski','sports','rental') or re.search(r'\b(rental\w*|ski school|snowsports?|ski shop|tickets?|learning cent\w+)\b',n):return 'S'
    if b in('house','residential','detached','semidetached_house','townhouse','townhome','terrace'):return 'R'
    return 'O'
clean=lambda s:re.sub(r'\s+',' ',s or '').strip()[:60]
def bake(r,els,stat=None,names=None):
    stat=collections.Counter() if stat is None else stat;names=[] if names is None else names;sx=111320*math.cos(math.radians(r['lat']))
    half=r['width']/2
    xy=lambda q:((q['lon']-r['lon'])*sx,(r['lat']-q['lat'])*111320)
    H=lambda p:[round(p[0]*2),round(p[1]*2)]
    lifts={};lines={};poi=[];pyl=[];B=[]
    for e in els:
        t=e.get('tags',{})
        if e['type']=='way' and t.get('aerialway') in RIDE:
            g=[xy(q) for q in e['geometry'] if q]
            if len(g)<2:continue
            lines[e['id']]=g;d={'k':t['aerialway']}
            v=num(t.get('aerialway:occupancy'));
            if v and 1<=v<=200:d['s']=int(v)
            v=num(t.get('aerialway:capacity'));
            if v and 100<=v<=9000:d['c']=int(v)
            v=num(t.get('aerialway:duration'));
            if v and .5<=v<=40:d['m']=v
            if t.get('aerialway:bubble')=='yes':d['b']=1
            if t.get('aerialway:detachable')=='yes':d['d']=1
            lifts[e['id']]=d
        elif e['type']=='node':
            p=xy(e)
            if t.get('aerialway')=='pylon':pyl.append(p);continue
            if t.get('emergency')in('fire_hydrant','phone','defibrillator','assembly_point') or t.get('tourism')=='information':continue
            if t.get('building') and not t.get('name'):continue
            if t.get('amenity')or t.get('shop')or t.get('tourism')or t.get('emergency')or t.get('building'):poi.append((p,t))
    lname={clean(e['tags'].get('name')).lower() for e in els if e['type']=='way' and e['tags'].get('aerialway') in RIDE and e['tags'].get('name')}
    ends=[p for g in lines.values() for p in(g[0],g[-1])]
    P=collections.defaultdict(list)
    for p in pyl:
        best=min(((min(seg(*p,a,b) for a,b in zip(g,g[1:])),i) for i,g in lines.items()),default=(99,0))
        if best[0]<9:P[best[1]].append(p)
    for i,ps in P.items():
        ps=[p for n,p in enumerate(ps) if all(math.dist(p,q)>4 for q in ps[:n])]
        lifts[i]['t']=[v for p in ps for v in H(p)];stat['pylons']+=len(ps);stat['towered']+=1
    for e in els:
        t=e.get('tags',{})
        if e['type']=='node' or 'building' not in t and t.get('tourism') not in('alpine_hut','wilderness_hut','chalet'):continue
        if t.get('building') in('no','ruins','construction','demolished','storage_tank','bridge','proposed') or t.get('location')=='underground':continue
        rings=[[xy(q) for q in e['geometry'] if q]] if e['type']=='way' else [[xy(q) for q in m['geometry'] if q] for m in e.get('members',[]) if m.get('role')=='outer' and m.get('geometry')]
        for p in rings:
            if len(p)>1 and math.dist(p[0],p[-1])<.2:p=p[:-1]
            if len(p)<3:continue
            p=simple(p);S=area(p)
            if len(p)<3 or not 6<abs(S)<60000 or any(max(map(abs,q))>half for q in p):continue
            if S<0:p=p[::-1]
            B.append([p,dict(t),abs(S),[]])
    # Put restaurants, patrol and rentals inside their building where possible.
    B.sort(key=lambda b:b[2]);loose=[]
    for p,t in poi:
        host=next((b for b in B if inside(b[0],*p)),None) or next((b for b in B if min(seg(*p,x,y) for x,y in zip(b[0],b[0][1:]+b[0][:1]))<5),None)
        n=clean(t.get('name'));kk=kind(t)
        if host:host[3].append((n,kk,t.get('amenity','')))
        elif n or kk=='P':loose.append([n or ('First aid' if t.get('amenity')=='first_aid' else 'Ski patrol'),kk,*H(p)])
    centers=[(sum(q[0] for q in b[0])/len(b[0]),sum(q[1] for q in b[0])/len(b[0])) for b in B if b[2]>45]
    out=[]
    for p,t,S,inn in B:
        n=clean(t.get('name'));kk=kind(t);am=[]
        if not n:
            named=[i for i in inn if i[0] and i[1]!='O'];uniq={i[0] for i in named}
            if len(uniq)==1:n,kk=named[0][0],named[0][1] if kk!='G' else kk
            elif t.get('amenity')=='toilets' or any(i[2]=='toilets' for i in inn):am.append('Restrooms')
        if n and kk in 'OT' and (n.lower() in lname or re.search(r'\b(express|quad|triple|chair\w*|gondola|lift|tram|lifthouse)\b',n.lower())):kk='T'
        cx=sum(q[0] for q in p)/len(p);cz=sum(q[1] for q in p)/len(p)
        near=min((math.dist((cx,cz),q) for q in ends),default=1e6)
        cover=any(inside(p,*q) for q in ends) or near<4
        if not n and kk in 'OR' and (cover or t.get('building')=='roof' and near<16):kk='T'
        for i in inn:
            if i[0] and i[0]!=n:am.append(i[0])
            elif i[2]=='toilets':am.append('Restrooms')
            elif i[1]=='P':am.append('Ski patrol')
        am=list(dict.fromkeys(am))[:8];h,known=height(t)
        food=any(i[1]=='F' for i in inn) or kk=='F'
        pr=0
        if n:pr=3 if kk in'LHPF' and (near<230 or kk=='P') else 2 if kk in 'LHPFST' or near<120 else 1
        if pr==3 and kk in 'LHF' and sum(math.dist((cx,cz),c)<260 for c in centers)<=9:pr=4
        if kk=='T' or re.search(r'closed|abandoned|former|disused',n,re.I) or t.get('disused')=='yes' or t.get('abandoned')=='yes':pr=min(pr,1)
        q=[H(v) for v in p];q=[v for i,v in enumerate(q) if v!=q[i-1]]
        if len(q)<3:continue
        flat=[*q[0]];[flat.extend((b[0]-a[0],b[1]-a[1])) for a,b in zip(q,q[1:])]
        shape={'roof':1}.get(t.get('building'),0) or {'flat':2}.get(t.get('roof:shape'),0)
        out.append([kk,n,pr,h,shape,int(near<9999 and cover),am,flat]);stat['bld']+=1;stat['named']+=bool(n);stat['height']+=known;stat['pr3']+=pr==3;stat['pr4']+=pr==4
        if n:names.append((r['name'],n,kk,pr,am))
    out.sort(key=lambda b:-b[2])
    d={}
    if lifts:d['l']=lifts
    if out:d['b']=out
    if loose:d['s']=loose[:40]
    stat['lifts']+=len(lifts);stat['seat']+=sum('s' in l for l in lifts.values());stat['packs_bld']+=bool(out);stat['packs_named']+=any(b[2]>=2 for b in out);stat['packs_tower']+=bool(P);stat['loose']+=len(loose)
    return d

def pack(d):return zlib.compress(json.dumps(d,separators=(',',':'),ensure_ascii=False).encode(),9)

def merge(folder,key,data):
    folder=Path(folder);meta=json.loads((folder/'built.json').read_text());old=(folder/'built.bin').read_bytes();index={};blob=b''
    parts={k:old[a:a+n] for k,(a,n) in meta['index'].items()}
    if data:parts[key]=pack(data)
    else:parts.pop(key,None)
    for k,z in parts.items():index[k]=[len(blob),len(z)];blob+=z
    (folder/'built.bin').write_bytes(blob);meta['index']=index;(folder/'built.json').write_text(json.dumps(meta,separators=(',',':')))

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__,formatter_class=argparse.RawDescriptionHelpFormatter);p.add_argument('manifest');p.add_argument('work');p.add_argument('--fetch',action='store_true');p.add_argument('--apply',metavar='ASSETS');p.add_argument('--endpoint',default='https://overpass-api.de/api/interpreter');a=p.parse_args()
    r=json.loads(Path(a.manifest).read_text());work=Path(a.work);work.mkdir(parents=True,exist_ok=True);raw=work/'osm.json'
    if a.fetch and not raw.exists():
        import requests
        x=requests.post(a.endpoint,data={'data':'[out:json][timeout:90];'+query(r)},headers={'User-Agent':'Driftline mountain tool (one-off export)'},timeout=120);x.raise_for_status()
        if 'remark' in x.json():raise SystemExit('Incomplete response: '+x.json()['remark'])
        raw.write_bytes(x.content)
    if not raw.exists():raise SystemExit('No cached osm.json. Use --fetch once.')
    names=[];stat=collections.Counter();d=bake(r,json.loads(raw.read_text())['elements'],stat,names)
    (work/'built.preview.json').write_text(json.dumps(d,ensure_ascii=False));print(dict(stat))
    for n in names:print('  ',n[2],n[3],n[1],'·',', '.join(n[4]))
    if a.apply:merge(a.apply,r['key'],d);print('Applied',r['key'])
