import re
src=open(f'{D}/blend.metal').read(); table=lambda k: np.array([[float(x) for x in m] for m in re.findall(r'\{(-?[\d.]+),(-?[\d.]+)\}',re.search(k+r'\[\d+\] = (.*?);',src).group(1))])
hull,track=table('hull'),table('track')
MB=Matrix(((1,0,0,0),(0,0,-1,0),(0,1,0,0),(0,0,0,1))) # model axes → Blender's
def add(data,mat,name):
    data.materials.append(M[mat] if isinstance(mat,int) else mat); o=bpy.data.objects.new(name,data); o.matrix_world=MB; sc.collection.objects.link(o); return o
def tube(P,r,mat=GOLD,cyclic=False,extrude=0,name='trim'):
    P=np.asarray(P,float); r=np.broadcast_to(r,len(P)); c=bpy.data.curves.new(name,'CURVE'); c.dimensions='3D'; c.twist_mode='Z_UP' if extrude else 'MINIMUM'; c.bevel_depth=1 if not extrude else r[0]; c.extrude=extrude; c.bevel_resolution=6; c.use_fill_caps=True
    s=c.splines.new('POLY'); s.points.add(len(P)-1); s.points.foreach_set('co',np.c_[P,np.ones(len(P))].astype(np.float32).ravel()); s.points.foreach_set('radius',(np.ones(len(P)) if extrude else r).astype(np.float32)); s.use_cyclic_u=cyclic; s.use_smooth=True; return add(c,mat,name)
def mesh(P,Q,mat,name,solid=0,bevel=0):
    m=bpy.data.meshes.new(name); m.from_pydata([tuple(map(float,p)) for p in P],[],[tuple(map(int,q)) for q in Q]); m.shade_smooth(); o=add(m,mat,name)
    if solid: x=o.modifiers.new('s','SOLIDIFY'); x.thickness=solid; x.offset=0
    if bevel: x=o.modifiers.new('b','BEVEL'); x.width=bevel; x.segments=5
    return o
def grid(f,nu,nv,mat,name,**k):
    P=[f(u,v) for v in np.linspace(0,1,nv) for u in np.linspace(0,1,nu)]; return mesh(P,[(j*nu+i,j*nu+i+1,(j+1)*nu+i+1,(j+1)*nu+i) for j in range(nv-1) for i in range(nu-1)],mat,name,**k)
def ball(p,r,mat=GOLD,squash=(1,1,1)): return grid(lambda u,v: np.array(p)+r*np.array(squash)*np.array([math.sin(math.pi*v)*math.cos(2*math.pi*u),math.cos(math.pi*v),math.sin(math.pi*v)*math.sin(2*math.pi*u)]),28,16,mat,'bead')
# ── Scrollwork: strokes whose curvature tightens as they go, ending in a bead
def scroll(p,heading,L,a,b,n=90):
    s=np.linspace(0,1,n); t=heading+a*s+b*s**3; d=np.stack([np.cos(t),np.sin(t)],1)*L/n; return np.array(p)+np.vstack([[0,0],np.cumsum(d,0)[:-1]])
def spray(place,S,fat=1.,boss=True,full=True): # place(u,v,h) puts a flat drawing onto a surface, h above it
    def stroke(P,r0,r1,bead=0.,h=.0):
        for sg in (1,-1):
            Q=np.array([place(sg*x*S,y*S,h*S) for x,y in P]); t=np.linspace(0,1,len(P)); tube(Q,S*fat*(r0+(r1-r0)*t)*np.minimum(1,.35+t*8)); 
            if bead: ball(Q[-1],S*fat*bead)
    def leaf(p,ang,L,w,h=.0,both=True):
        t=np.linspace(0,1,24); bend=.25*(t-t**2)*L
        for sg in ((1,-1) if both else (1,)):
            Q=[place(sg*(p[0]+math.cos(ang)*L*x-math.sin(ang)*y)*S,(p[1]+math.sin(ang)*L*x+math.cos(ang)*y)*S,h*S) for x,y in zip(t,bend if both else 0*t)]; tube(Q,S*fat*w*(np.sin(math.pi*np.minimum(1,t*.94+.05))**.8)+1e-4,name='leaf')
    if full is None: # a slim spray for narrow panels
        tube([place(0,y*S,0) for y in np.linspace(-.62,.30,30)],S*fat*np.linspace(.012,.026,30))
        stroke(scroll((.01,-.22),1.20,.46,-.3,-8.0),.024,.011,.026); stroke(scroll((.01,-.46),1.15,.34,-.3,-8.0),.020,.010,.022)
        leaf((0,.20),1.571,.42,.044,.02,False); leaf((.01,.20),1.27,.34,.036,.01); leaf((.01,.14),1.02,.24,.028); leaf((0,-.56),-1.571,.22,.028,.01,False)
        ball(place(0,.06*S,.02*S),S*fat*.062); ball(place(0,.06*S,.066*S),S*fat*.038,ruby); return
    stroke(scroll((.02,-.30),1.15,1.30,-.5,-8.2),.036,.016,.040); stroke(scroll((.02,-.18),-.25,.95,.5,8.0),.032,.014,.036)
    if full: stroke(scroll((.02,.08),1.05,.80,-.3,-8.4),.028,.013,.033); stroke(scroll((.02,-.42),-.9,.62,.4,8.0),.024,.012,.028)
    tube([place(0,y*S,0) for y in np.linspace(-.44,.18,30)],S*fat*np.linspace(.022,.034,30))
    for a_,L,w in ((1.571,.42,.045),): leaf((0,.14),a_,L,w,.02,False)
    leaf((.015,.16),1.18,.34,.038,.01); leaf((.03,.13),.80,.26,.032); leaf((.012,-.26),.18,.24,.026); leaf((0,-.36),-1.571,.28,.034,.01,False)
    if boss: ball(place(0,-.02*S,.02*S),S*fat*.075); ball(place(0,-.02*S,.075*S),S*fat*.045,ruby)
ruby=principled('ruby',(.55,.004,.02),Roughness=.05,Coat_Weight=1.,Transmission_Weight=.3)[0]
def offset(P,d,keep=.96):
    t=unit(np.roll(P,-1,0)-np.roll(P,1,0)); nrm=np.stack([-t[:,1],t[:,0]],1); area=.5*np.sum(P[:,0]*np.roll(P[:,1],-1)-np.roll(P[:,0],-1)*P[:,1]); Q=P+nrm*d*(1 if area>0 else -1); near=np.linalg.norm(Q[:,None]-P[None],axis=2).min(1); return Q[near>d*keep]
def inside(P):
    a,b=hull,np.roll(hull,-1,0); x,y=P[:,None,0],P[:,None,1]; c=((a[None,:,1]>y)!=(b[None,:,1]>y))&(x<(b[None,:,0]-a[None,:,0])*(y-a[None,:,1])/(b[None,:,1]-a[None,:,1]+1e-12)+a[None,:,0]); return c.sum(1)%2==1
def clearance(P): return np.linalg.norm(P[:,None]-hull[None],axis=2).min(1)*np.where(inside(P),1,-1)
_X,_Y=np.meshgrid(np.arange(-1.2,1.0,.01),np.arange(.35,1.7,.01),indexing='ij'); FIELD=clearance(np.c_[_X.ravel(),_Y.ravel()]).reshape(_X.shape)
def fit(x0,x1,y0,y1,tilts,fat,full,gap=.084):
    global tube,ball; rec=[]; keep=(tube,ball); tube=lambda P,r,*a,**k: rec.extend((p[0],p[1],q) for p,q in zip(np.asarray(P)[::3],np.broadcast_to(r,len(P))[::3])); ball=lambda p,r,*a,**k: rec.append((p[0],p[1],r))
    spray(lambda u,v,h:(u,v,h),1.,fat,True,full); tube,ball=keep; R=np.array(rec); best=(0,)
    for t in tilts:
        c,s_=math.cos(t),math.sin(t); U=np.c_[c*R[:,0]-s_*R[:,1],s_*R[:,0]+c*R[:,1]]
        for cx in np.arange(x0,x1,.01):
            for cy in np.arange(y0,y1,.01):
                S=best[0]+.004
                while True:
                    P=U*S+[cx,cy]; i=np.clip(np.round((P-[-1.2,.35])/.01).astype(int),0,[219,134])
                    if (FIELD[i[:,0],i[:,1]]-R[:,2]*S).min()<gap: break
                    best=(S,cx,cy,t); S+=.004
    print('carving fits: size %.3f at %.2f %.2f, tilt %.2f'%best); return best
z3=lambda P,z: np.c_[P,np.full(len(P),z)]
REAR=fit(-.95,-.60,.70,1.10,(0,.1,.2,.3,.4),1.12,True); FRONT=fit(.60,.84,.62,1.0,(-.1,0,.1,.2,.3,.4),1.25,None,.078)
for sg in (1,-1):
    c=bpy.data.curves.new('side','CURVE'); c.dimensions='2D'; c.fill_mode='BOTH'; c.extrude=.012; c.bevel_depth=.006; s=c.splines.new('POLY'); p=offset(hull,.008); s.points.add(len(p)-1); s.points.foreach_set('co',np.c_[p,np.zeros(len(p)),np.ones(len(p))].astype(np.float32).ravel()); s.use_cyclic_u=True; o=add(c,LACQUER,'side'); o.matrix_world=MB@Matrix.Translation((0,0,sg*.452))
    tube(z3(hull,sg*.468),.027,cyclic=True); tube(z3(offset(hull,.062),sg*.470),.0075,cyclic=True); 
    # Carved sprays on the panel, and a vine along the bottom
    def side(cx,cy,tilt,sg=sg): return lambda u,v,h: (cx+math.cos(tilt)*u-math.sin(tilt)*v,cy+math.sin(tilt)*u+math.cos(tilt)*v,sg*(.472+h))
    spray(side(*REAR[1:]),REAR[0],1.12); spray(side(*FRONT[1:]),FRONT[0],1.25,full=None)
    ln=offset(hull,.062); mid=ln[(ln[:,0]>-.4)&(ln[:,0]<.5)]; ym=np.interp(mid[:,0],[-.4,.5],[.52,.52]); up_,dn=mid[(mid[:,1]>ym)],mid[(mid[:,1]<=ym)] # one gem, clasping the two border lines where they come closest
    gap=np.linalg.norm(up_[:,None]-dn[None],axis=2); iu,id_=np.unravel_index(gap.argmin(),gap.shape); gx,gy=(up_[iu]+dn[id_])/2; gr=gap.min()/2+.006
    ball((gx,gy,sg*.474),gr,GOLD,(1,1,.75)); ball((gx,gy,sg*(.474+gr*.55)),gr*.55,ruby)
    if sg>0: print('gem at %.3f %.3f, lines %.3f apart'%(gx,gy,gap.min()))
    # Rolled ends
    def roll(cx,cy,R,a0,turn,w): # grows out of the rail, then winds in to a bead
        t=np.linspace(0,1,160); a=a0+turn*t; away=np.abs(np.angle(np.exp(1j*(np.arctan2(hull[:,1]-cy,hull[:,0]-cx)-a0))))+(np.linalg.norm(hull-[cx,cy],axis=1)>.2)*9; k=hull[np.argmin(away)]; R0=np.linalg.norm(k-[cx,cy]); e=ss(0,.16,t); rr=(R0*(1-e)+R*e)*(1-.86*t)
        tube(np.c_[cx+rr*np.cos(a),cy+rr*np.sin(a),sg*(.468+.017*e)],w*(1-.45*t)*(.30+.70*ss(0,.10,t))); ball((cx,cy,sg*.490),w*1.5)
    roll(.800,1.105,.108,-.35,10.5,.025); roll(-1.015,1.590,.112,3.4,-10.5,.026)
# Hull wrapped across, with rolls at each end
st=hull[4:88]
grid(lambda u,v: (*(st[min(int(v*(len(st)-1)),len(st)-1)]*np.array([.992,1.004])),(u-.5)*.905),12,len(st),LACQUER,'wrap',solid=.018)
bar=lambda x,y,r,mat,w=.455: tube([(x,y,z) for z in np.linspace(-w,w,30)],r,mat)
bar(.800,1.105,.098,LACQUER); bar(-1.015,1.590,.100,VELVET); bar(.895,1.03,.014,GOLD); bar(.80,1.205,.010,GOLD)
fr=hull[56:86]; fr=fr[np.argsort(fr[:,1])]
def front(cy): return lambda u,v,h: (np.interp(cy+v,fr[:,1],fr[:,0])+.012+h,cy+v,u)
spray(front(.800),.50); 
for z in (-.40,.40):
    tube([front(.80)(z,v,.004) for v in np.linspace(-.27,.17,40)],.008*np.minimum(1,.3+np.minimum(np.linspace(0,1,40),np.linspace(1,0,40))*12)); ball(front(.80)(z,.185,.004),.014); ball(front(.80)(z,-.285,.004),.014)
for z in np.linspace(-.36,.36,9): ball(front(1.03)(z,0,.004),.014)
# Crest
crest=lambda u,v,h: (-1.045+h-.12*v,1.86+v,u); spray(crest,.62,1.15)
for sg in (1,-1):
    P=scroll((sg*.05,-.10),(0 if sg>0 else math.pi),.62,-.35*sg,-8.6*sg); tube([crest(u,v,0) for u,v in P],np.linspace(.030,.014,len(P))); ball(crest(*P[-1],0),.030); ball((-1.03,1.715,sg*.40),.040); ball((-1.03,1.770,sg*.40),.020)
bar(-1.03,1.700,.026,GOLD,.44)
# Buttoned velvet
SL=.80; t_=np.array([-.36,.76])/.841; n_=np.array([.904,.428]); A,C=.235,.27
def back(u,v):
    z=(u-.5)*.86; s=v*SL; a,b=z/A,s/C; pf=(abs(math.sin(math.pi*(a+b)))*abs(math.sin(math.pi*(a-b))))**.42; ed=min(1,min(u,1-u)*14)**.5*min(1,min(v,1-v)*12)**.5; q=np.array([-.585,.885])+t_*s+n_*(.035+.085*pf)*ed; return (q[0],q[1],z)
grid(back,190,170,VELVET,'back',solid=.004)
for i in range(-8,9):
    for j in range(-8,9):
        a,b=(i+j)/2,(i-j)/2; z,s=a*A,b*C
        if abs(z)<.40 and .04<s<SL-.04: q=np.array([-.585,.885])+t_*s+n_*.045; ball((q[0],q[1],z),.017,GOLD)
def cushion(u,v): # one closed, puffed pad
    a,b=2*math.pi*u,math.pi*(v-.5); e=lambda c,k: math.copysign(abs(c)**k,c); return (-.33+.37*e(math.cos(b),.35)*e(math.cos(a),.35),.835+.10*e(math.sin(b),.6),.40*e(math.cos(b),.35)*e(math.sin(a),.35))
grid(cushion,120,50,VELVET,'cushion'); tube([(-.33+.372*math.copysign(abs(math.cos(a))**.35,math.cos(a)),.835,.402*math.copysign(abs(math.sin(a))**.35,math.sin(a))) for a in np.linspace(0,2*math.pi,160,endpoint=False)],.012,GOLD,cyclic=True)
# Runners on turned legs, braced with scrolls
for sg in (1,-1):
    z=sg*.385; tube(z3(track,z),.020,extrude=.026,name='runner'); ball((*track[-1],z),.050,squash=(1,1,.8)); ball((*track[-1],z+sg*.040),.022,ruby); ball((*track[0],z),.040)
    for x in (-.80,-.36,.08,.52):
        t=np.linspace(0,1,40); r=.017+.013*np.exp(-((t-.5)/.10)**2)+.008*np.exp(-((t-.36)/.03)**2)+.008*np.exp(-((t-.64)/.03)**2)+.014*np.exp(-(t/.07)**2)+.016*np.exp(-((t-1)/.10)**2); tube([(x-.05+.09*k,.07+.39*k,z) for k in t],r,name='leg')
    for x in (-.58,-.14,.30):
        for d in (1,-1): P=scroll((x+.012*d,.425),(-.5 if d>0 else math.pi+.5),.30,-.4*d,-7.2*d); tube(z3(P,z),np.linspace(.013,.007,len(P))); ball((*P[-1],z),.014)
bar(1.02,.36,.020,GOLD,.385); bar(-1.52,.352,.018,GOLD,.385); bar(-.40,.27,.014,GOLD,.385); bar(.48,.27,.014,GOLD,.385)
b=[(x,y,z) for x in (-1.66,-1.0) for y in (.405,.440) for z in (-.37,.37)]; mesh(b,[(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)],LACQUER,'shelf',bevel=.012)
tube([(-1.66,.422,-.37),(-1.0,.422,-.37)],.012); tube([(-1.66,.422,.37),(-1.0,.422,.37)],.012); bar(-1.66,.422,.014,GOLD,.37)
print('sleigh %.1fs'%(time.time()-T0))
# Presents heaped in the sack, with ribbons and bows, and candy canes
def present(c,h,turn,tilt,paper,rib=RIBBON):
    m=MB@Matrix.Translation(c)@Matrix.Rotation(turn,4,'Y')@Matrix.Rotation(tilt,4,'Z')
    def put(o): o.matrix_world=m; return o
    def cube(b,mat,bev): p=[(x*b[0],y*b[1],z*b[2]) for x in (-1,1) for y in (-1,1) for z in (-1,1)]; return put(mesh(p,[(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)],mat,'present',bevel=bev))
    x,y,z=h; cube(h,paper,.010); cube((x*.17,y+.004,z+.004),rib,.004); cube((x+.004,y+.004,z*.17),rib,.004); q=min(x,z)
    for a in (.4,1.97,3.54,5.11): # loops of the bow
        t=np.linspace(0,1,40); l=q*.95; u=l*np.sin(math.pi*t)*(.55+.45*np.sin(math.pi*t)); v=y+.012+l*.62*np.sin(math.pi*t)*np.sin(math.pi*np.clip(t,0,1)*.5+.2); w=l*.30*(t-.5)*np.sin(math.pi*t)
        c_,s_=math.cos(a),math.sin(a)
        put(grid(lambda i,j: (lambda k,e: (u[k]*c_-(e*q*.20*math.sin(math.pi*t[k])**.5)*s_,v[k]+.0*w[k]+.05*q*math.cos(6.28*t[k]),u[k]*s_+(e*q*.20*math.sin(math.pi*t[k])**.5)*c_))(int(j*39),i*2-1),7,40,rib,'bow',solid=.004))
    put(ball((0,y+.018,0),q*.17,rib))
def cane(base,H,R,r,lean,turn): # striped sugar
    t=np.linspace(0,1,150); st=H/(H+math.pi*R); s=t*(H+math.pi*R); a=np.maximum(0,(s-H)/R); X=np.where(s<H,0,R*(1-np.cos(a))); Y=np.where(s<H,s,H+R*np.sin(a)); dx=np.where(s<H,0,np.sin(a)); dy=np.where(s<H,1,np.cos(a))
    def f(u,v): k=int(v*149); b=2*math.pi*u; e=r*min(1,(min(k,149-k)/3+.05))**.5; return (X[k]+e*math.cos(b)*dy[k],Y[k]-e*math.cos(b)*dx[k],e*math.sin(b))
    o=grid(f,33,150,sugar,'cane'); o.matrix_world=MB@Matrix.Translation(base)@Matrix.Rotation(turn,4,'Y')@Matrix.Rotation(lean,4,'Z')
    c=[(.62,.006,.012,1) if ((u/32+s[j]/(r*7.5))%1)<.45 else (.86,.84,.80,1) for j in range(150) for u in range(33)]; o.data.attributes.new('col','FLOAT_COLOR','POINT').data.foreach_set('color',np.array(c,np.float32).ravel())
sugar=principled('sugar',Roughness=.18,Coat_Weight=.8,Subsurface_Weight=.15,Subsurface_Scale=.02)[0]
white_=principled('white paper',(.80,.77,.72),Roughness=.35,Coat_Weight=.3)[0]; satin=principled('red satin',(.45,.004,.012),Roughness=.32,Sheen_Weight=.5)[0]
present((-1.350,1.345,-.120),(.095,.190,.095),.35,.05,GIFT); present((-1.525,1.370,-.090),(.082,.215,.090),-.25,-.08,GIFT2); present((-1.420,1.400,.120),(.130,.250,.110),.15,.02,white_,satin); present((-1.415,1.690,-.110),(.112,.088,.112),.75,.06,GIFT3)
cane((-1.560,1.18,-.200),.64,.070,.024,.13,2.7)
F,lo,n,vox,model=bake(1,.005,(-1.85,.40,-.55),(-.80,1.35,.50),[SACK]); surfaces()
F,lo,n,vox,model=bake(2,.005,(-.95,.44,-.74),(.75,2.70,.74),[GOLD,COAT,WHITEFUR,SKIN,BLACK,BEARD,GLOVE,BEAD,MOUTH,BOOT]); surfaces()
mesh([(x,y,z) for x in (.040,.094) for y in (1.180,1.296) for z in (-.074,.074)],[(0,1,3,2),(4,6,7,5),(0,4,5,1),(2,3,7,6),(0,2,6,4),(1,5,7,3)],BLACK,'belt plate',bevel=.008); tube([(.104,1.238,z) for z in np.linspace(-.080,.012,12)],.010,GOLD)
exec(open(f'{D}/santa.py').read())

for x in (-1.66,-1.0):
    for z in (-.37,.37): ball((x,.422,z),.019)
