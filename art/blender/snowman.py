# A round, cheerful snowman in packed snow, with a plush Santa hat and a striped scarf knitted loop by loop.
# Blender -b --factory-startup -P snowman.py -- <width> <samples> <out.png> [scene.blend]
# Renders two pictures, so he can hop: him in <out.png>, and the mound he stands on in <out>-mound.png.
import bpy, numpy as np, math, os, sys, time
import openvdb as vdb
from mathutils import Vector
arg=sys.argv[sys.argv.index('--')+1:]; W,SPP,out=int(arg[0]),int(arg[1]),arg[2]; T0=time.time(); rng=np.random.default_rng(12); VOX=float(os.environ.get('VOX','.006'))
A=lambda *v: np.array(v,float)
unit=lambda v: v/np.maximum(np.linalg.norm(v,axis=-1,keepdims=True),1e-9)
ss=lambda a,b,x: (lambda t:t*t*(3-2*t))(np.clip((x-a)/(b-a),0,1))
def smin(a,b,k): h=np.clip(.5+.5*(b-a)/k,0,1); return b*(1-h)+a*h-k*h*(1-h)
def noise(p,seed=0): # gradient noise, about -1…1
    p=np.asarray(p,np.float32); i=np.floor(p).astype(np.int64); f=p-i; u=f*f*f*(f*(f*6-15)+10); r=0
    for a in (0,1):
        for b in (0,1):
            for c in (0,1):
                h=((i[...,0]+a)*374761393+(i[...,1]+b)*668265263+(i[...,2]+c)*2147483647+seed*1274126177)&0xffffffff; h=((h^(h>>13))*1274126177)&0xffffffff; h^=h>>16
                g=np.stack([(h&255)/127.5-1,((h>>8)&255)/127.5-1,((h>>16)&255)/127.5-1],-1).astype(np.float32); d=(g*(f-np.array([a,b,c],np.float32))).sum(-1)
                r=r+d*(u[...,0] if a else 1-u[...,0])*(u[...,1] if b else 1-u[...,1])*(u[...,2] if c else 1-u[...,2])
    return r*1.5
def way(az,el): az,el=math.radians(az),math.radians(el); return A(math.sin(az)*math.cos(el),-math.cos(az)*math.cos(el),math.sin(el)) # 0,0 looks at the camera
bpy.ops.wm.read_factory_settings(use_empty=True); sc=bpy.context.scene
# ── Materials
class Mat:
    def __init__(s,name,col=None,**kw):
        s.m=bpy.data.materials.new(name); s.nt=s.m.node_tree; s.b=next(x for x in s.nt.nodes if x.type=='BSDF_PRINCIPLED'); s.tc=s.node('TexCoord').outputs['Object']; s.n=None
        if col is None: a=s.node('Attribute'); a.attribute_name='col'; s.link(a.outputs['Color'],s.b.inputs['Base Color'])
        else: s.b.inputs['Base Color'].default_value=(*col,1)
        for k,v in kw.items(): s.b.inputs[k.replace('_',' ')].default_value=v
    def node(s,k): return s.nt.nodes.new('ShaderNode'+k)
    def link(s,a,b): s.nt.links.new(a,b)
    def tex(s,scale,detail=6,rough=.6): t=s.node('TexNoise'); t.inputs['Scale'].default_value=scale; t.inputs['Detail'].default_value=detail; t.inputs['Roughness'].default_value=rough; s.link(s.tc,t.inputs['Vector']); return t.outputs[0]
    def bump(s,h,strength,dist):
        u=s.node('Bump'); u.inputs['Strength'].default_value=strength; u.inputs['Distance'].default_value=dist; s.link(h,u.inputs['Height'])
        if s.n: s.link(s.n,u.inputs['Normal'])
        s.n=u.outputs[0]; s.link(s.n,s.b.inputs['Normal']); return s
    def ramp(s,h,a,b,x0=.35,x1=.65,to='Base Color'):
        r=s.node('ValToRGB'); e=r.color_ramp.elements; e[0].position,e[1].position=x0,x1; e[0].color=(*a,1); e[1].color=(*b,1); s.link(h,r.inputs[0]); s.link(r.outputs[0],s.b.inputs[to]); return s
def snowmat(name):
    s=Mat(name,(.90,.925,.95),Roughness=.62,Subsurface_Weight=.5,Subsurface_Scale=.011,Subsurface_Radius=(.75,.92,1.),Specular_IOR_Level=.35)
    s.bump(s.tex(60,8,.78),.85,.011).bump(s.tex(230,5,.75),.85,.0042)
    v=s.node('TexVoronoi'); v.inputs['Scale'].default_value=560; s.link(s.tc,v.inputs['Vector']) # a few crystals catch the light
    sep=s.node('SeparateColor'); s.link(v.outputs['Color'],sep.inputs[0]); gt=s.node('Math'); gt.operation='GREATER_THAN'; gt.inputs[1].default_value=.972; s.link(sep.outputs[0],gt.inputs[0])
    nm=s.node('VectorMath'); nm.operation='MULTIPLY_ADD'; nm.inputs[1].default_value=(1.5,1.5,1.5); nm.inputs[2].default_value=(-.75,-.75,-.75); s.link(v.outputs['Color'],nm.inputs[0]); ge=s.node('NewGeometry'); ad=s.node('VectorMath'); s.link(ge.outputs['Normal'],ad.inputs[0]); s.link(nm.outputs[0],ad.inputs[1]); no=s.node('VectorMath'); no.operation='NORMALIZE'; s.link(ad.outputs[0],no.inputs[0])
    gl=s.node('BsdfAnisotropic'); gl.inputs['Roughness'].default_value=.16; s.link(no.outputs[0],gl.inputs['Normal']); s.link(gt.outputs[0],gl.inputs['Color']); mx=s.node('AddShader'); s.link(s.b.outputs[0],mx.inputs[0]); s.link(gl.outputs[0],mx.inputs[1])
    s.link(mx.outputs[0],next(x for x in s.nt.nodes if x.type=='OUTPUT_MATERIAL').inputs['Surface']); return s.m
SNOW=snowmat('snow'); GRAIN=Mat('grain',(.90,.925,.95),Roughness=.7,Specular_IOR_Level=.3,Subsurface_Weight=.25,Subsurface_Scale=.004,Subsurface_Radius=(.8,.95,1.)); GRAIN.bump(GRAIN.tex(260,4,.7),.5,.002)
# ── Meshes
def mesh(name,P,Q,mat,col=None,smooth=True):
    if os.environ.get('CHECK'): print('mesh',name,len(P),'bad',int((~np.isfinite(P)).sum()),'range',np.round(np.nanmin(P,0),2),np.round(np.nanmax(P,0),2),flush=True)
    me=bpy.data.meshes.new(name); Q=np.asarray(Q); k=Q.shape[1]; me.vertices.add(len(P)); me.vertices.foreach_set('co',np.asarray(P,np.float32).ravel()); me.loops.add(Q.size); me.loops.foreach_set('vertex_index',Q.astype(np.int32).ravel()); me.polygons.add(len(Q)); me.polygons.foreach_set('loop_start',np.arange(0,Q.size,k,dtype=np.int32)); me.update(calc_edges=True)
    if smooth: me.shade_smooth()
    if col is not None: me.attributes.new('col','FLOAT_COLOR','POINT').data.foreach_set('color',np.c_[np.broadcast_to(col,(len(P),3)),np.ones(len(P))].astype(np.float32).ravel())
    me.materials.append(mat.m if isinstance(mat,Mat) else mat); o=bpy.data.objects.new(name,me); sc.collection.objects.link(o); return o
def quads(n,m,wrap): # n rings of m points
    i=np.arange(n-1)[:,None]*m; j=np.arange(m if wrap else m-1)[None]; k=(j+1)%m; return np.stack([i+j,i+k,i+m+k,i+m+j],-1).reshape(-1,4)
def ico(d):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=d,radius=1); o=bpy.context.object; me=o.data; v=np.empty(len(me.vertices)*3,np.float32); me.vertices.foreach_get('co',v); t=np.empty(len(me.polygons)*3,np.int32); me.polygons.foreach_get('vertices',t); bpy.data.objects.remove(o); return v.reshape(-1,3),t.reshape(-1,3)
def curves(name,X,rad,col,mat,taper=0.):
    if os.environ.get('CHECK'): print('curves',name,X.shape,'bad',int((~np.isfinite(X)).sum()),'range',np.round(np.nanmin(X,(0,1)),2),np.round(np.nanmax(X,(0,1)),2),'longest',round(float(np.nanmax(np.linalg.norm(np.diff(X,axis=1),axis=2))),3),flush=True)
    N,K,_=X.shape; hc=bpy.data.hair_curves.new(name); hc.add_curves([K]*N); hc.attributes['position'].data.foreach_set('vector',X.astype(np.float32).ravel()); ra=hc.attributes.get('radius') or hc.attributes.new('radius','FLOAT','POINT'); ra.data.foreach_set('value',(np.broadcast_to(rad,(N,1))*(1-np.linspace(0,1,K)**2*taper)).astype(np.float32).ravel())
    hc.attributes.new('col','FLOAT_COLOR','CURVE').data.foreach_set('color',np.c_[np.broadcast_to(col,(N,3)),np.ones(N)].astype(np.float32).ravel()); hc.materials.append(mat.m if isinstance(mat,Mat) else mat); sc.collection.objects.link(bpy.data.objects.new(name,hc))
def polygonise(fn,lo,hi,vox):
    ax=[np.arange(l,h,vox,dtype=np.float32) for l,h in zip(lo,hi)]; F=np.empty([len(a) for a in ax],np.float32)
    for i in range(0,len(ax[0]),24): F[i:i+24]=fn(np.stack(np.meshgrid(ax[0][i:i+24],ax[1],ax[2],indexing='ij'),-1))
    g=vdb.FloatGrid(background=.2); g.copyFromArray(F); p,t,q=g.convertToPolygons(0.,0.); return p*vox+np.array(lo),np.asarray(q)[:,::-1]
def normals(fn,p,e=.004): return unit(np.stack([fn(p+np.eye(3)[k]*e)-fn(p-np.eye(3)[k]*e) for k in range(3)],-1))
# ── The body: rolled balls, patted together. The trodden mound under it is separate
FACE=-13.; HC=A(0,-.02,1.575); HR=.50
def ball(p,c,r): q=(p-c)/np.array(r); k=np.linalg.norm(q,axis=-1); return (k-1)*min(r)
def core(p):
    d=smin(ball(p,A(0,0,.70),(.665,.625,.635)),ball(p,HC,(.555,.515,.49)),.05)
    for x in (-1,1): d=smin(d,ball(p,A(x*.335,-.33,.165),(.235,.27,.165)),.035)
    return d
def mound(p): # with a hollow where each foot stands
    q=np.linalg.norm(p[...,:2]*A(.95,1.),axis=-1)+.05*noise(p*2.6,32); d=(p[...,2]-(.25*(1-ss(.42,1.02,q))-.19))*.8+.016*noise(p*2.3,1)+.011*noise(p*5.1,2)
    for x in (-1,1): d=-smin(-d,ball(p,A(x*.335,-.33,.185),(.235,.27,.165)),.05)
    return d
SEAT=[] # things pressed into the snow: point, radius, depth
def shape(p):
    d=core(p)+.016*noise(p*2.3,1)+.011*noise(p*5.1,2)
    for c,r,k in SEAT: q=np.linalg.norm(p-c,axis=-1)/r; d=d+k*np.exp(-q*q*1.6)-k*.55*np.exp(-((q-1.45)/.38)**2)
    return d
def hit(o,d,fn=None):
    fn=fn or shape; t=np.linspace(1.5,0,3001)[:,None]; v=fn(o+t*d); k=np.argmax(v<0); return o+t[k]*d
eyes=[way(FACE+a*23.5,7.5) for a in (-1,1)]; grin=[way(FACE+a,e) for a,e in ((-26,-7),(-18.5,-12.5),(-9.5,-16),(0,-17.2),(9.5,-16),(18.5,-12.5),(26,-7))]; NOSE=way(FACE,-1)
eyeP=[hit(HC,d) for d in eyes]; grinP=[hit(HC,d) for d in grin]; noseP=hit(HC,NOSE); btnD=[way(-7,0)]*2; btnP=[hit(A(0,0,z),btnD[0]) for z in (.93,.68)]
SH=[A(-.55,-.10,1.02),A(.56,-.10,.98)]; ARM=[unit(A(-1,-.16,.80)),unit(A(1,-.20,-.52))]; armP=[hit(A(0,0,.95),unit(q-A(0,0,.95))) for q in SH]
SEAT+=[(p,.070,.014) for p in eyeP]+[(p,.027,.008) for p in grinP]+[(noseP,.085,.004)]+[(p,.068,.016) for p in btnP]+[(p,.045,.018) for p in armP]
P,Q=polygonise(shape,(-1.13,-1.08,-.06),(1.13,1.08,2.23),VOX); N=normals(shape,P)
def rough(p,seed=0): # crumbly where it was rolled, smoother where hands patted it
    pat=ss(-.25,.45,noise(p*3.1,20+seed)+.35*noise(p*8,21+seed)); a=np.abs(noise(p*13,22+seed)); b=np.abs(noise(p*31,23+seed)); c=np.abs(noise(p*70,24+seed)); pit=ss(.30,.75,noise(p*21,25+seed))
    return (.020*(a-.2)+.0135*(b-.2)+.0078*(c-.2)+.0042*(np.abs(noise(p*140,26+seed))-.2))*(.30+.62*pat)-.010*pit*(.15+pat), pat
h,pat=rough(P); P=P+N*h[:,None]; mesh('body',P,Q,SNOW); print('body',len(P),'%.1fs'%(time.time()-T0))
# Loose crumbs cling to it, and gather where the balls meet and round the foot
def crumbs(name,P,N,weight,count,size):
    V,T=ico(2); k=rng.choice(len(P),count,p=weight/weight.sum()); s=size[0]*(size[1]/size[0])**(rng.random(count)**2.6); S=V[None]*(1+.75*noise(V[None]*1.35+rng.random((count,1,3))*90,5)[...,None]); S=S*(s[:,None]*(.6+.75*rng.random((count,3))))[:,None]
    X=P[k][:,None]+N[k][:,None]*(s*.12)[:,None,None]+S; return mesh(name,X.reshape(-1,3),(T[None]+np.arange(count)[:,None,None]*len(V)).reshape(-1,3),GRAIN)
joint=1.2*ss(.24,.05,P[:,2])*ss(1.0,.75,np.hypot(P[:,0],P[:,1])); up=.35+np.clip(N[:,2],0,1); crumbs('crumbs',P,N,(.02+joint+.30*pat**2)*up*(.04+ss(.05,.45,noise(P*4.3,30)+.5*noise(P*15,31))),62000,(.0012,.0072))
P,Q=polygonise(mound,(-1.13,-1.08,-.15),(1.13,1.08,.16),VOX); N=normals(mound,P); h,pat=rough(P); P=P+N*h[:,None]; far=np.hypot(P[:,0],P[:,1]); up=(P[:,2]>-.03)*np.clip(N[:,2],0,1)
GROUND=[mesh('mound',P,Q,SNOW),crumbs('grit',P,N,up*ss(1.0,.75,far)+1e-9,16000,(.0012,.0072)),crumbs('clods',P,N,up*ss(.98,.7,far)+1e-9,420,(.007,.030))]
# ── Coal, broken along flat faces
coal=Mat('coal',(.017,.016,.017),Roughness=.3,Specular_IOR_Level=.6,Coat_Weight=.45,Coat_Roughness=.12); coal.bump(coal.tex(48,6,.65),.55,.006).bump(coal.tex(190,3),.3,.002).ramp(coal.tex(26),(.22,)*3,(.62,)*3,to='Roughness')
CV,CT=ico(6)
def lump(c,d,r,seed,faces=34):
    g=np.random.default_rng(seed); n=unit(g.normal(size=(faces,3))); w=.80+.20*g.random(faces); den=CV@n.T; t=np.where(den>1e-3,w/np.maximum(den,1e-3),9); R=-np.log(np.exp(-t*26).sum(1))/26; X=CV*R[:,None]*A(1,.95,1.06); X=X*(1+.05*noise(X*4+seed,3)[:,None]+.022*noise(X*11+seed,4)[:,None]); mesh('coal',c+d*r*.18+X*r,CT,coal)
for i,(p,d) in enumerate(zip(eyeP,eyes)): lump(p,d,.066,130+i,150)
for i,(p,d) in enumerate(zip(grinP,grin)): lump(p,d,.0235+.002*(i%2),50+i,80)
for i,p in enumerate(btnP): lump(p,btnD[0],.062,70+i,110)
# ── Carrot
def frames(C): # rotation-minimising
    T=unit(np.gradient(C,axis=0)); u=unit(np.cross(T[0],A(.13,.21,1.) if abs(T[0][2])<.9 else A(1,0,0))); U=[u]
    for t in T[1:]: u=unit(u-t*(u@t)); U.append(u)
    U=np.array(U); return T,U,np.cross(T,U)
def tube(C,R,m,fn=None): T,U,V=frames(C); a=np.linspace(0,2*np.pi,m,endpoint=False); D=np.cos(a)[None,:,None]*U[:,None]+np.sin(a)[None,:,None]*V[:,None]; X=C[:,None]+D*R[:,None,None]; X=X+D*(fn(X,a) if fn else 0); return X,D
n=520; t=np.linspace(0,1,n); L=.40; dr=unit(NOSE+A(-.30,.05,-.02)); side=unit(np.cross(dr,A(0,0,1))); C=noseP-dr*.05+dr*(t*L)[:,None]+A(0,0,-1)*(.022*t**2)[:,None]+side*(.014*np.sin(t*3.4))[:,None]
R=.078*(1-t)**.62*(1-.10*np.sin(t*7))*ss(1.004,.965,t)**.5+.0006; g=np.random.default_rng(4); rings=[(g.random()*.93,g.random()*6.28,.5+1.3*g.random(),.0016+.0032*g.random()) for _ in range(70)]
def carve(X,a):
    r=np.zeros(X.shape[:2])
    for c,ph,ln,dp in rings: da=np.abs((a-ph+np.pi)%(2*np.pi)-np.pi); r-=dp*np.exp(-((t[:,None]-c-.006*np.sin(a*3+ph))/.0042)**2)*ss(ln,ln*.55,da)[None]
    return ((r+.0022*noise(X*32,6))*(R/.056)[:,None]**.6)[...,None]
X,D=tube(C,R,150,carve); dent=carve(X,np.linspace(0,2*np.pi,150,endpoint=False))[...,0]; k=ss(-.0032,.0005,dent)[...,None]; mott=.5+.5*noise(X*24,8)[...,None]; col=(A(.86,.20,.012)*(1-.35*mott)+A(1.,.36,.035)*.35*mott)*(.30+.70*k)*(1-.55*ss(.18,.6,noise(X*np.array([13.,13,13]),34)+.4*noise(X*60,35))[...,None]*A(.55,.75,.9))
carrot=Mat('carrot',Roughness=.58,Subsurface_Weight=.2,Subsurface_Scale=.012,Subsurface_Radius=(1.,.4,.1),Coat_Weight=.05,Coat_Roughness=.4); carrot.bump(carrot.tex(95,8,.72),.45,.0035).bump(carrot.tex(330,4),.35,.0015); mesh('carrot',X.reshape(-1,3),quads(n,150,True),carrot,col.reshape(-1,3))
# ── Twigs
bark=Mat('bark',Roughness=.88,Specular_IOR_Level=.25); bark.bump(bark.tex(85,8,.75),1.,.010); twigX=[]
def twig(p,d,L,r,seed,depth=0):
    g=np.random.default_rng(seed); n=max(int(L/.0022),30); t=np.linspace(0,1,n); w1,w2=unit(np.cross(d,A(.2,1,.1))),None; w2=np.cross(d,w1); kink=lambda s:sum(np.interp(t,np.linspace(0,1,7),np.r_[0,g.normal(size=6)])*s for _ in (0,))
    C=p+d*(t*L)[:,None]+w1*(kink(.030*L)+.05*L*np.sin(t*3+seed))[:,None]+w2*(kink(.026*L))[:,None]+A(0,0,1)*(.05*L*t**2)[:,None]; C=np.stack([np.convolve(np.pad(C[:,k],(n//4,)*2,'edge'),np.ones(n//6+1)/(n//6+1),'same')[n//4:n//4+n] for k in range(3)],1)
    knots=g.random(int(3+L*9)); R=r*(1-.62*t)+sum(r*.20*np.exp(-((t-c)*L/.009)**2) for c in knots); R=R*np.where(t>.985,np.sqrt(np.clip((1-t)/.015,.02,1)),1)
    fn=lambda X,a:(r*(.13*noise(np.stack([np.broadcast_to(a*1.9,X.shape[:2]),np.broadcast_to((t*L*30)[:,None],X.shape[:2]),np.full(X.shape[:2],seed*3.1)],-1),9)+.10*noise(X*95,10)))[...,None]
    X,D=tube(C,R,48,fn); m=noise(X*np.array([38,38,38]),11)[...,None]; c=A(.062,.036,.022)*(1+.7*m)+A(.075,.064,.054)*ss(.05,.6,noise(X*17,12))[...,None]; mesh('twig',X.reshape(-1,3),quads(n,48,True),bark,np.clip(c,.012,1).reshape(-1,3)); twigX.append((C,R))
    T=unit(np.gradient(C,axis=0)); return lambda f:(C[int(f*(n-1))],T[int(f*(n-1))],R[int(f*(n-1))])
def branch(at,f,turn,L,r,seed): # turn: degrees up from its parent
    p,d,_=at(f); up=unit(A(0,0,1)-d*d[2]); c,q=math.cos(math.radians(turn)),math.sin(math.radians(turn)); return twig(p,unit(d*c+up*q+A(0,-.10,0)),L,r,seed)
a=twig(armP[0]-ARM[0]*.10,ARM[0],.635,.033,101); b=branch(a,.60,48,.23,.020,102); branch(a,.78,-38,.17,.016,103); branch(a,.42,-44,.10,.015,105)
a=twig(armP[1]-ARM[1]*.10,ARM[1],.60,.032,111); b=branch(a,.58,52,.22,.020,112); branch(a,.76,-36,.16,.016,113); branch(a,.42,50,.09,.014,115)
# ── Santa hat: plush, slumped to one side, with a fur brim and a pompom
def fuzz(name,P,Q,count,length,rad,col,mat,frizz=.8,steps=4,seed=1,lay=1.1): # short stray fibres
    g=np.random.default_rng(seed); a,b,c,d=(P[Q[:,min(k,Q.shape[1]-1)]] for k in range(4)); nn=np.cross(c-a,d-b); ar=np.linalg.norm(nn,axis=1); k=g.choice(len(Q),count,p=ar/ar.sum()); u,v=g.random((2,count,1)); p=(a[k]*(1-u)+b[k]*u)*(1-v)+(d[k]*(1-u)+c[k]*u)*v; nr=unit(nn[k]); dr=unit(nr+lay*g.normal(size=(count,3))); dr=dr+nr*np.maximum(0,.1-(dr*nr).sum(1,keepdims=True)); L=length*(.4+g.random((count,1))*1.2); X=[p]
    for s in range(steps): dr=unit(dr+frizz*.5*g.normal(size=(count,3))); X.append(X[-1]+dr*L/steps)
    curves(name,np.stack(X,1),rad,np.clip(col*(.7+.6*g.random((count,1))),0,1),mat,.6)
fib=Mat('fibre',Roughness=.9,Specular_IOR_Level=.2); fur=Mat('fur',Roughness=.85,Specular_IOR_Level=.25); FURC=A(.965,.955,.94)
def smooth(K,n,w): t=np.linspace(0,1,n); s_=np.linspace(0,1,len(K)); C=np.stack([np.interp(t,s_,K[:,k]) for k in range(K.shape[1])],1); k=np.ones(w)/w; return np.stack([np.convolve(np.pad(C[:,q],w//2,'reflect',reflect_type='odd'),k,'valid') for q in range(K.shape[1])],1)
K=np.array([(-.01,0,1.84,.458),(.00,.01,1.96,.452),(.03,.01,2.07,.415),(.10,.0,2.145,.360),(.20,-.02,2.135,.335),(.32,-.05,2.085,.300),(.43,-.07,2.015,.235),(.53,-.08,1.94,.155),(.59,-.105,1.82,.105),(.62,-.13,1.71,.062)]); K=smooth(smooth(smooth(K,420,85),420,61),420,41); HL=np.linspace(0,1,420)
def folds(X,a): # soft creases where the cloth bends and slumps
    l=HL[:,None]; bendy=ss(.10,.34,l)*ss(1.02,.7,l); w=noise(np.stack([np.cos(a)[None]*1.1+0*l,np.sin(a)[None]*1.1+0*l,l*7.5+0*a[None]],-1),41); w2=noise(np.stack([np.cos(a)[None]*1.7+0*l,np.sin(a)[None]*1.7+0*l,l*15+0*a[None]],-1),42); ridge=lambda v:1-2.2*np.abs(v)
    return (bendy*(.026*ridge(w)+.012*ridge(w2))*(K[:,3]/.33)[:,None]+.010*noise(X*5,43)+.0022*noise(X*42,44))[...,None]
X,_=tube(K[:,:3],K[:,3],360,folds); HQ=quads(420,360,True); plush=Mat('plush',(.40,.007,.013),Roughness=.9,Sheen_Weight=.7,Sheen_Roughness=.35,Sheen_Tint=(1,.30,.28,1)); plush.bump(plush.tex(130,7,.72),.55,.004); mesh('hat',X.reshape(-1,3),HQ,plush); fuzz('nap',X.reshape(-1,3),HQ,380000,.0085,.00038,A(.44,.010,.016),fib)
def furry(name,P,Q,count,length): mesh(name,P,Q,fur,FURC*.9); fuzz(name+'in',P,Q,count,length*.6,.0007,FURC,fur,.95,5,7,.9); fuzz(name+'out',P,Q,count//2,length,.0006,FURC,fur,.8,6,8,.6)
t=np.linspace(0,2*np.pi,301); BC=np.c_[.492*np.sin(t),-.470*np.cos(t)-.005,1.885-.075*np.sin(t+.25)+.012*np.cos(3*t)]; BR=.092+.008*np.sin(5*t+1)+.006*np.sin(9*t); m=72; q=np.linspace(0,2*np.pi,m,endpoint=False); o=unit(np.c_[np.sin(t),-np.cos(t),0*t]); u=unit(np.c_[0*t,0*t,0*t+1]-o*.22); o=np.cross(np.gradient(BC,axis=0),u); o=unit(o)*np.sign((unit(o)*np.c_[np.sin(t),-np.cos(t),0*t]).sum(1,keepdims=True))
D=np.cos(q)[None,:,None]*u[:,None]*1.12+np.sin(q)[None,:,None]*o[:,None]*.80; X=BC[:,None]+D*BR[:,None,None]; X=X+unit(D)*(.020*noise(X*11,45)+.012*noise(X*24,46))[...,None]; Q3=quads(301,m,True); nn=np.cross(X[1,0]-X[0,0],X[0,1]-X[0,0])@D[0,0]; Q3=Q3 if nn>0 else Q3[:,::-1]; furry('brim',X.reshape(-1,3),Q3,420000,.040)
PV,PT=ico(6); PC=K[-1,:3]+A(.02,-.02,-.075); X=PC+PV*.112*(1+.10*noise(PV*2.6,47)+.07*noise(PV*6,48))[:,None]; furry('pom',X,np.c_[PT,PT[:,2]] if False else PT,190000,.046)
# a dusting along the twigs
for C,R in twigX[:1]+twigX[5:6]:
    k=rng.integers(int(len(C)*.22),int(len(C)*.92),1400); k=k[noise(np.c_[k*.018,k*0,k*0+C[0,0]*9],26)>.12]
    if len(k): BP=C[k]+A(0,0,1)*R[k][:,None]*.9+rng.normal(size=(len(k),3))*A(.004,.005,.003); crumbs('dust',BP,np.tile(A(0,0,1),(len(k),1)),np.ones(len(k)),len(k)*3,(.003,.011))
# ── Scarf: a flattened tube, knitted in loops of three-ply yarn
wool=Mat('wool',Roughness=.92,Specular_IOR_Level=.2,Sheen_Weight=.35,Sheen_Roughness=.5,Sheen_Tint=(1,.45,.42,1)); wool.bump(wool.tex(520,5,.75),.9,.0022); RED,CREAM=A(.40,.007,.013),A(.88,.85,.79); under=Mat('under',(.22,.05,.05),Roughness=1.)
G=1.28 # chunky yarn
def knit(name,C,Wd,Nn,a,b,seed,band=0):
    L=np.r_[0,np.cumsum(np.linalg.norm(np.diff(C,axis=0),axis=1))]; tot=L[-1]; rowh=.0205*G; sw=.0265*G; girth=math.pi*(3*(a+b)-math.sqrt((3*a+b)*(a+3*b))); nc=max(int(round(girth/sw)),6); rows=int(tot/rowh); I=lambda F,l:np.stack([np.interp(l,L,F[:,k]) for k in range(3)],-1)
    qa=np.linspace(0,2*np.pi,2001); qs=np.r_[0,np.cumsum(np.hypot(np.diff(a*np.cos(qa)),np.diff(b*np.sin(qa))))]; even=lambda ph:np.interp(np.mod(ph,2*np.pi),qs/qs[-1]*2*np.pi,qa) # stitches evenly spaced round the tube
    def S(l,ph,off):
        ph=even(ph)
        c,w,n_=I(C,l),unit(I(Wd,l)),unit(I(Nn,l)); cw,sn=np.cos(ph),np.sin(ph); fw,fn=cw,sn; fold=1+.16*noise(np.stack([l*9,cw*1.2+seed,sn*1.2],-1),27); nr=unit(w*(cw/a)[...,None]+n_*(sn/b)[...,None]); return c+w*(a*fw)[...,None]+n_*(b*fn*fold)[...,None]+nr*off[...,None],nr
    K=18; tt=np.linspace(0,2*np.pi*nc,K*nc+1)[None]; j=np.arange(rows)[:,None]; g=np.random.default_rng(seed); wb=.07*noise(np.stack([np.broadcast_to(tt*.35,(rows,tt.shape[1])),np.broadcast_to(j*.8,(rows,tt.shape[1])),np.full((rows,tt.shape[1]),seed*1.3)],-1),28)
    l=np.clip((j+.5+.98*np.cos(tt)+wb)*rowh,0,tot); ph=2*np.pi*(tt/(2*np.pi)+.135*np.sin(2*tt)+wb*.5)/nc; X,nr=S(l,ph,-.0052*G*np.cos(2*tt)+.004*G); T=unit(np.gradient(X,axis=1)); B=np.cross(T,nr); s=np.cumsum(np.r_[0,np.full(tt.shape[1]-1,1.)])/K*2*np.pi*1.55
    mid=(np.arange(rows)+.5)*rowh; col=np.where((np.floor((tot-mid)/band)%2==1)[:,None],CREAM,RED)
    for q in range(3): e=s+q*2.094; curves(f'{name}{q}',X+.0040*G*(nr*np.cos(e)[None,:,None]+B*np.sin(e)[None,:,None]),.0047*G,col*(.93+.14*g.random((rows,1))),wool)
    F=rng.integers(0,rows*X.shape[1],int(rows*nc*85)); p=(X+nr*.0035).reshape(-1,3)[F]; nn=nr.reshape(-1,3)[F]; dr=unit(nn*.8+g.normal(size=p.shape)*.9); pts=[p+nn*.004]; ln=(.0045+.017*g.random((len(p),1))**2.2)
    for _ in range(4): dr=unit(dr+.55*g.normal(size=p.shape)); pts.append(pts[-1]+dr*ln/3)
    curves(name+'fuzz',np.stack(pts,1),  .00036,np.clip(col[F//X.shape[1]]*1.2,0,1),wool,.5)
    lg=np.linspace(0,tot,220)[:,None]*np.ones((1,60)); pg=np.linspace(0,2*np.pi,60,endpoint=False)[None]*np.ones((220,1)); U,_=S(lg,pg,np.full(lg.shape,-.0035)); mesh(name+'under',U.reshape(-1,3),quads(220,60,True),under); return C[-1],unit(Wd[-1]),unit(Nn[-1]),a
def fringe(name,end,n=9,ln=.105,seed=3):
    c,w,nn,a=end; g=np.random.default_rng(seed); X=[]
    for q in np.linspace(-.90,.90,n):
        base=c+w*a*q; lean=w*(.10*q+.06*g.normal())+nn*(.05+.05*g.normal()); m=30
        for _ in range(m*2):
            t=np.linspace(0,1,12)[:,None]; o=g.normal(size=3)*.0062; sp=g.normal(size=3)*.008; tw=g.random()*6.28; X.append(base+A(0,0,.012)+o+(A(0,0,-1)+lean)*ln*(.86+.22*g.random())*t+sp*t**2+.0030*np.c_[np.cos(tw+t*13),np.sin(tw+t*13),t*0]*(1-t*.4))
    X=np.array(X); curves(name,X,.0017,RED*(.8+.4*g.random((len(X),1))),wool,.3)
def ring(R,z,dip,seed,a,b,ph=0):
    t=np.linspace(0,2*np.pi,400); w=.010*np.sin(3*t+seed)+.007*np.sin(5*t+seed*2); C=np.c_[(R+w)*np.sin(t),-(R+w*.7)*np.cos(t),z+dip*np.cos(t+ph)+.008*np.sin(4*t+seed)]; o=np.c_[np.sin(t),-np.cos(t),t*0]; up=unit(np.c_[t*0,t*0,t*0+1]-o*.30); return C,up,unit(o+A(0,0,.30)),a,b,seed
KN=21. # where it is knotted, in degrees
knit('ring',*ring(.478,1.225,-.018,2,.118,.066),band=2*math.pi*.478/18)
def tail(az0,az1,z0,z1,off,a,b,seed,band):
    z=np.linspace(z0,z1,120); az=np.radians(np.linspace(az0,az1,120)); o=np.c_[np.sin(az),-np.cos(az),az*0]; r=[]; m=0
    for k in range(120): q=A(*(hit(A(0,0,z[k]),o[k],core))); m=max(m*.9995,math.hypot(q[0],q[1])+off); r.append(m)
    r=np.convolve(np.pad(np.array(r),12,'edge'),np.ones(25)/25,'valid'); C=o*r[:,None]+np.c_[z*0,z*0,z]; T=unit(np.gradient(C,axis=0)); w=unit(np.cross(T,o)); nn=unit(np.cross(w,T)); nn*=np.sign((nn*o).sum(1,keepdims=True)); return knit(f'tail{seed}',C,w,nn,a,b,seed,band)
fringe('fr',tail(KN,KN+7,1.225,.60,.075,.140,.026,14,.0815),n=6,ln=.125,seed=6)
t=np.linspace(-1.35,1.2,90); o=way(KN,0); C=o*(.478+.066-.085+.115*np.cos(t))[:,None]+A(0,0,1)*(1.232+.135*np.sin(t))[:,None]; nn=unit(o*np.cos(t)[:,None]+A(0,0,1)*np.sin(t)[:,None]); w=np.tile(unit(np.cross(A(0,0,1),o)),(90,1)); knit('knot',C[::-1],w[::-1],nn[::-1],.128,.030,21,.0815)
print('built %.1fs'%(time.time()-T0))
# ── Camera and lamps
H=int(W*1.2); view=eval(os.environ['VIEW']) if 'VIEW' in os.environ else (0.,1.265,2.62) # centre x, z, height
cam=bpy.data.cameras.new('c'); cam.lens=135; cam.sensor_fit='VERTICAL'; cam.sensor_height=24; dist=2.62*135/24; co=bpy.data.objects.new('c',cam); co.location=(0,-dist*math.cos(.055),1.265+dist*math.sin(.055)); co.rotation_euler=(math.pi/2-.055,0,0); sc.collection.objects.link(co); sc.camera=co
if view[2]!=2.62: cam.lens=135*2.62/view[2]; f=cam.lens/24/dist*dist; cam.shift_x=view[0]/view[2]; cam.shift_y=(view[1]-1.265)/view[2]
def lamp(pos,size,watts,col):
    l=bpy.data.lights.new('l','AREA'); l.shape='DISK'; l.size=size; l.energy=watts; l.color=col; o=bpy.data.objects.new('l',l); p=Vector(pos); o.location=p; o.rotation_euler=(p-Vector((0,0,1.2))).to_track_quat('Z','Y').to_euler(); sc.collection.objects.link(o)
lamp((-4.3,-1.9,3.5),.7,285,(1,.93,.85)); lamp((-.6,-4.6,2.6),2.2,62,(.96,.97,1)); lamp((3.9,-2.2,1.8),2.6,66,(.80,.88,1)); lamp((2.4,3.4,3.2),1.4,330,(.70,.84,1)); lamp((-2.6,3.2,1.6),1.4,120,(.78,.88,1)); lamp((3.2,-.6,.7),.8,38,(1,.70,.42)) # the tree's glow
w=bpy.data.worlds.new('w'); sc.world=w; bg=next(x for x in w.node_tree.nodes if x.type=='BACKGROUND'); bg.inputs[0].default_value=(.54,.60,.72,1); bg.inputs[1].default_value=.46
sc.render.engine='CYCLES'; p=bpy.context.preferences.addons['cycles'].preferences; p.compute_device_type='METAL'; p.get_devices()
for x in p.devices: x.use=x.type=='METAL'
cy=sc.cycles; cy.device='GPU'; cy.samples=SPP; cy.use_denoising=True; cy.denoising_prefilter='ACCURATE'; cy.max_bounces=10; cy.diffuse_bounces=6; cy.sample_clamp_indirect=8; sc.cycles_curves.shape=os.environ.get('HAIR','RIBBONS')
sc.render.film_transparent=True; sc.render.resolution_x=W; sc.render.resolution_y=H; sc.render.image_settings.file_format='PNG'; sc.render.image_settings.color_mode='RGBA'; sc.render.image_settings.color_depth='8'; sc.render.filepath=out; sc.view_settings.view_transform='Khronos PBR Neutral'; sc.view_settings.exposure=float(os.environ.get('EV','0'))
if len(arg)>3: bpy.ops.wm.save_as_mainfile(filepath=arg[3],compress=True)
if os.environ.get('CHECK'): sys.exit()
for o in GROUND: o.is_holdout=True # him, with the snow in front of his feet cut away
bpy.ops.render.render(write_still=True)
for o in sc.collection.objects: # the mound, softly in his shade as he hops
    if o.type not in ('LIGHT','CAMERA'): o.is_holdout=False; o.visible_camera=o in GROUND; o.location.z+=0 if o in GROUND else .2
sc.render.filepath=out[:-4]+'-mound.png'; bpy.ops.render.render(write_still=True); print('done %.1fs'%(time.time()-T0))
