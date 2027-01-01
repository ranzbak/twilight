import os,sys,re
W=os.path.dirname(os.path.abspath(__file__))+'/../../rtl/sdram/'
def rd(f): return open(f).read()
def sub(s,a,b,n=1):
    assert s.count(a)>=1,a
    return s.replace(a,b,n)
c=rd(W+'cpu_cache_new.v'); s=rd(W+'sdram_ctrl.v')
mut=sys.argv[1] if len(sys.argv)>1 else ''
K="if (wc_rst || sdr_write_ack) sdr_write_req <= #1 1'b0;"
if mut=='dropped': c=sub(c,K,"sdr_write_req <= #1 1'b0;")
if mut=='hard': c=sub(c,K,"if (sdr_write_ack) sdr_write_req <= #1 1'b0;")
if mut=='twice': c=sub(c,K,"if (wc_rst) sdr_write_req <= #1 1'b0;")
if mut=='hold': s=re.sub(r".*a write that had its slot never comes now.*\n","",s)
if mut=='slot2': s=re.sub(r".*slot 1's goes in ph1.*\n","",s)
if mut=='addr': c=sub(c,K,K+" if (!wc_rst) sdr_adr <= cpu_wadr;")
c=sub(c,"  input  wire           clk, // clock","  output wire f_acc, output wire okc, input  wire           clk, // clock")
i=c.rindex('endmodule'); c=c[:i]+'''
assign f_acc = !rst && cpu_sm_state==CPU_SM_IDLE && cpu_req && cpu_we && !cpu_wc && write_ena;
reg p_rst; always @(posedge clk) p_rst<=rst;
assign okc = (cpu_sm_state<12 && cpu_sm_state!=3)
 && (!(write_ena && cpu_sm_state!=CPU_SM_WRITE) || (!sdr_write_req && !sdr_write_ack))
 && (!p_rst || (cpu_sm_state==CPU_SM_INIT && !write_ena && !sdr_read_req && !cpu_cache_ack))
 && (!(cpu_sm_state==CPU_SM_INIT) || (!sdr_read_req))
 && (!(cpu_sm_state==CPU_SM_IDLE) || !cpu_cache_ack || !cpu_req) && (rst || ((!sdr_read_req || cpu_sm_state==CPU_SM_FILL1) && (!(cpu_sm_state==CPU_SM_READ||cpu_sm_state==CPU_SM_SDWAI||cpu_sm_state==CPU_SM_FILL1) || (cpu_req && !cpu_we && !cpu_cache_ack))));
'''+c[i:]
s=sub(s,'.cpu_req          (cpu_req),','.okc(okc), .f_acc(f_acc), .cpu_req          (cpu_req),')
s=re.sub(r"assign sdata\[sdi\] = .*;","",s); s=sub(s,"inout       [ 16-1:0] sdata","input wire  [ 16-1:0] sdata")
i=s.rindex('endmodule'); s=s[:i]+rd(W+'../../sim/sdram_bank/reset_proof.v')+s[i:]
s=s.replace('#1 ','');c=c.replace('#1 ','')
open(f'build/c_{mut}.v','w').write(c+'\n'+s)
