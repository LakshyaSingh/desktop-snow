# glow.py <lit.png> <out.png>: a soft bloom round whatever shines, also outside the tree's outline
import sys,subprocess,numpy as np
a,o=sys.argv[1:3]; w,h=map(int,subprocess.check_output(['ffprobe','-v','error','-show_entries','stream=width,height','-of','csv=p=0',a]).decode().strip().split(','))
I=np.frombuffer(subprocess.check_output(['ffmpeg','-v','error','-i',a,'-f','rawvideo','-pix_fmt','rgba','-']),np.uint8).reshape(h,w,4)/255.; al=I[...,3:]; P=(I[...,:3]**2.2)*al
hot=np.clip((I[...,0]-.80)/.2,0,1)*np.clip((I[...,0]-I[...,2]-.12)/.3,0,1)*al[...,0]; hot[int(h*.835):]=0; E=np.stack([hot,hot*.52,hot*.16],-1)
def blur(x,s):
    r=int(s*3); k=np.exp(-.5*(np.arange(-r,r+1)/s)**2); k/=k.sum()
    for ax in (0,1): n=x.shape[ax]+2*r; F=np.fft.rfft(x,n,axis=ax)*np.fft.rfft(k,n).reshape([-1 if i==ax else 1 for i in range(3)]); x=np.take(np.fft.irfft(F,n,axis=ax),np.arange(r,r+x.shape[ax]),axis=ax)
    return x
G=np.clip(.55*blur(E,w*.006)+.50*blur(E,w*.018)+.75*blur(E,w*.055),0,None)
edge=np.minimum(np.minimum(np.arange(w),np.arange(w)[::-1])[None,:],np.arange(h)[:,None])/(w*.05); G*=np.clip(edge,0,1)[...,None]
C=1-(1-np.clip(P,0,1))*(1-np.clip(G,0,1)); A=np.maximum(al,1-(1-al)*(1-np.clip(G.max(-1,keepdims=True)**.62,0,1)))
rgb=np.clip(C/np.maximum(A,1e-4),0,1)**(1/2.2); out=(np.concatenate([rgb,A],-1)*255+.5).astype(np.uint8)
subprocess.run(['ffmpeg','-v','error','-y','-f','rawvideo','-pix_fmt','rgba','-s',f'{w}x{h}','-i','-',o],input=out.tobytes(),check=True)
