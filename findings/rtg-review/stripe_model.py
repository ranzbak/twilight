# Same slot model, framebuffer striped over two SDRAM banks (bank = address bit `sb`).
# CPU: sequential longword fill chasing through the same framebuffer (always pending).
def run(name,act,htot,h,vtot,cpw,sb,lines=400,burst=4):
    inw=outw=0; first=True; slot1=None; slot1b=None; slot2=None; slot2b=None
    fill=0; refc=50; refp=False; cpu=0; under=0; req_r=False; rd=0
    cpua=12345*4  # CPU byte address in the framebuffer
    bank=lambda a: (a>>sb)&1 if sb else 0
    n=lines*htot; warm0=3*htot
    for c in range(n):
        ph=c%16; x=(c+act)%htot; warm=c>warm0
        full=((inw>>4)&31)==((outw>>4)&31); req=first or not full
        rb=bank(inw*2)                     # bank of the next scan-out fetch
        if fill and 1<=ph<=8:
            inw+=1; fill-=1
            if inw-outw>=256: first=False
        if x<act:
            rd+=1
            if rd==cpw:
                rd=0
                if outw>=inw and warm: under+=1
                outw+=1
        else: rd=0
        cb=bank(cpua)
        if ph==0:
            if refc==0: refp=True; refc=50
            else: refc-=1
        if ph==1:
            slot1=None
            if refp and slot2 is None: slot1='REF'; refp=False
            elif (slot2 is None or slot2b!=cb) and not (req_r and rb==cb):
                slot1='CPU'; slot1b=cb; cpu+=warm; cpua+=burst
        if ph==9:
            slot2=None
            if req_r and not refp and not (slot1=='CPU' and slot1b==rb):
                slot2='RTG'; slot2b=rb; fill=8
            elif not refp and slot1!='CPU':
                slot2='CPU'; slot2b=cb; cpu+=warm; cpua+=burst
        req_r=req
    rounds=(n-warm0)/16; vf=h/vtot
    f=cpu/rounds*vf+0.98*(1-vf)
    print(f"{name:26s} stripe {('2^%d B'%sb) if sb else 'none  ':7s} cpu {f*100:5.1f}% of rounds -> {f*7.09*burst:5.1f} MB/s at {burst} B/slot  underruns {under}")
for sb in (0,5,6,8,12,16):
    run("1280x720 16b 56.72M",2560,3008,720,754,2,sb)
for sb in (0,12):
    run("1024x768 16b 56.72M",2048,2560,768,802,2,sb)
    run("1280x720 16b, 16 B/slot",2560,3008,720,754,2,sb,burst=16)
