import numpy as np, trimesh as tm, math, os, json
from collections import defaultdict
from PIL import Image,ImageDraw
from pathlib import Path
P=Path(__file__).resolve().parent; G=defaultdict(list)
pi=math.pi
C={'stone':'#d7b58c','lightstone':'#efd2a5','darkstone':'#9d8b91','floor':'#a6a0ae','floor2':'#b4a9b0','wood':'#835139','woodlight':'#af7950','wooddark':'#603a35','roof':'#77508c','roof2':'#9463a4','roofdark':'#533c69','gold':'#d8a04f','goldlight':'#f2c36a','purple':'#67428f','purplelight':'#9860b4','iron':'#35313f','ironlight':'#555066','liquid':'#b94af0','crystal':'#a65cf0','crystal2':'#df9bff','crystal3':'#7040bb','glow':'#ffe4a1','rune':'#d19bff'}
def rgba(k):
 s=C.get(k,k).lstrip('#'); return [int(s[i:i+2],16) for i in (0,2,4)]+[255]
def mesh(g,v,f,c):
 m=tm.Trimesh(vertices=v,faces=f,process=False); m.fix_normals(); m.visual.face_colors=rgba(c); G[g].append(m); return m
def add(g,m,c):
 m.visual.face_colors=rgba(c); G[g].append(m)
def box(g,pos,size,c,yaw=0):
 m=tm.creation.box(extents=size); m.apply_transform(tm.transformations.rotation_matrix(yaw,[0,1,0])); m.apply_translation(pos); add(g,m,c)
def beam(g,a,b,w,d,c):
 a=np.array(a); b=np.array(b); v=b-a; m=tm.creation.box(extents=[w,np.linalg.norm(v),d]); m.apply_transform(tm.geometry.align_vectors([0,1,0],v)); m.apply_translation((a+b)/2); add(g,m,c)
def cyl(g,r,y0,y1,c,n=48,center=(0,0),r2=None):
 if r2 is None:r2=r
 v=[]
 for y,rr in [(y0,r),(y1,r2)]:
  v += [(center[0]+rr*math.cos(2*pi*i/n),y,center[1]+rr*math.sin(2*pi*i/n)) for i in range(n)]
 v += [(center[0],y0,center[1]),(center[0],y1,center[1])]; f=[]
 for i in range(n):
  j=(i+1)%n;f += [(i,j,n+j),(i,n+j,n+i),(2*n,j,i),(2*n+1,n+i,n+j)]
 mesh(g,v,f,c)
def ann(g,ri,ro,y0,y1,c,n=72,a0=0,a1=2*pi):
 # closed annulus or segment
 v=[]
 for r,y in [(ri,y0),(ro,y0),(ri,y1),(ro,y1)]:v += [(r*math.cos(a),y,r*math.sin(a)) for a in np.linspace(a0,a1,n+1)]
 q=n+1; f=[]
 for i in range(n):
  j=i+1
  for a,b in [(0,1),(1,3),(3,2),(2,0)]:f += [(a*q+i,b*q+i,b*q+j),(a*q+i,b*q+j,a*q+j)]
 for i in (0,n):f += [(i,q+i,3*q+i),(i,3*q+i,2*q+i)]
 mesh(g,v,f,c)
def lathe(g,profile,c,n=48,center=(0,0),alternate=None):
 v=[(center[0]+r*math.cos(2*pi*i/n),y,center[1]+r*math.sin(2*pi*i/n)) for r,y in profile for i in range(n)]; f=[]; cols=[]
 for k in range(len(profile)-1):
  for i in range(n):
   j=(i+1)%n; f += [(k*n+i,k*n+j,(k+1)*n+j),(k*n+i,(k+1)*n+j,(k+1)*n+i)]; cols += [rgba(alternate if alternate and i%4==0 else c)]*2
 m=mesh(g,v,f,c); m.visual.face_colors=cols
# Annular foundation and recessed communal floor
ann('Foundation',15.45,29,-1.4,-.55,'darkstone',72)
ann('Foundation',15.45,28.5,-.55,0,'lightstone',72)
ann('Foundation',15.45,27.7,0,.12,'floor',72)
cyl('Foundation',15.2,-4.4,-2.88,'darkstone',72)
ann('Pit_Wall',15,15.45,-2.88,.12,'stone',72)
ann('Pit_Rim',15,15.7,.12,.20,'lightstone',72)
ann('Pit_Floor_Inlay',8.8,14.95,-2.88,-2.84,'floor2',72)
ann('Pit_Floor_Inlay',9.1,9.24,-2.84,-2.80,'gold',72)
for i in range(6):
 a=pi/6+i*pi/3
 for j in range(5):
  r=11.3+(j+.5)*.8; top=-2.88+(j+1)*.6; h=top+2.88
  box('Pit_Stairs',(r*math.cos(a),-2.88+h/2,r*math.sin(a)),(.8,h,8),'lightstone' if j%2==0 else 'stone',-a)
ann('Floor_Inlay',23.8,27.5,.12,.17,'floor2'); ann('Floor_Inlay',24.1,24.35,.17,.20,'gold')
for i in range(72):
 a=i*2*pi/72; ann('Floor_Inlay',25.7,27.45,.16,.18,'floor2' if i%2 else 'stone',1,a+.008,a+2*pi/72-.008)
# Central dais and ritual circle
cyl('Cauldron_Dais',8.4,.12,.5,'darkstone',48); cyl('Cauldron_Dais',7.8,.5,.88,'stone',48); cyl('Cauldron_Dais',7.25,.88,.96,'purple',48)
for r in (5.9,6.8):ann('Runes',r,r+.10,.97,1.02,'goldlight',64)
for i in range(12):
 a=i*pi/6; pos=np.array([6.35*math.cos(a),1.02,6.35*math.sin(a)]);box('Runes',pos,[.4,.06,1.0],'goldlight',-a+pi/2)
# six pillars and broad arches, center axis left open
R=23.0; verts=[np.array([R*math.cos(i*pi/3),0,R*math.sin(i*pi/3)]) for i in range(6)]
for i,p in enumerate(verts):
 a=i*pi/3; x,z=p[0],p[2]
 for y,h,w,c in [(.45,.9,3.5,'darkstone'),(1.05,.45,3.1,'lightstone'),(5.2,8.0,2.35,'stone'),(9.35,.55,2.9,'lightstone'),(10.1,.95,3.2,'stone'),(12.55,4.0,2.55,'stone'),(14.4,.45,3.1,'lightstone')]:box('Pillars',(x,y,z),(w,h,w),c,-a)
 # lamp facing out, raised gold cap and simple glass lantern
 ux,uz=math.cos(a),math.sin(a); lc=(x+ux*1.65,z+uz*1.65)
 beam('Lanterns',(x,7.8,z),(lc[0],7.8,lc[1]),.22,.22,'wooddark')
 box('Lanterns',(lc[0],7.0,lc[1]),(.85,1.15,.85),'glow',-a)
 for yy in [6.35,7.65]:box('Lanterns',(lc[0],yy,lc[1]),(1.1,.19,1.1),'wooddark',-a)
 for dx in [-.45,.45]:
  for dz in [-.45,.45]:box('Lanterns',(lc[0]+dx,7,lc[1]+dz),(.12,1.3,.12),'wooddark')
 # Banner above post, vertical outward face
 u=np.array([-math.sin(a),0,math.cos(a)]); n=np.array([ux,0,uz]); center=np.array([x,10.9,z])+n*2
 v=[center+u*-1.15,center+u*1.15,center+u*1.15+[0,-2.6,0],center+[0,-3.15,0],center-u*1.15+[0,-2.6,0]]
 mesh('Banners',v,[(0,1,2),(0,2,3),(0,3,4),(2,1,0),(3,2,0),(4,3,0)],'purple')
 # gold potion emblem, readable simple circle and neck
 bc=center+n*.035+[0,-1.55,0]; pts=[bc+u*(.47*math.cos(k*2*pi/12))+[0,.47*math.sin(k*2*pi/12),0] for k in range(12)]
 for k in range(12):beam('Banner_Emblems',pts[k],pts[(k+1)%12],.075,.075,'goldlight')
 beam('Banner_Emblems',bc+[0,.44,0],bc+[0,.87,0],.13,.13,'goldlight');beam('Banner_Emblems',bc-u*.19+[0,.87,0],bc+u*.19+[0,.87,0],.10,.10,'goldlight')
 # arch spanning chord, from spring y=7.0 to apex y=14; built wedge stones
 p2=verts[(i+1)%6]; mid=(p+p2)/2; t=(p2-p)/np.linalg.norm(p2-p); normal=mid/np.linalg.norm(mid); half=np.linalg.norm(p2-p)/2-1.0
 for j in range(13):
  aa=j*pi/13+.011;bb=(j+1)*pi/13-.011
  v=[]
  for depth in [-.95,.95]:
   for theta,outer in [(aa,0),(bb,0),(bb,1),(aa,1)]:
    pt=mid+t*((half+(1.35 if outer else 0))*math.cos(theta))+normal*depth; pt[1]=7.0+(6.4+(1.25 if outer else 0))*math.sin(theta);v.append(pt)
  mesh('Arches',v,[(0,1,2),(0,2,3),(4,6,5),(4,7,6),(0,4,5),(0,5,1),(1,5,6),(1,6,2),(2,6,7),(2,7,3),(3,7,4),(3,4,0)],'lightstone' if j==6 else 'stone')
# Solid spandrel above each arch: fill space from outer curve to continuous eave.
for i,p in enumerate(verts):
 p2=verts[(i+1)%6];mid=(p+p2)/2;t=(p2-p)/np.linalg.norm(p2-p);normal=mid/np.linalg.norm(mid);half=np.linalg.norm(p2-p)/2-1.0+1.35
 for j in range(16):
  a,b=j*pi/16,(j+1)*pi/16
  v=[]
  for depth in [-.82,.82]:
   for theta,top in [(a,False),(b,False),(b,True),(a,True)]:
    pt=mid+t*(half*math.cos(theta))+normal*depth;pt[1]=15.0 if top else 7.0+7.65*math.sin(theta);v.append(pt)
  mesh('Arch_Spandrels',v,[(0,1,2),(0,2,3),(4,6,5),(4,7,6),(0,4,5),(0,5,1),(1,5,6),(1,6,2),(2,6,7),(2,7,3),(3,7,4),(3,4,0)],'stone')
ann('Eave_Soffit',17.8,24.75,14.65,14.95,'lightstone',72)
# shallow roof segmented with six structural ribs, no walls below
# eaves at y 14.5; arch apex 14.65. Roof starts just above.
profile=[(24.7,14.65),(23.5,15.4),(21.0,18.0),(17.3,21.0),(12.6,23.1),(8.3,24.15),(6.5,24.4)]
lathe('Dome_Roof',profile+[(6.5,24.04)]+[(r,y-.36) for r,y in reversed(profile[:-1])]+[profile[0]],'roof',72,alternate='roof2')
# trim rings and panel seams, deliberately sparse
lathe('Dome_Trim',[(24.8,14.3),(25.15,14.65),(24.9,15.05),(24.35,15.25)],'lightstone',72)
for i in range(6):
 a=i*pi/3
 for (r1,y1),(r2,y2) in zip(profile[:-1],profile[1:]):
  beam('Roof_Ribs',(r1*math.cos(a),y1+.20,r1*math.sin(a)),(r2*math.cos(a),y2+.20,r2*math.sin(a)),.95,.50,'wood')
# Tall two-storey tapered tower
cyl('Tower',7.6,23.8,25.1,'stone',6)
cyl('Tower',6.7,25.1,52.2,'lightstone',6,r2=5.6)
cyl('Tower',6.65,37.75,38.35,'wood',6)
cyl('Tower',6.75,38.35,38.60,'gold',6)
cyl('Tower',6.4,51.8,53.0,'wood',6);cyl('Tower',7.0,53.0,53.55,'gold',48);cyl('Tower',6.6,53.55,54.05,'wooddark',48)
for i in range(6):
 a=i*pi/3; u=np.array([math.cos(a),0,math.sin(a)]); beam('Tower_Timber',u*6.65+[0,25.1,0],u*5.65+[0,52.4,0],.7,.8,'wooddark')
 a+=pi/6; u=np.array([math.cos(a),0,math.sin(a)]); t=np.array([-math.sin(a),0,math.cos(a)])
 for y in (31.5,45.1):
  def windowpt(x,dy):
   yy=y+dy; radius=(6.7+(5.6-6.7)*(yy-25.1)/27.1)*math.cos(pi/6)+.09
   return u*radius+t*x+[0,yy,0]
  vs=[windowpt(-1.0,-2.4),windowpt(1.0,-2.4),windowpt(1.0,.85),windowpt(0,2.4),windowpt(-1.0,.85)]
  mesh('Tower_Windows',vs,[(0,1,2),(0,2,3),(0,3,4),(2,1,0),(3,2,0),(4,3,0)],'glow')
  for j in range(5):beam('Tower_Timber',vs[j],vs[(j+1)%5],.18,.18,'wood')
  beam('Tower_Timber',windowpt(0,-2.4),windowpt(0,1.9),.15,.15,'wood')
 p=u*5.65;beam('Crown_Base',p+[0,53.9,0],p*.95+[0,56.1,0],.55,.55,'gold')
ann('Crown_Base',5.15,6.0,55.7,56.0,'gold',48)
# crystal facets
n=6; v=[(0,42.0,0)]+[(3.65*math.cos(i*2*pi/n),47.2,3.65*math.sin(i*2*pi/n)) for i in range(n)]+[(2.45*math.cos(i*2*pi/n),50.7,2.45*math.sin(i*2*pi/n)) for i in range(n)]+[(0,55.2,0)]; f=[]; co=[]
for i in range(n):
 j=(i+1)%n; f.extend([(0,1+j,1+i),(1+i,1+j,7+j),(1+i,7+j,7+i),(7+i,7+j,13)]);co.extend([rgba('crystal3' if i%2 else 'crystal'),rgba('crystal'),rgba('crystal2' if i%2 else 'crystal'),rgba('crystal2')])
m=mesh('FX_Crystal',v,f,'crystal');m.visual.face_colors=co
# two tilted rings around crystal, separate animation parts
for idx,angle in enumerate([.30,-.38]):
 g='FX_OrbitRing'+str(idx+1); ann(g,5.0+idx*.6,5.28+idx*.6,-.12,.12,'goldlight',64); m=G[g][-1];m.apply_transform(tm.transformations.rotation_matrix(angle,[1,0,0]));m.apply_transform(tm.transformations.rotation_matrix(idx*1.35,[0,1,0]));m.apply_translation([0,48.3+idx*.4,0])
# crystal fragments hovering near main crystal
for i in range(3):
 a=i*2*pi/3+.4; g='FX_Shard'+str(i+1); m=tm.creation.icosphere(subdivisions=0,radius=1);m.apply_scale([.57,1.25,.57]);m.apply_translation([7.1*math.cos(a),48.5+i*.8,7.1*math.sin(a)]);add(g,m,'crystal2')
# grand cauldron, hollow lathe bowl, separate liquid surface, solid rim
lathe('Master_Cauldron',[(0,1.28),(2.8,1.28),(3.8,1.8),(4.65,2.9),(4.85,4.05),(4.5,5.15),(4.05,5.7),(4.05,5.95),(3.65,5.95),(3.65,5.4),(4.05,4.8),(4.2,3.5),(3.6,2.0),(0,1.7)],'iron',40,alternate='ironlight')
lathe('Master_Cauldron',[(4.04,5.55),(4.4,5.55),(4.52,5.82),(4.35,6.08),(3.95,6.08),(3.82,5.82),(4.04,5.55)],'gold',48)
for i in range(3):
 a=i*2*pi/3+.3; u=np.array([math.cos(a),0,math.sin(a)]);beam('Master_Cauldron',u*2.9+[0,1.15,0],u*3.65+[0,2.1,0],.70,.8,'ironlight')
for s in [-1,1]:
 # handle in vertical plane (xy), circular tube
 m=tm.creation.torus(major_radius=1.0,minor_radius=.18,major_sections=20,minor_sections=6);m.apply_transform(tm.transformations.rotation_matrix(pi/2,[0,1,0]));m.apply_translation([s*4.45,4.55,0]);add('Master_Cauldron',m,'gold')
cyl('FX_Liquid',3.91,5.26,5.31,'liquid',48)
for i in range(6):
 a=i*pi/3; x,z=5.4*math.cos(a),5.4*math.sin(a);cyl('Dais_Lights',.48,.98,1.35,'gold',12,(x,z));cyl('Dais_Lights',.28,1.35,1.8,'glow',8,(x,z),.17)
# Raise crown FX; lower communal brew pieces.
for g in ('FX_Crystal','FX_OrbitRing1','FX_OrbitRing2','FX_Shard1','FX_Shard2','FX_Shard3'):
 for m in G[g]:m.apply_translation([0,16,0])
for g in ('Cauldron_Dais','Runes','Master_Cauldron','FX_Liquid','Dais_Lights'):
 for m in G[g]:m.apply_translation([0,-3,0])
# group into named meshes, export GLB with vertex colors (per face converted to split verts)
scene=tm.Scene(); meshes={}; exported={}
keys=list(C); palette=Image.new('RGB',(256,128)); pd=ImageDraw.Draw(palette)
coloruv={}
for i,k in enumerate(keys):
 x=(i%8)*32;y=(i//8)*32;pd.rectangle((x,y,x+31,y+31),fill=tuple(rgba(k)[:3]));coloruv[tuple(rgba(k))]=((x+16)/256,1-(y+16)/128)
palette.save(P/'Hub_Palette.png')
mat=tm.visual.material.PBRMaterial(name='LA_Hub_Palette',baseColorTexture=palette,metallicFactor=0,roughnessFactor=.85,doubleSided=True)

for g,ms in G.items():
 m=tm.util.concatenate(ms); # vertex colors per face; split vertices to retain flat colors
 verts=m.vertices[m.faces].reshape(-1,3); faces=np.arange(len(verts)).reshape(-1,3); cols=np.repeat(m.visual.face_colors,3,axis=0)
 out=tm.Trimesh(vertices=verts,faces=faces,vertex_colors=cols,process=False);meshes[g]=out; tex=out.copy();tex.visual=tm.visual.texture.TextureVisuals(uv=np.array([coloruv[tuple(c)] for c in cols]),material=mat);exported[g]=tex;scene.add_geometry(tex,node_name=g,geom_name=g)
scene.export(P/'LA_CentralHub.glb')
# static/dynamic group separated standalone GLB for import fallback, aligned world space
for typ in ['Static','Animated']:
 sc=tm.Scene()
 for g,m in exported.items():
  if (g.startswith('FX_'))==(typ=='Animated'):sc.add_geometry(m,node_name=g,geom_name=g)
 sc.export(P/f'LA_Hub_{typ}.glb')
# export a single OBJ with material groups for fallback; GLB recommended
(P/'Mesh_Stats.json').write_text(json.dumps({'groups':{g:len(m.faces) for g,m in meshes.items()},'triangles':sum(len(m.faces) for m in meshes.values()),'bounds':scene.bounds.tolist()},indent=2))
# Orthographic software render with per-triangle flat shading and z sorting
from PIL import ImageFont
font='/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
def render(name,eye,target,scale,hide=()):
 W,H=1500,1200; eye=np.array(eye,float);target=np.array(target,float);forward=(target-eye);forward/=np.linalg.norm(forward);right=np.cross(forward,[0,1,0]);right/=np.linalg.norm(right);up=np.cross(right,forward)
 im=Image.new('RGB',(W,H),'#e9e2d6');d=ImageDraw.Draw(im)
 # background gradient
 for yy in range(H):
  a=yy/H;d.line((0,yy,W,yy),fill=tuple(int(x*(1-a)+y*a) for x,y in zip((226,220,213),(166,160,172))))
 light=np.array([-.35,.83,.45]);light/=np.linalg.norm(light)
 pix=np.array(im); zb=np.full((H,W),np.inf,dtype=np.float32)
 for g,m in meshes.items():
  if g in hide:continue
  vs=m.vertices-target; xx=vs@right; yy=vs@up; zz=vs@forward; screen=np.c_[W/2+xx*scale,H*.51-yy*scale]; normals=m.face_normals; colors=m.visual.face_colors
  for k,f in enumerate(m.faces):
   p=screen[f]; zs=zz[f]; xmin=max(0,int(np.floor(p[:,0].min())));xmax=min(W-1,int(np.ceil(p[:,0].max())));ymin=max(0,int(np.floor(p[:,1].min())));ymax=min(H-1,int(np.ceil(p[:,1].max())))
   if xmax<xmin or ymax<ymin:continue
   a,b,c=p;den=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1]);
   if abs(den)<1e-8:continue
   Y,X=np.ogrid[ymin:ymax+1,xmin:xmax+1];X=X+.5;Y=Y+.5
   w0=((b[1]-c[1])*(X-c[0])+(c[0]-b[0])*(Y-c[1]))/den;w1=((c[1]-a[1])*(X-c[0])+(a[0]-c[0])*(Y-c[1]))/den;w2=1-w0-w1;z=w0*zs[0]+w1*zs[1]+w2*zs[2];sub=zb[ymin:ymax+1,xmin:xmax+1];mask=(w0>=-1e-7)&(w1>=-1e-7)&(w2>=-1e-7)&(z<sub)
   if not mask.any():continue
   norm=normals[k];norm=norm if norm@forward<0 else -norm
   shade=.68+.32*max(0,norm@light);shade=1 if g.startswith('FX_') or g=='Tower_Windows' else shade
   sub[mask]=z[mask];pix[ymin:ymax+1,xmin:xmax+1][mask]=np.clip(colors[k,:3]*shade,0,255).astype(np.uint8)
 im=Image.fromarray(pix);d=ImageDraw.Draw(im)
 d.text((50,42),'LITTLE ALCHEMISTS  /  CENTRAL HUB',font=ImageFont.truetype(font,31),fill='#45394a');d.text((50,H-64),'ACTUAL MESH PREVIEW  •  '+name.replace('_',' ').upper(),font=ImageFont.truetype(font,23),fill='#45394a')
 im.save(P/(name+'.png'))
render('Hub_Isometric',[30,100,160],[0,32,0],13.4)
render('Hub_Ground_View',[130,57,75],[0,32,0],13.8)
render('Undercroft_Inspection',[60,53,85],[0,3,0],19,('Arch_Spandrels','Eave_Soffit','Dome_Roof','Dome_Trim','Roof_Ribs','Tower','Tower_Timber','Tower_Windows','Crown_Base','FX_Crystal','FX_OrbitRing1','FX_OrbitRing2','FX_Shard1','FX_Shard2','FX_Shard3'))
render('Arena_Floor_Plan',[0,110,0.01],[0,-1,0],18,('Arches','Pillars','Lanterns','Banners','Banner_Emblems','Arch_Spandrels','Eave_Soffit','Dome_Roof','Dome_Trim','Roof_Ribs','Tower','Tower_Timber','Tower_Windows','Crown_Base','FX_Crystal','FX_OrbitRing1','FX_OrbitRing2','FX_Shard1','FX_Shard2','FX_Shard3'))
print((P/'Mesh_Stats.json').read_text())
