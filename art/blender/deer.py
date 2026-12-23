# The coat is planted once, on a reference pose, then carried by the legs, neck
# and back as they move, so no strand flickers from one frame to the next.
W2=2*math.pi; REF=.3
LF,LH=(.36,.33,.085),(.36,.37,.09)
def limbs(ph):
    w=ph*W2; st=lambda o: math.sin(w+o); fo=lambda o: max(0.,math.sin(w+o+1.35))
    return [((.34,.92,.105),.28+.70*st(0),.10+1.5*fo(0),LF),((.34,.92,-.105),.28+.70*st(-.75),.10+1.5*fo(-.75),LF),((-.47,.96,.10),.08+.64*st(2.7),.28+.95*fo(2.5),LH),((-.47,.96,-.10),.08+.64*st(2.05),.28+.95*fo(1.85),LH)]
def bones(ph): # per leg: three segments (start, angle, length)
    o=[]
    for hip,a,k,L in limbs(ph):
        p=np.array(hip); an=[a,a-k,a-k+k*.40-.12]; seg=[]
        for x,l in zip(an,L): seg.append((p.copy(),x,l)); p=p+l*np.array([math.sin(x),-math.cos(x),0])
        o.append(seg)
    return o
def bob(p,ph,sg): w=ph*W2; q=p.copy(); x=p[:,0]; q[:,1]+=sg*(.028*np.sin(w+x*1.7)+.035*math.sin(w+.6)*ss(.35,.9,x)); return q
def carry(R,D_,ph): # reference pose → this phase: positions and combing directions
    q=bob(R,REF,-1); A,Bn=bones(REF),bones(ph); dist=[]; tu=[]
    for seg in A:
        for (s,a,l) in seg:
            d=np.array([math.sin(a),-math.cos(a),0]); t=np.clip((q-s)@d/l,0,1); dist.append(np.linalg.norm(q-s-t[:,None]*d*l,axis=1)); tu.append((q-s)@d/l)
    dist=np.array(dist); near=dist.argmin(0); leg=near//3; n=np.arange(len(q)); wt=np.stack([np.exp(-dist[leg*3+k,n]/.012) for k in range(3)],1); wt/=wt.sum(1,keepdims=True)
    up=np.array(tu)[leg*3,n]; body=1-ss(.12,.62,up)*(q[:,1]<.95); body=np.where(dist.min(0)>.20,1,body); body=np.where(near%3>0,np.minimum(body,1-ss(.05,.4,up)),body)
    P=np.zeros_like(q); an=np.zeros(len(q))
    for g in range(4):
        m=leg==g
        for k in range(3):
            (s0,a0,_),(s1,a1,_)=A[g][k],Bn[g][k]; da=(a1-a0+math.pi)%W2-math.pi; c,s=math.cos(da),math.sin(da); v=q[m]-s0; P[m]+=wt[m,k:k+1]*(np.stack([c*v[:,0]-s*v[:,1],s*v[:,0]+c*v[:,1],v[:,2]],1)+s1); an[m]+=wt[m,k]*da
    P=P*(1-body[:,None])+q*body[:,None]; an=an*(1-body); c,s=np.cos(an),np.sin(an); return bob(P,ph,1),np.stack([c*D_[:,0]-s*D_[:,1],s*D_[:,0]+c*D_[:,1],D_[:,2]],1)
box=(0,.005,(-1.40,-.10,-.42),(1.60,2.90,.42),[1,2,3,4,5,6,7])
coat=f'{D}/coat.npz'
if not os.path.exists(coat):
    now,phase=phase,REF; F,lo,n,vox,model=bake(*box); g=vdb.FloatGrid(background=.2); g.copyFromArray(F[FUR]); pts,_,quad=g.convertToPolygons(0.,0.); V[FUR]=(pts*vox+lo,np.asarray(quad)[:,::-1])
    R=roots(FUR,420000); st=np.minimum(sample(F[STRAP],R),sample(F[GOLD],R)); eye=sample(F[EYEBALL],R); nose=sample(F[NOSE],R); hoof=sample(F[HOOF],R)
    k=(st>.004)&(eye>.006)&(nose>.004); R,st,eye,nose,hoof=(a[k] for a in (R,st,eye,nose,hoof))
    x,y,z=R.T; head=ss(1.42,1.56,y+.25*(x-.8))*ss(.62,.74,x); front=(x-.40)*.76-(y-1.12)*.65
    bib=ss(-.02,.08,front)*ss(.36,.48,x)*ss(.78,.90,y)*(1-head); leg=ss(.86,.70,y); tail=ss(-.62,-.68,x)*ss(1.1,1.2,y)
    L=.034+.066*bib+.035*tail-.014*leg-.018*head; L*=ss(.0,.045,eye)*.75+.25; L=np.minimum(L,.010+nose*.35); L=np.minimum(L,.008+st*1.1)*(.55+.45*ss(0,.05,hoof)+.35*ss(.12,.05,hoof)*ss(.01,.03,hoof))
    hd,lg,nk=head[:,None],ss(.90,.72,y)[:,None],ss(.36,.6,x)[:,None]; o=0*x
    v=np.stack([o-1,o-.35,o],1)*(1-nk)+np.stack([o-.45,o-1,o],1)*nk; v=v*(1-lg)+np.array([-.15,-1,0])*lg; v=unit(v*(1-hd)+np.array([-1,.12,0])*hd)+wave(R,7,1)*.10
    np.savez(coat,R=R,L=L,V=v,lift=.32+.25*bib+.3*tail,C=paint(FUR,R)); phase=now; V={}
C=np.load(coat)
F,lo,n,vox,model=bake(*box); surfaces()
P,V_=carry(C['R'],C['V'],phase); f=F[FUR]; off=np.zeros(len(P))
for _ in range(6): d=sample(f,P); off+=np.abs(d); P-=grad(f,P)*np.clip(d,-.03,.03)[:,None]
print('fur left behind: %d of %d; moved to meet the skin: median %.4f, 99%% %.4f'%((np.abs(sample(f,P))>.004).sum(),len(P),np.median(off),np.percentile(off,99)))
clear=np.minimum(np.minimum(sample(F[STRAP],P),sample(F[HOOF],P)),sample(F[GOLD],P)) # nothing grows over the harness
hair(FUR,P,np.where(clear<.002,.002,C['L']),V_,C['lift'],hairmat('fur'),.0013,C['C'],clump=.42,guides=.06,frizz=.10,rest=C['R'])
