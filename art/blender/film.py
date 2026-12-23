import bpy, numpy as np, subprocess, os, sys, math, time
import openvdb as vdb
from mathutils import Matrix, Vector
from mathutils.kdtree import KDTree
D=os.path.dirname(os.path.abspath(__file__)); arg=sys.argv[sys.argv.index('--')+1:]; what,W,SPP,out=arg[0],int(arg[1]),int(arg[2]),arg[3]; phase=float(arg[4]) if len(arg)>4 else 0.0
rng=np.random.default_rng(7); random_=rng; T0=time.time()
FUR,ANTLER,HOOF,EYEBALL,NOSE,STRAP,GOLD,LACQUER,COAT,WHITEFUR,SKIN,BLACK,SACK,GIFT,RIBBON,BEARD,GIFT2,VELVET,GLOVE,BEAD,MOUTH,BOOT,GIFT3=range(1,24)
def bake(model,vox,lo,hi,ids):
    n=[int(round((h-l)/vox)) for l,h in zip(lo,hi)]; tmp=f'{D}/tmp-{what}-{phase:.3f}'; os.makedirs(tmp,exist_ok=True)
    subprocess.run([f'{D}/bake','grid',f'{D}/blend.metal',str(model),str(phase),str(vox),*map(str,lo),*map(str,n),tmp,*map(str,ids)],check=True)
    F={i:np.fromfile(f'{tmp}/{i}.raw',np.float32).reshape(n) for i in ids}; [os.remove(f'{tmp}/{i}.raw') for i in ids]; return F,np.array(lo),n,vox,model
unit=lambda v: v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-9)
B=lambda p: np.stack([p[...,0],-p[...,2],p[...,1]],-1)          # model space → Blender (z up)
ss=lambda a,b,x: (lambda t: t*t*(3-2*t))(np.clip((x-a)/(b-a),0,1))
def sample(f,p):
    g=(p-lo)/vox; i=np.clip(np.floor(g).astype(int),0,np.array(n)-2); t=np.clip(g-i,0,1); r=0
    for a in (0,1):
        for b in (0,1):
            for c in (0,1): r=r+f[i[:,0]+a,i[:,1]+b,i[:,2]+c]*(t[:,0] if a else 1-t[:,0])*(t[:,1] if b else 1-t[:,1])*(t[:,2] if c else 1-t[:,2])
    return r
def grad(f,p,e=.007): return unit(np.stack([sample(f,p+np.eye(3)[k]*e)-sample(f,p-np.eye(3)[k]*e) for k in range(3)],-1))
def paint(i,p):
    q=f'{D}/tmp-{what}-{phase:.3f}/pts.raw'; p.astype(np.float32).tofile(q); subprocess.run([f'{D}/bake','paint',f'{D}/blend.metal',str(model),str(phase),str(i),q],check=True); return np.fromfile(q,np.float32).reshape(-1,3)

bpy.ops.wm.read_factory_settings(use_empty=True); sc=bpy.context.scene
# ── Materials
def principled(name,col=None,**kw):
    m=bpy.data.materials.new(name);  nt=m.node_tree; b=next(x for x in nt.nodes if x.type=='BSDF_PRINCIPLED')
    if col is None: at=nt.nodes.new('ShaderNodeAttribute'); at.attribute_name='col'; nt.links.new(at.outputs['Color'],b.inputs['Base Color'])
    else: b.inputs['Base Color'].default_value=(*col,1)
    for k,v in kw.items(): b.inputs[k.replace('_',' ')].default_value=v
    return m,nt,b
def bump(nt,b,scale,strength,dist=.004):
    t=nt.nodes.new('ShaderNodeTexNoise'); t.inputs['Scale'].default_value=scale; t.inputs['Detail'].default_value=6; tc=nt.nodes.new('ShaderNodeTexCoord'); nt.links.new(tc.outputs['Object'],t.inputs['Vector'])
    u=nt.nodes.new('ShaderNodeBump'); u.inputs['Strength'].default_value=strength; u.inputs['Distance'].default_value=dist; nt.links.new(t.outputs[0],u.inputs['Height']); nt.links.new(u.outputs[0],b.inputs['Normal'])
def hairmat(name,rough=.38,radial=.55,coat=0.):
    m=bpy.data.materials.new(name);  nt=m.node_tree; nt.nodes.clear(); o=nt.nodes.new('ShaderNodeOutputMaterial'); h=nt.nodes.new('ShaderNodeBsdfHairPrincipled'); h.parametrization='COLOR'
    h.inputs['Roughness'].default_value=rough; h.inputs['Radial Roughness'].default_value=radial; h.inputs['Coat'].default_value=coat
    a=nt.nodes.new('ShaderNodeAttribute'); a.attribute_name='col'; nt.links.new(a.outputs['Color'],h.inputs['Color']); nt.links.new(h.outputs[0],o.inputs['Surface']); return m
M={}
M[FUR]=principled('under fur',Roughness=.8)[0]; m,nt,b=principled('antler',Roughness=.42); bump(nt,b,60,.35); M[ANTLER]=m
M[HOOF]=principled('hoof',(.02,.016,.015),Roughness=.28)[0]; M[EYEBALL]=principled('eye',Roughness=.12,Coat_Weight=1.,Coat_Roughness=.02)[0]; M[BEAD]=principled('eye2',Roughness=.12,Coat_Weight=1.,Coat_Roughness=.02)[0]
m,nt,b=principled('nose',(.022,.015,.015),Roughness=.32,Coat_Weight=.5); bump(nt,b,220,.25,.002); M[NOSE]=m
m,nt,b=principled('leather',(.40,.010,.016),Roughness=.36,Coat_Weight=.25); bump(nt,b,260,.15,.002); M[STRAP]=m
def goldmat(name,rough): # darker in the crevices, like real gilding
    m,nt,b=principled(name,(1.,.60,.19),Metallic=1.,Roughness=rough); ao=nt.nodes.new('ShaderNodeAmbientOcclusion'); ao.inputs['Distance'].default_value=.05; ao.samples=8; x=nt.nodes.new('ShaderNodeMix'); x.data_type='RGBA'; x.inputs[6].default_value=(.34,.10,.018,1); x.inputs[7].default_value=(1.,.62,.20,1); nt.links.new(ao.outputs['AO'],x.inputs[0]); nt.links.new(x.outputs[2],b.inputs['Base Color']); return m
M[GOLD]=goldmat('gold',.20)
M[LACQUER]=principled('lacquer',(.27,.003,.008),Roughness=.30,Coat_Weight=1.,Coat_Roughness=.05)[0]
m,nt,b=principled('velvet',(.15,.002,.008),Roughness=.9,Sheen_Weight=1.,Sheen_Roughness=.30,Sheen_Tint=(1.,.16,.18,1)); bump(nt,b,260,.2,.002); M[VELVET]=m
m,nt,b=principled('burlap',(.33,.19,.085),Roughness=.95,Sheen_Weight=.3); bump(nt,b,150,.8,.006); M[SACK]=m
M[GIFT]=principled('green paper',(.008,.15,.05),Roughness=.3,Coat_Weight=.4)[0]; M[GIFT2]=principled('blue paper',(.012,.06,.30),Roughness=.3,Coat_Weight=.4)[0]; M[GIFT3]=principled('red paper',(.38,.006,.014),Roughness=.3,Coat_Weight=.4)[0]; M[RIBBON]=goldmat('ribbon',.32)
m,nt,b=principled('glove',(.80,.78,.74),Roughness=.9,Sheen_Weight=.5); bump(nt,b,240,.4,.003); M[GLOVE]=m
m,nt,b=principled('boot',(.013,.011,.012),Roughness=.22,Coat_Weight=.6); bump(nt,b,40,.12,.004); M[BOOT]=m
m,nt,b=principled('wool',(.40,.005,.010),Roughness=.85,Sheen_Weight=.35,Sheen_Roughness=.4,Sheen_Tint=(1.,.16,.14,1)); bump(nt,b,330,.35,.003); M[COAT]=m
M[WHITEFUR]=principled('under white',(.80,.78,.75),Roughness=.9)[0]; M[BEARD]=principled('under beard',(.80,.78,.75),Roughness=.9)[0]
m,nt,b=principled('skin',Roughness=.42,Subsurface_Weight=.35,Subsurface_Scale=.05,Subsurface_Radius=(1.,.35,.2),Coat_Weight=.08); bump(nt,b,190,.06,.002); M[SKIN]=m
M[BLACK]=principled('belt',(.015,.013,.014),Roughness=.3)[0]; M[MOUTH]=principled('mouth',Roughness=.28,Coat_Weight=.4)[0]
# ── Surfaces
V={}
def surfaces():
  for i in F:
    if F[i].min()>=0: continue
    g=vdb.FloatGrid(background=.2); g.copyFromArray(F[i]); pts,tri,quad=g.convertToPolygons(0.,0.); P=pts*vox+lo
    me=bpy.data.meshes.new(str(i)); q=np.asarray(quad)[:,::-1]; me.vertices.add(len(P)); me.vertices.foreach_set('co',B(P).astype(np.float32).ravel()); me.loops.add(q.size); me.loops.foreach_set('vertex_index',q.astype(np.int32).ravel()); me.polygons.add(len(q)); me.polygons.foreach_set('loop_start',np.arange(0,q.size,4,dtype=np.int32)); me.update(calc_edges=True); me.shade_smooth()
    if i in (FUR,ANTLER,EYEBALL,BEAD,SKIN,MOUTH): c=paint(i,P); me.attributes.new('col','FLOAT_COLOR','POINT').data.foreach_set('color',np.c_[c,np.ones(len(c))].astype(np.float32).ravel())
    me.materials.append(M[i]); ob=bpy.data.objects.new(f's{i}',me); sc.collection.objects.link(ob); V[i]=(P,q)
# ── Hair: strands comb along the surface, gathering into tufts at the tips
def roots(i,N):
    P,q=V[i]; a,b,c,d=(P[q[:,k]] for k in range(4)); ar=np.linalg.norm(np.cross(c-a,d-b),axis=1); k=rng.choice(len(q),N,p=ar/ar.sum()); u,v=rng.random((2,N,1)); return (a[k]*(1-u)+b[k]*u)*(1-v)+(d[k]*(1-u)+c[k]*u)*v
def wave(p,s,seed=0): # smooth pseudo-random vector field
    r=np.random.default_rng(seed); o=0
    for k in range(6): w=r.normal(size=(3,3))*s; o=o+np.sin(p@w.T+r.random(3)*6.28)
    return o/6**.5
def hair(i,R,length,flow,lift,mat,rad,col,steps=6,clump=.6,guides=.03,frizz=0.,curl=0.,rest=None):
    rng=np.random.default_rng(100+i); K=R if rest is None else rest; f=F[i]; N=len(R); p=R.copy(); path=[p.copy()]; L=(length*(.75+.5*rng.random(N)))[:,None]; lift=np.broadcast_to(lift,(N,))[:,None]; jit=rng.normal(size=(N,3))*frizz
    nrm=grad(f,p)
    for s in range(steps):
        t=(flow(p) if callable(flow) else flow)+jit; t=unit(t-nrm*(t*nrm).sum(1,keepdims=True)); d=unit(t+nrm*lift*(1-.6*s/steps)); p=p+d*L/steps; nrm=grad(f,p); deep=np.minimum(sample(f,p)-.0015*(s+1),0)[:,None]; p=p-nrm*deep; path.append(p.copy())
    X=np.stack(path,1)
    if clump:
        G=rng.choice(N,max(int(N*guides),1),replace=False); kd=KDTree(len(G)); [kd.insert(K[g],j) for j,g in enumerate(G)]; kd.balance(); near=G[[kd.find(r)[1] for r in K]]
        w=(np.linspace(0,1,steps+1)**1.3*clump)[None,:,None]*np.exp(-(np.linalg.norm(K-K[near],axis=1)/.05)**2)[:,None,None]; X=X*(1-w)+X[near]*w
    if curl: X=X+wave((X-X[:,:1]+K[:,None]).reshape(-1,3),42,3).reshape(X.shape)*curl*np.linspace(0,1,steps+1)[None,:,None]
    hc=bpy.data.hair_curves.new(f'h{i}'); hc.add_curves([steps+1]*N); hc.attributes['position'].data.foreach_set('vector',B(X).astype(np.float32).ravel()) if 'position' in hc.attributes else hc.points.foreach_set('position',B(X).astype(np.float32).ravel())
    ra=hc.attributes.get('radius') or hc.attributes.new('radius','FLOAT','POINT'); ra.data.foreach_set('value',np.tile(rad*(1-np.linspace(0,1,steps+1)**2*.85),N).astype(np.float32))
    col=np.clip(col*(.82+.36*rng.random((N,1))),0,.97); hc.attributes.new('col','FLOAT_COLOR','CURVE').data.foreach_set('color',np.c_[col,np.ones(N)].astype(np.float32).ravel()); hc.materials.append(mat); sc.collection.objects.link(bpy.data.objects.new(f'h{i}',hc))
exec(open(f'{D}/{what}.py').read())
print('hair %.1fs'%(time.time()-T0))
# ── Camera and lamps (directions in model space)
yaw,pitch=.60,.13; d=unit(np.array([-math.sin(yaw),-math.sin(pitch),math.cos(yaw)])); r=unit(np.cross(d,[0,1,0])); u=np.cross(r,d)
c,width,H={'deer':((.17,1.36,0),2.72,W),'sleigh':((-.17,1.27,0),3.0,int(W*.92)),'head':((-.20,2.02,0),1.18,W),'tree':((0,1.425,0),2.28,int(W*1.31))}[what]; c,width,H=eval(os.environ['VIEW']) if 'VIEW' in os.environ else (c,width,H); c=np.array(c)
cam=bpy.data.cameras.new('c'); cam.type='ORTHO'; cam.ortho_scale=width*max(1,H/W); co=bpy.data.objects.new('c',cam); sc.collection.objects.link(co); m=np.eye(4); m[:3,0],m[:3,1],m[:3,2],m[:3,3]=B(r),B(u),B(-d),B(c-d*6); co.matrix_world=Matrix(m.tolist()); sc.camera=co
def lamp(dr,size,watts,col,dist=4.):
    l=bpy.data.lights.new('l','AREA'); l.shape='DISK'; l.size=size; l.energy=watts; l.color=col; o=bpy.data.objects.new('l',l); p=Vector(B(c+unit(np.array(dr))*dist)); o.location=p; o.rotation_euler=(p-Vector(B(c))).to_track_quat('Z','Y').to_euler(); sc.collection.objects.link(o)
lamp((.42,.80,-.72),2.4,430,(1,.90,.78)); lamp((-.95,.25,-.55),3.2,200,(.72,.84,1)); lamp((-.25,.65,.85),1.8,420,(.85,.92,1)); lamp((.9,.3,.6),1.6,170,(1,.82,.62)); lamp((.45,-.45,-.9),3.,110,(1,.93,.86))
w=bpy.data.worlds.new('w'); sc.world=w;  bg=next(x for x in w.node_tree.nodes if x.type=='BACKGROUND'); nt=w.node_tree; tc=nt.nodes.new('ShaderNodeTexCoord'); sp=nt.nodes.new('ShaderNodeSeparateXYZ'); rp=nt.nodes.new('ShaderNodeValToRGB'); mr=nt.nodes.new('ShaderNodeMapRange'); mr.inputs[1].default_value=-1; nt.links.new(tc.outputs['Generated'],sp.inputs[0]); nt.links.new(sp.outputs[2],mr.inputs[0]); nt.links.new(mr.outputs[0],rp.inputs[0]); nt.links.new(rp.outputs[0],bg.inputs[0]); e=rp.color_ramp.elements; e[0].color=(.13,.08,.06,1); e[0].position=.30; e[1].color=(.70,.80,1.,1); e[1].position=.80; k=rp.color_ramp.elements.new(.52); k.color=(.42,.36,.36,1); bg.inputs[1].default_value=.55
if what=='tree' and os.environ.get('LIT','off')!='off': # dusk, so the little lights show
    for o in sc.objects:
        if o.type=='LIGHT' and o.data.type=='AREA': o.data.energy*=.62
    bg.inputs[1].default_value*=.6
sc.render.engine='CYCLES'; p=bpy.context.preferences.addons['cycles'].preferences; p.compute_device_type='METAL'; p.get_devices()
for x in p.devices: x.use=x.type=='METAL'
cy=sc.cycles; cy.device='GPU'; cy.samples=SPP; cy.use_denoising=True; cy.max_bounces=14; cy.transmission_bounces=12; cy.transparent_max_bounces=16; cy.diffuse_bounces=5; sc.cycles_curves.shape='RIBBONS'
sc.render.film_transparent=True; sc.render.resolution_x=W; sc.render.resolution_y=H; sc.render.image_settings.file_format='PNG'; sc.render.image_settings.color_mode='RGBA'; sc.render.filepath=out
sc.view_settings.view_transform='Khronos PBR Neutral'; sc.view_settings.exposure=-.8
sc.name='Santa '+what; (bpy.ops.wm.save_as_mainfile(filepath=arg[5]) if len(arg)>5 else None); bpy.ops.render.render(write_still=True); print('done %.1fs'%(time.time()-T0),sc.view_settings.view_transform)
