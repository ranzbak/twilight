import re,sys,collections
t=collections.defaultdict(collections.Counter)
for l in open(sys.argv[1]):
    if not l.startswith('seed'): continue
    k=re.search(r'kind (\d+): (\d+) frames',l); c=t[k[1]]; c['runs']+=1; c['frames']+=int(k[2])
    for n,p in dict(r320=r'< 320: (\d+)',r330=r'320-329: (\d+)',r380=r'330-379: (\d+)',more=r'more: (\d+)',vis=r'valid (\d+)\)',geo=r'different (\d+)',move=r', move (\d+)',raster=r'raster (\d+)',pix=r'pixels (\d+)',VPOS=r'VPOS (\d+)',twin=r'twin restarts (\d+)',switch=r'switch (\d+)',other=r'else (\d+)').items():
        m=re.search(p,l)
        if m: c[n]+=int(m[1])
    m=re.search(r'longest (\d+)',l)
    if m: c['longest']=max(c['longest'],int(m[1]))
for k in sorted(t): print(k,dict(t[k]))
