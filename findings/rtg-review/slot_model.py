# Cycle model of sdram_ctrl slot arbitration (rtl/sdram/sdram_ctrl.v ph1/ph9) with
# VideoStream.vhd's FIFO, and a CPU that always has a write pending.
# same_bank: CPU writes target the framebuffer's bank. Simplified: no chip slot-1 use.
import sys
CLK=113.4375e6
def run(name,w,h,htot,vtot,clk_per_word,same_bank=True,lines=203,refresh=True):
    # clk_per_word: clk_114 cycles per 16-bit word fetched during the active line
    inw=0; outw=0          # absolute word counters (FIFO 512 words)
    first_fill=True
    slot1=None; slot2=None; slot1_bank=None
    fill_left=0
    ref_cnt=50; ref_pend=False
    cpu=0; rtg=0; under=0; minlvl=512
    req_r=False
    tot=htot_clk=htot
    nclk=lines*htot_clk
    act_clk=w  # active clocks per line given in clk_114 units by caller
    rd_ctr=0
    for c in range(nclk):
        ph=c%16; x=(c+act_clk)%htot_clk; warm=c>3*htot_clk
        full=((inw>>4)&31)==((outw>>4)&31)
        req=first_fill or not full
        # fill: 8 words during ph1..ph8 after an RTG grant
        if fill_left and 1<=ph<=8:
            inw+=1; fill_left-=1
            if inw-outw>=256: first_fill=False
        # reader
        if x<act_clk:
            rd_ctr+=1
            if rd_ctr==clk_per_word:
                rd_ctr=0
                if outw>=inw and warm: under+=1
                outw+=1
                minlvl=min(minlvl,inw-outw) if warm else minlvl
        else: rd_ctr=0
        if ph==0 and refresh:
            if ref_cnt==0: ref_pend=True; ref_cnt=50
            else: ref_cnt-=1
        if ph==1:
            slot1=None
            if ref_pend and slot2 is None: slot1='REF'; ref_pend=False
            elif (slot2 is None or not same_bank) and not (req_r and same_bank):
                slot1='CPU'; cpu+=warm
        if ph==9:
            ok_rtg=(not ref_pend) and (slot1!='CPU' or not same_bank)
            slot2=None
            if req_r and ok_rtg: slot2='RTG'; fill_left=8; rtg+=warm
            elif same_bank and (not ref_pend) and slot1!='CPU': slot2='CPU'; cpu+=warm
            # other-bank CPU: one access per round already taken in slot 1
        req_r=req
    rounds=(nclk-3*htot_clk)/16; vf=h/vtot if h else 0; cpu=cpu*vf+0.98*rounds*(1-vf); rtg=rtg*vf
    print(f"{name:34s} rtg {rtg/rounds*100:5.1f}% of rounds  cpu {cpu/rounds*100:5.1f}%  "
          f"-> write {cpu/rounds*7.09*4:5.1f} MB/s, linefill {cpu/rounds*7.09*16:6.1f} MB/s  minFIFO {minlvl} underruns {under}")
# name, active clk_114 per line, lines(unused), line length in clk_114, vtot, clk per word
# (vertical blanking adds idle time: scaled analytically below)
modes=[
 ("1280x720 16b 56.72M (1504x754)",1280*2,720,1504*2,754,2),
 ("1280x720 8b 56.72M (1504x754)", 1280*2,720,1504*2,754,4),
 ("1280x720 8b 113.44M (2496x757)",1280*1,720,2496*1,757,2),
 ("1024x768 16b 56.72M (1279x802)",1024*2,768,1280*2,802,2),
 ("800x600 16b 56.72M (1280x768)", 800*2,600,1280*2,768,2),
 ("800x600 16b 28.36M (~1008x625)",800*4,600,1008*4,625,4),
 ("640x480 16b 28.36M (~1088x517)",640*4,480,1088*4,517,4),
 ("960x540 16b 37.81M (~1328x569)",960*3,540,1328*3,569,3),
]
for sb in (True,False):
    print("CPU target in the framebuffer bank" if sb else "CPU target in another fast-RAM bank")
    for n,a,h,ht,vt,cpw in modes:
        run(n,a,h,ht,vt,cpw,same_bank=sb)
print("no RTG:"); run("rtg off",0,0,3008,754,2)
