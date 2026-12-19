import os, sys, time, select, termios, re, argparse
p=argparse.ArgumentParser()
p.add_argument('--dev', default='/dev/ttyACM0')
p.add_argument('--wait', type=float, default=3.0)
p.add_argument('cmd')
a=p.parse_args()
fd=os.open(a.dev, os.O_RDWR|os.O_NOCTTY|os.O_NONBLOCK)
attrs=termios.tcgetattr(fd)
attrs[0]=0; attrs[1]=0; attrs[2]=termios.CS8|termios.CREAD|termios.CLOCAL; attrs[3]=0
attrs[4]=termios.B115200; attrs[5]=termios.B115200
attrs[6][termios.VMIN]=0; attrs[6][termios.VTIME]=0
termios.tcsetattr(fd, termios.TCSANOW, attrs)
while True:
    r,_,_=select.select([fd],[],[],0.1)
    if not r: break
    try: os.read(fd,4096)
    except BlockingIOError: break
os.write(fd, (a.cmd+'\n').encode())
buf=b''; end=time.time()+a.wait
while time.time()<end:
    r,_,_=select.select([fd],[],[],0.2)
    if r:
        try: chunk=os.read(fd,4096)
        except BlockingIOError: continue
        if not chunk: break
        buf+=chunk
os.close(fd)
txt=buf.decode('utf-8','replace')
txt=re.sub(r'\x1b\[[0-9;?]*[a-zA-Z]','',txt).replace('\r','')
print(txt)
