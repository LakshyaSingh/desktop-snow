def hs(p):
    h=(p-np.array([-.215,2.005,0]))/1.22; c,s=math.cos(.60),math.sin(.60); a=np.stack([c*h[:,0]-s*h[:,2],h[:,1],s*h[:,0]+c*h[:,2]],-1); c,s=math.cos(.05),math.sin(.05); return np.stack([c*a[:,0]-s*a[:,1],s*a[:,0]+c*a[:,1],a[:,2]],-1)
def back(v): # head-space direction → model space
    c,s=math.cos(.05),math.sin(.05); a=np.stack([c*v[:,0]+s*v[:,1],-s*v[:,0]+c*v[:,1],v[:,2]],-1); c,s=math.cos(.60),math.sin(.60); return np.stack([c*a[:,0]+s*a[:,2],a[:,1],-s*a[:,0]+c*a[:,2]],-1)
white=lambda R: np.tile(np.array([.955,.945,.925]),(len(R),1))
R=roots(WHITEFUR,360000); R=R[np.minimum(sample(F[BLACK],R),sample(F[GOLD],R))>.022] if BLACK in F else R; hair(WHITEFUR,R,np.where((hs(R)[:,0]>.06)&(hs(R)[:,1]>.05),.032,.045),lambda p: wave(p,16,5)+np.array([0,-.10,0]),1.3,hairmat('white fur',.45,.7),.0013,white(R),clump=.65,guides=.03,frizz=.35,curl=.006)
R=roots(BEARD,230000); R=R[sample(F[MOUTH],R)>.010]; h=hs(R); tash=(h[:,1]>-.112)&(h[:,1]<-.015)&(h[:,0]>.085); brow=(h[:,1]>.03)&(h[:,0]>.09)
def flow(p):
    h=hs(p); sg=np.sign(h[:,2]); t=((h[:,1]>-.112)&(h[:,1]<-.015)&(h[:,0]>.085))[:,None]; b=((h[:,1]>.03)&(h[:,0]>.09))[:,None]; o=0*sg
    v=np.where(t,np.stack([o-.25,o-.12,sg],-1),np.where(b,np.stack([o-.2,o+.1,sg],-1),np.stack([o+.05,o-1,o],-1))); return back(v)+wave(p,20,9)*np.where(t|b,.18,.50)
hair(BEARD,R,np.where(brow,.042,np.where(tash,.075*np.clip(np.abs(h[:,2])/.035,.30,1),np.minimum(.125,.015+1.2*np.maximum(sample(F[MOUTH],R),0)+.3*(h[:,1]<-.15)))),flow,np.where(brow,.35,np.where(tash,.28,.24)),hairmat('beard',.32,.5),.0012,white(R),steps=9,clump=.62,guides=.012,frizz=.05,curl=.004)
