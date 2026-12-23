# A snowy fir with glass baubles, a bead garland, fairy lights, a star and presents.
# LIT=off, or 0, 1, 2: the lights are on, with that third of the bulbs brightest.
LIT=os.environ.get('LIT','off'); lit=LIT!='off'
exec(open(f'{D}/sleigh.py').read().split('# ── Scrollwork')[0])
R=np.random.default_rng(12); TOP,LOW,WIDE=2.50,.60,.88
def reach(h): return WIDE*np.clip((TOP-h)/(TOP-LOW),0,1)**.92*(1+.05*np.sin(h*19))+.012
yaw_,pitch_=.60,.13; eye=unit(np.array([math.sin(yaw_),math.sin(pitch_),-math.cos(yaw_)])) # towards the camera
# ── Branches, twigs and needles
segs=[]; wood=[]; tips=[]; crest=[]
n=330
for k in range(n):
    q=(k+.5)/n; h=LOW+(TOP-.05-LOW)*(1-(1-q)**.62)**1.0; a=k*2.399963+R.normal()*.12; L=reach(h)*R.uniform(.86,1.06); dirn=np.array([math.cos(a),0,math.sin(a)]); up=np.array([0,1.,0]); sd=np.cross(up,dirn)
    t=np.linspace(0,1,14)[:,None]; sag=.34*(1-.95*(h-LOW)/(TOP-LOW)); P=np.array([0,h+.10*L,0])+dirn*L*t+up*L*(-sag*t**1.0+.22*t**3)+sd*R.normal()*.05*L*t**2
    wood.append((P,.013*(1-t[:,0]*.8)*(L/.9+.25))); tips.append((P[-1],dirn,L,h)); segs.append(P); crest.append(P)
    m=max(3,int(L/.045))
    for j in range(m):
        s=.18+.80*(j+.5)/m; i=s*13; i0=int(i); b=P[i0]+(P[min(i0+1,13)]-P[i0])*(i-i0); fw=unit(P[min(i0+1,13)]-P[i0]); l=L*.36*(1-s)**.75+.045; l*=R.uniform(.8,1.15)
        for sg in (1,-1):
            d=unit(fw*.72+sd*sg*.75+up*R.normal()*.10); tt=np.linspace(0,1,6)[:,None]; segs.append(b+d*l*tt+fw*l*.18*tt**2+up*l*(-.16*tt+.14*tt**2)); 
def needles(segs,per,length):
    A=np.concatenate([s[:-1] for s in segs]); E=np.concatenate([s[1:] for s in segs]); l=np.linalg.norm(E-A,axis=1); N=int(l.sum()*per); k=R.choice(len(A),N,p=l/l.sum()); u=R.random((N,1)); p=A[k]*(1-u)+E[k]*u; f=unit(E[k]-A[k])
    r=R.normal(size=(N,3)); r[:,1]=r[:,1]*.75+.12; r=unit(r-f*(r*f).sum(1,keepdims=True)); d=unit(f*.62+r*.85); ln=length*R.uniform(.7,1.2,(N,1)); e=p+d*ln+np.array([0,-.004,0]); return np.stack([p,(p+e)/2+f*.002,e],1)
X=needles(segs,900,.052); N=len(X); print('needles',N)
rad=np.hypot(X[:,0,0],X[:,0,2]); edge=np.clip(rad/reach(X[:,0,1]),0,1.1)
base=np.array([.022,.105,.036])*(1-.55*R.random((N,1)))+np.array([.030,.060,.012])*R.random((N,1))**3; base=base*(.35+.85*edge[:,None]**1.6)
frost=(np.clip((X[:,2,1]-X[:,0,1])/.04,0,1)*ss(.62,1.02,edge)*(.35+.65*(wave(X[:,0],5,8)[:,0]>-.1))*R.random(N)**.7)[:,None]; base=base*(1-frost*.75)+np.array([.80,.87,.95])*frost*.75
hc=bpy.data.hair_curves.new('needles'); hc.add_curves([3]*N); hc.points.foreach_set('position',B(X).astype(np.float32).ravel()) if 'position' not in hc.attributes else hc.attributes['position'].data.foreach_set('vector',B(X).astype(np.float32).ravel())
ra=hc.attributes.get('radius') or hc.attributes.new('radius','FLOAT','POINT'); ra.data.foreach_set('value',np.tile([.0030,.0027,.0009],N).astype(np.float32)); hc.attributes.new('col','FLOAT_COLOR','CURVE').data.foreach_set('color',np.c_[base,np.ones(N)].astype(np.float32).ravel())
nm,nt,b=principled('needle',Roughness=.42,Specular_IOR_Level=.4); hc.materials.append(nm); sc.collection.objects.link(bpy.data.objects.new('needles',hc))
bark,nt,b=principled('bark',(.085,.042,.022),Roughness=.9); bump(nt,b,70,.9,.012); dark=principled('inside',(.006,.022,.010),Roughness=1.)[0]
for P,r in wood: tube(P,r,bark)
tube([(0,y,0) for y in np.linspace(-.05,TOP+.05,40)],.085*(1-np.linspace(0,1,40)*.88),bark)
grid(lambda u,v: np.array([math.cos(u*2*math.pi)*reach(LOW+.10+v*(TOP-LOW-.3))*.50,LOW+.10+v*(TOP-LOW-.3),math.sin(u*2*math.pi)*reach(LOW+.10+v*(TOP-LOW-.3))*.50]),40,30,dark,'inside')
# ── Snow: soft lumps that have run together, on the branches and round the foot
def lumps(C,S,vox,name,mat):
    C,S=np.array(C),np.array(S); lo_=(C-S*1.7).min(0); dim=np.ceil(((C+S*1.7).max(0)-lo_)/vox).astype(int)+1; F=np.zeros(dim,np.float32)
    for c,s in zip(C,S):
        a=np.maximum(((c-s*1.6-lo_)/vox).astype(int),0); e=np.minimum(((c+s*1.6-lo_)/vox).astype(int)+2,dim); g=[((np.arange(a[k],e[k])*vox+lo_[k]-c[k])/s[k])**2 for k in range(3)]; q=g[0][:,None,None]+g[1][None,:,None]+g[2][None,None]; F[a[0]:e[0],a[1]:e[1],a[2]:e[2]]+=np.clip(1-q/2.56,0,1)**2
    g=vdb.FloatGrid(background=.35); g.copyFromArray(.35-F); pts,_,quad=g.convertToPolygons(0.,0.); return mesh(pts*vox+lo_,np.asarray(quad)[:,::-1],mat,name)
snow,nt,b=principled('snow',(.88,.92,.97),Roughness=.55,Subsurface_Weight=.5,Subsurface_Scale=.04,Subsurface_Radius=(.7,.9,1.),Sheen_Weight=.25); bump(nt,b,95,.45,.006)
C,S=[],[]
for k,(T,dirn,L,h) in enumerate(tips):
    if R.random()>.60 or h>TOP-.22: continue
    P=crest[k]; a0=R.uniform(.45,.72)
    for s in np.arange(a0,1.0,.035/L):
        i=s*13; i0=int(i); p=P[i0]+(P[min(i0+1,13)]-P[i0])*(i-i0); w=.030+.030*math.sin(math.pi*min(1,(s-a0)/(1-a0)*.9+.08))*min(1,L/.5); C.append(p+np.array([R.normal()*.010,.030,R.normal()*.010])); S.append(np.array([w,w*.52,w])*R.uniform(.8,1.2))
lumps(C,S,.007,'snow',snow)
grid(lambda u,v: np.array([math.cos(u*2*math.pi)*1.04*v**.8,.105*(1-v**2.2)-.03+.018*math.sin(u*2*math.pi*3+1)*v*(1-v)*3+.012*math.sin(v*9+u*12.566),math.sin(u*2*math.pi)*.92*v**.8]),90,40,snow,'mound')
# ── Things that hang on it
def glass(name,col,rough=.10,metal=.85): return principled(name,col,Metallic=metal,Roughness=rough,Coat_Weight=1.,Coat_Roughness=.03)[0]
paints=[glass('red',(.52,.004,.012)),glass('gold ball',(1.,.55,.14),.16,1.),glass('satin red',(.42,.006,.014),.38,.6),glass('pearl',(.88,.84,.78),.22,.25),glass('green ball',(.01,.20,.075),.12)]
spots=[]; tries=0
while tries<9000 and len(spots)<86:
    tries+=1; h=LOW+.02+(TOP-.30-LOW)*(1-math.sqrt(R.random())*1.0); a=R.uniform(0,2*math.pi); p=np.array([math.cos(a),0,math.sin(a)])*(reach(h)*.97+.012)+np.array([0,h-.18*reach(h),0])
    if p[1]>.47 and all(np.linalg.norm(p-q)>.235 for q,_ in spots): spots.append((p,h))
for k,(p,h) in enumerate(spots):
    r=(.058+.022*R.random())*(1.06-.30*(h-LOW)/(TOP-LOW)); ball(p,r,paints[[0,1,3,2,0,1,4][k%7]]); tube([p+[0,r*.93,0],p+[0,r*1.22,0]],r*.24,GOLD); t=np.linspace(0,2*math.pi,14); tube(np.c_[p[0]+np.cos(t)*r*.16,p[1]+r*1.32+np.sin(t)*r*.18,np.full(14,p[2])],r*.035,GOLD)
turns=6.2; s=np.linspace(0,1,2600); hh=.74+(TOP-.90)*s**.93; aa=2*math.pi*turns*s+1.1; G=np.c_[np.cos(aa),np.zeros(len(s)),np.sin(aa)]*(reach(hh)*1.06+.030)[:,None]; G[:,1]=hh-.15*reach(hh)-.045*np.abs(np.sin(aa*2.5))*reach(hh)
run=np.r_[0,np.cumsum(np.linalg.norm(np.diff(G,axis=0),axis=1))]; at=np.arange(0,run[-1],.034); beads=np.stack([np.interp(at,run,G[:,k]) for k in range(3)],1)
def many(P,r,mat,name): # one mesh of small spheres
    u,v=np.meshgrid(np.linspace(0,2*math.pi,13),np.linspace(0,math.pi,9)); S=np.c_[(np.sin(v)*np.cos(u)).ravel(),np.cos(v).ravel(),(np.sin(v)*np.sin(u)).ravel()]; q=np.array([(j*13+i,j*13+i+1,(j+1)*13+i+1,(j+1)*13+i) for j in range(8) for i in range(12)]); mesh((P[:,None]+S*r).reshape(-1,3),(q[None]+np.arange(len(P))[:,None,None]*len(S)).reshape(-1,4),mat,name)
many(beads,.0125,GOLD,'garland')
# ── Fairy lights
nb=330; kk=np.arange(nb); hb=LOW+.03+(TOP-.12-LOW)*(1-(1-(kk+.5)/nb)**.58); ab=kk*2.399963*1.0+.7; Pb=np.c_[np.cos(ab),np.zeros(nb),np.sin(ab)]*(reach(hb)*R.uniform(.90,1.02,nb)+.022)[:,None]; Pb[:,1]=hb-.12*reach(hb)+R.normal(size=nb)*.02
warm=np.array([1.,.50,.15]); clear=principled('bulb',(.95,.80,.55),Roughness=.08,Coat_Weight=1.,Specular_IOR_Level=.8)[0]
for g in range(3):
    P=Pb[kk%3==g]
    if not lit: many(P,.0135,clear,'bulbs'); continue
    f=1.7 if g==int(LIT) else .62
    many(P,.0150,principled(f'glow{g}',(1,.8,.5),Emission_Color=(1.,.44,.08,1),Emission_Strength=5.*f)[0],'bulbs')
    for p in P: l=bpy.data.lights.new('b','POINT'); l.energy=.85*f; l.color=warm; l.shadow_soft_size=.016; o=bpy.data.objects.new('b',l); o.location=Vector(B(p+unit(p*[1,0,1])*.022)); sc.collection.objects.link(o)
# ── The star
front=eye*np.array([1,0,1]); front=unit(front); side_=np.cross([0,1.,0],front); c0=np.array([0,TOP+.15,0]); pts=[]
for i in range(10): r=.185 if i%2==0 else .078; a=math.pi/2+i*math.pi/5; pts.append(c0+side_*math.cos(a)*r+np.array([0,1,0])*math.sin(a)*r)
sm=principled('star',(1.,.62,.20),Metallic=1.,Roughness=.18,**(dict(Emission_Color=(1.,.60,.20,1),Emission_Strength=.75) if lit else {}))[0]
P=pts+[c0+front*.062,c0-front*.062]; o=mesh(P,[(i,(i+1)%10,10) for i in range(10)]+[((i+1)%10,i,11) for i in range(10)],sm,'star',bevel=.005); o.data.shade_flat(); tube([(0,TOP-.06,0),(0,TOP+.08,0)],[.020,.014],GOLD)
if lit: l=bpy.data.lights.new('s','POINT'); l.energy=7; l.color=(1.,.66,.30); l.shadow_soft_size=.1; o=bpy.data.objects.new('s',l); o.location=Vector(B(c0+front*.16)); sc.collection.objects.link(o)
# ── Presents
for i_ in (GIFT,GIFT2,GIFT3): b=next(x for x in M[i_].node_tree.nodes if x.type=='BSDF_PRINCIPLED'); b.inputs['Roughness'].default_value=.55; b.inputs['Coat Weight'].default_value=.12
cream=principled('cream paper',(.78,.70,.58),Roughness=.35,Coat_Weight=.3)[0]; satin=principled('red ribbon',(.50,.006,.016),Roughness=.32,Coat_Weight=.3,Sheen_Weight=.4)[0]
def present(x,z,w,h,d,turn,paper,rib):
    y0=.045; ca,sa=math.cos(turn),math.sin(turn); T=lambda p:(x+ca*p[0]-sa*p[2],y0+p[1],z+sa*p[0]+ca*p[2])
    def box(a,b_,c_,y,mat,bev): 
        V_=[T((sx*a/2,y[0] if sy<0 else y[1],sz*c_/2)) for sx in (-1,1) for sy in (-1,1) for sz in (-1,1)]; m=mesh(V_,[(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)],mat,'present',bevel=bev); m.data.shade_flat()
    box(w,h,d,(0,h),paper,.010); rw=min(w,d)*.17; box(rw,h,d+.010,(0,h+.005),rib,.003); box(w+.010,h,rw,(0,h+.0055),rib,.003)
    for a in (.55,2.6,3.7,5.7): # a bow of four loops
        t=np.linspace(0,1,22); l=min(w,d)*.34; X_=l*np.sin(math.pi*t)**.8*1.0; Y=l*.55*np.sin(2*math.pi*t)*-.55+l*.26*np.sin(math.pi*t); c_,s_=math.cos(a),math.sin(a)
        rwid=rw*.36; PP=[T((c_*X_[i]-s_*e*rwid,h+.012+max(0,Y[i]+.012),s_*X_[i]+c_*e*rwid)) for e in (-1,1) for i in range(22)]; mesh(PP,[(i,i+1,23+i,22+i) for i in range(21)],rib,'bow',solid=.004)
    ball(T((0,h+.022,0)),rw*.36,rib,(1,.8,1))
vis=lambda along,near:(side_*along+front*near) # placed as the camera sees them
for al,ne,w,h,d,tn,pa,ri in [(-.52,.52,.34,.26,.30,.35,GIFT3,RIBBON),(-.10,.74,.27,.17,.25,-.25,cream,satin),(.36,.62,.30,.31,.28,.9,GIFT,RIBBON),(.74,.36,.24,.19,.24,.2,GIFT2,RIBBON),(-.84,.24,.22,.17,.22,.8,cream,satin),(.12,.52,.2,.27,.2,.5,GIFT3,RIBBON)]:
    q=vis(al,ne); present(q[0],q[2],w,h,d,tn,pa,ri)
