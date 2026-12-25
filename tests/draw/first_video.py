# In the terminal: an image is shown, and then the first video beside it. CLIP (H.264) is made if it is not there.
import base64, os, struct, subprocess, sys, time
clip = sys.argv[1]
if not os.path.exists(clip):
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-f', 'lavfi', '-i', 'testsrc=s=160x90:r=30', '-t', '1', '-c:v', 'libx264', '-tune', 'zerolatency',
                    '-profile:v', 'baseline', '-pix_fmt', 'yuv420p', '-x264-params', 'aud=1:slices=1:sliced-threads=0', clip], check=True)
pictures = [b'\0\0\0\1\x09' + p for p in open(clip, 'rb').read().split(b'\0\0\0\1\x09')[1:]]
def apc(head, data=b''): return b'\x1b_G' + head + (b';' + base64.b64encode(data) if data else b'') + b'\x1b\\'
def put(b): sys.stdout.buffer.write(b); sys.stdout.buffer.flush()
put(b'\x1b[2J' + apc(b'a=t,i=90,f=24,s=20,v=20,q=2', bytes([200, 30, 30]) * 400) + b'\x1b[3;3H' + apc(b'a=p,i=90,p=1,c=10,r=5,z=-1,C=1,q=2'))
time.sleep(0.5)
put(apc(b'a=v,i=1,k=o,q=2', b'video=h264 width=160 height=90 live=1 prebuffer=0') + b'\x1b[3;20H' + apc(b'a=p,i=1,p=1,c=20,r=6,C=1,q=2'))
for k, p in enumerate(pictures):
    put(apc(b'a=v,i=1,k=d,q=2', struct.pack('>BBq', 0, k == 0, int(k * 1e6 / 30)) + p))
    time.sleep(1 / 30)
put(b'\x1b[20;1Hdone')
time.sleep(60)
