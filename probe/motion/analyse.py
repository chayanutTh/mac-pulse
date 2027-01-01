# Copyright (C) 2027 chayanutTh
# SPDX-License-Identifier: GPL-3.0-only
import sys, statistics as st
def wrap(d,m): return d-m*round(d/m)
rows=[list(map(float,l.split(','))) for l in open(sys.argv[1])]
marks=[float(x) for x in sys.argv[2:4]]
def series(a,col,mod,eps,name,unit):
    # frames on which this element actually moved
    pos=[(r[0],r[col]) for r in a]; mv=[pos[0]]; steps=[]
    for p in pos[1:]:
        d=wrap(p[1]-mv[-1][1],mod) if mod else p[1]-mv[-1][1]
        if abs(d)>eps: steps.append((p[0]-mv[-1][0],d,p[0])); mv.append(p)
    if len(steps)<20: print(f"   {name}: {len(steps)} moves"); return
    dt=[s[0]*1000 for s in steps]; med=st.median(dt)
    drop=sum(max(0,round(x/med)-1) for x in dt)
    dev=[]
    for i in range(2,len(steps)-2):
        loc=steps[i-2:i]+steps[i+1:i+3]; v=sum(s[1] for s in loc)/sum(s[0] for s in loc)
        dev.append((abs(steps[i][1]-v*steps[i][0]),steps[i][2]))
    w=max(dev)
    print(f"   {name}: median {med:.1f} ms, p99 {sorted(dt)[int(len(dt)*.99)]:.1f}, worst {max(dt):.1f} ms, dropped {drop}/{len(dt)+drop}, max step {max(abs(s[1]) for s in steps):.2f}{unit}, off-course max {w[0]:.2f}{unit} at {w[1]:.1f}s")
for nm,a,b in (("quiet",0,marks[0]),("load on",*marks),("load off",marks[1],1e9),("ALL",0,1e9)):
    p=[r for r in rows if a<=r[0]<b]
    if len(p)<10: continue
    dt=[(y[0]-x[0])*1000 for x,y in zip(p,p[1:])]; m=st.median(dt)
    print(f"{nm}: window frames {len(p)}, median {m:.1f} ms, worst {max(dt):.1f} ms, dropped {sum(max(0,round(x/m)-1) for x in dt)}")
    series(p,1,44,0.05,"beads"," pt"); series(p,2,360,0.3,"fan","°")
    tb=[r[3] for r in p]; still=sum(abs(y-x)<0.01 for x,y in zip(tb,tb[1:]))/len(tb); print(f"   tube standing still on {still*100:.0f}% of frames")
