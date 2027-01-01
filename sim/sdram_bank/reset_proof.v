// C03 (critic): put into sdram_ctrl by reset_proof.py.  CL_* are the claims, I_* what carries the induction, LIVE and COV the other legs of reset_proof.sh
wire okc, f_acc;
localparam CW=CPU_WRITECACHE;
reg g_v; reg [25:1] g_a; reg [31:0] g_d; reg [3:0] g_m;
reg h_v; reg [25:1] h_a; reg [31:0] h_d; reg [3:0] h_m;
reg [12:0] rw0,rw1,rw2,rw3; reg [3:0] op;
function [12:0] rowof(input [1:0] b); rowof = b==0?rw0:b==1?rw1:b==2?rw2:rw3; endfunction
wire s1w = slot1_write && !slot1_line && slot1_type==CW;
wire s2w = slot2_write && !slot2_line;
wire wf = init_done && ((sdram_state==ph8 && s1w) || (sdram_state==ph0 && s2w));
wire ws = init_done && ((sdram_state==ph10 && s1w) || (sdram_state==ph2 && s2w));
wire wo = init_done && (sdram_state==ph8 || sdram_state==ph10) && slot1_write && !slot1_line && slot1_type!=CW; // chipset, host
reg q_f,q_s,q_o,q_d,q_i,q_r,q_c; reg kv; reg [25:1] ka; reg [31:0] kd; reg [3:0] km; reg q_acc; reg q_req; reg [1:0] p_rb; reg p_rtgce; reg [23:0] p_aud; reg p_audce; reg p_zatn,p_ref; reg [2:0] p_s1t,p_s2t; reg [1:0] p_s1b,p_s2b;
initial q_f=0; initial q_s=0;
always @(posedge sysclk) begin
  p_rb<=rtgAddr[24:23]; p_rtgce<=rtgce; p_aud<=audAddr; p_audce<=audce; p_zatn<=zatn; p_ref<=refresh_pending; p_s1t<=slot1_type;p_s2t<=slot2_type;p_s1b<=slot1_bank;p_s2b<=slot2_bank;
  q_f<=wf; q_s<=ws; q_o<=wo; q_d<=dr_issue&&init_done; q_i<=init_done; q_r<=reset; q_acc<=f_acc; q_req<=cpu_req;
  if (wf) begin kv<=g_v; ka<=g_a; kd<=g_d; km<=g_m; end else if (ws) begin kv<=h_v; ka<=h_a; kd<=h_d; km<=h_m; end
  if (f_acc) begin g_v<=1; g_a<=cpu_wadr; g_d<={cpu_wdat[15:0],cpu_wdat[31:16]}; g_m<=~{cpu_bs[1:0],cpu_bs[3:2]}; end
  else if (wf) g_v<=0;
  if (wf) begin h_v<=g_v; h_a<=g_a; h_d<=g_d; h_m<=g_m; end else if (ws) h_v<=0;
  if (!reset) begin g_v<=0; h_v<=0; end
  if (sd_cmd==CMD_ACTIVE) begin case (ba) 0: rw0<=sdaddr; 1: rw1<=sdaddr; 2: rw2<=sdaddr; 3: rw3<=sdaddr; endcase op[ba]<=1; end
  if (sd_cmd==CMD_PRECHARGE) op<=0;
end
wire [4:0] st5 = {1'b0,sdram_state};
wire s1win = sdram_state>=2 && sdram_state<=8;      // slot 1's write has its slot, first word to come
wire s2win = sdram_state>=10 || sdram_state==0;
wire live = reset;                                  // not in a hard reset
wire d1 = s1w && s1win, d2 = s2w && s2win;
wire [1:0] wb=writebufferAddr[24:23];
wire act = sd_cmd==CMD_ACTIVE;
// what the slot carries is the write
wire m1 = slot1_addr[25:1]==g_a && slot1_bank==g_a[24:23] && {slot1_dqm2,slot1_dqm}==g_m && {writebufferWR2_reg,writebufferWR_reg}==g_d && (sdram_state==2 ? act && ba==g_a[24:23] && sdaddr==g_a[22:10] : rowof(g_a[24:23])==g_a[22:10] && op[g_a[24:23]]);
wire m2 = slot2_addr[25:1]==g_a && slot2_bank==g_a[24:23] && {slot2_dqm2,slot2_dqm}==g_m && {writebufferWR2_reg,writebufferWR_reg}==g_d && (sdram_state==10 ? act && ba==g_a[24:23] && sdaddr==g_a[22:10] : rowof(g_a[24:23])==g_a[22:10] && op[g_a[24:23]]);
wire n1 = slot1_addr[25:1]==h_a && slot1_bank==h_a[24:23] && slot1_dqm2==h_m[3:2] && writebufferWR2_reg==h_d[31:16] && rowof(h_a[24:23])==h_a[22:10] && op[h_a[24:23]];
wire n2 = slot2_addr[25:1]==h_a && slot2_bank==h_a[24:23] && slot2_dqm2==h_m[3:2] && writebufferWR2_reg==h_d[31:16] && rowof(h_a[24:23])==h_a[22:10] && op[h_a[24:23]];
wire open1 = slot1_type!=IDLE && slot1_type!=REFRESH, open2 = slot2_type!=IDLE;
wire inv_init = !reset && reset_cnt>=3 ? !init_done && !writebuffer_hold && !slot2_write && slot1_type==IDLE && slot2_type==IDLE && !writebuffer_req && !slot1_dr && !slot2_dr && !slot1_line && !slot2_line && sd_cmd==CMD_INHIBIT && !g_v && !h_v && !cache_req : 1'b1;
wire inv_ni = live && !init_done ? slot1_type==IDLE && slot2_type==IDLE && !writebuffer_hold && !slot2_write && !slot1_dr && !slot2_dr && !slot1_line && !slot2_line && !h_v && g_v==writebuffer_req && sd_cmd!=CMD_ACTIVE && sd_cmd!=CMD_WRITE && sd_cmd!=CMD_READ: 1'b1;
wire inv_rs = !reset || reset_cnt==8'hAA;
wire [3:0] sl = {slot1_type==REFRESH, open1, open2, 1'b0};
always @(*) begin
 if (!reset_in) assume(1);
 // --- environment
 if (clk7_enD & ~clk7_en) assume(sdram_state==ph0);
 assume(rtgAddr[24:23]!=0);
 if (C8) assume(rtgAddr[24:23]!=1 && cpu_wadr[24:23]!=1 && cpuAddr_r[24:23]!=1);
 else assume(!chipAddr[23] && !audAddr[23]);
 if (audce && p_audce) assume(audAddr==p_aud);
 if (cache_rst && cpu_req) assume(cpuAddr_r==cpu_wadr);      // the fields a clock ahead and until the answer
end
reg p_we, p_ack, p_cr;  always @(posedge sysclk) begin p_we<=cpu_we; p_ack<=cpu_ack; p_cr<=cache_rst && reset; end
always @(*) begin
 if (q_req && p_cr && cache_rst && reset && !p_ack) assume(cpu_req);
 if (q_req && p_cr && cache_rst && reset && cpu_req) assume(cpu_we==p_we);
 if (q_req && p_ack) assume(!cpu_req);      // ap040_ram_seq: gone the clock after the answer
end
always @(*) begin
 // --- the claims
 if (q_r && q_f) CL_first: assert(kv && sd_cmd==CMD_WRITE && ba==ka[24:23] && sdaddr=={3'b000,ka[25],ka[9:1]} && dqm==km[1:0] && sdata_out==kd[15:0] && sdata_oe_n==0 && op[ba] && rowof(ba)==ka[22:10]);
 if (q_r && q_s) CL_second: assert(kv && sd_cmd==CMD_WRITE && ba==ka[24:23] && sdaddr=={3'b001,ka[25],ka[9:4],3'(ka[3:1]+3'd1)} && dqm==km[3:2] && sdata_out==kd[31:16] && sdata_oe_n==0 && op[ba] && rowof(ba)==ka[22:10]);
 if (sd_cmd==CMD_WRITE) CL_only: assert(q_f || q_s || q_o || q_d);
 if (!q_i) CL_init: assert(sd_cmd!=CMD_WRITE && sd_cmd!=CMD_ACTIVE && sd_cmd!=CMD_READ && sdata_oe_n==16'hFFFF);
 if (live && f_acc) CL_over: assert(!g_v);
 if (live) CL_lost: assert(g_v == (writebuffer_req || writebuffer_hold));
 if (live && writebuffer_req) CL_same: assert(writebufferAddr==g_a && {writebufferWR2,writebufferWR}==g_d && {writebuffer_dqm2,writebuffer_dqm}==g_m);
 // --- what carries the induction
 I_rs: assert(inv_rs); I_init: assert(inv_init); I_ni: assert(inv_ni);
 I_ph1: assert(at_ph1==(sdram_state==ph1));
 if (live) I_c: assert(okc);
 if (live && init_done) begin
  I_hold: assert(writebuffer_hold==(d1||d2));
  I_one: assert(!(d1&&d2));
  if (d1) I_m1: assert(m1); if (d2) I_m2: assert(m2);
  I_rq: assert(!writebuffer_hold || (writebuffer_req==(sdram_state==(d1?2:10))));
  I_h: assert(h_v==((s1w && (sdram_state==9||sdram_state==10)) || (s2w && (sdram_state==1||sdram_state==2))));
  if (h_v) I_n: assert(sdram_state>=9 ? n1 : n2);
  I_bank: assert(!(open1&&open2&&slot1_bank==slot2_bank) && !(open2&&slot2_bank==0));
  I_ref: assert(!(slot1_type==REFRESH && open2 && sdram_state>=2 && sdram_state<9));
  I_s2w: assert(!(slot2_write) || slot2_type==CW);
  I_rtg1: assert(slot1_type!=RTG);
  I_ty: assert(slot1_line || !slot1_dr);
  if (WCOMB==0) I_dr: assert(!dr_pend && !dr_req && !slot1_dr && !slot2_dr && !slot1_line && !slot2_line);
  if (WCOMB!=0) begin
   I_w1: assert(!(slot2_write && !slot2_line)); I_w2: assert(!slot1_line || (slot1_write && slot1_type==CW)); I_w3: assert(!slot2_line || slot2_write);
   I_w4: assert(!slot1_dr || (slot1_line && sdram_state>=2 && sdram_state<=12)); I_w5: assert(!slot2_dr || (slot2_line && (sdram_state>=10 || sdram_state<=3)));
  end
  if (C8) I_c8: assert(!(open2 && slot2_bank==1));
  if (q_r && q_i && sdram_state==ph1) I_zz: assert(1);
  if (writebuffer_req && q_i) I_chk: assert( wb_reservertg == (p_rtgce && wb==p_rb) && wb_slot1ok == (!p_zatn && (p_s2t==IDLE || p_s2b!=wb)) && wb_slot2ok == (!p_ref && wb!=0 && (p_s1t==IDLE || p_s1b!=wb)));
 end
 if (live) I_slow: assert(1);
 if (WCOMB!=0) I_b0: assert(writebufferAddr[24:23]==0);
 if (WCOMB!=0 && C8) I_b1: assert((dr_adr[24:23]!=1 || !dr_pend) && (wc_adr[24:23]!=1 || !wc_open) && (!wc_req || wc_open) && (!dr_req || dr_pend));
 if (live && C8 && g_v) I_c8g: assert(g_a[24:23]!=1);
 if (WCOMB==0) I_dr0: assert(!dr_pend && !wc_req);
 // the registered picture of the clock before
 if (q_i && q_r && reset && init_done) begin
  if (sdram_state!=ph2) I_p1: assert(p_s1t==slot1_type && p_s1b==slot1_bank);
  if (sdram_state!=ph10) I_p2: assert(p_s2t==slot2_type && p_s2b==slot2_bank);
 end
end

`ifdef LIVE
 // how long an answered write can wait when neither the OSD's CPU nor a reader of slot 2 asks, the chipset in every second round at the most; CPU reset at any time
 reg p_hce,p_hena,pp_hena; always @(posedge sysclk) begin p_hce<=hostce; p_hena<=hostena; pp_hena<=p_hena; end
 reg [7:0] age; reg p_c; reg [6:0] sinceC;
 always @(posedge sysclk) begin age <= !reset || !init_done || !writebuffer_req || writebuffer_hold ? 0 : age+(age!=255); if (sdram_state==ph1) p_c<=chip_slot; end
 always @(*) begin assume(!rtgce);
 `ifndef HOST
   assume(!hostce);
 `else
   if (p_hce && p_hena) assume(!hostce); if (hostce && !p_hce) assume(!p_hena && !pp_hena); if (p_hce && !p_hena) assume(hostce);
 `endif
   if (sdram_state==ph1 && p_c) assume(!chip_rq);
 `ifdef NOCHIP
  assume(!chip_rq);
 `endif
 assume(!cache_rst);
   CL_live: assert(age<`LIVE); I_age: assert(!(age!=0 && !writebuffer_req)); end
`endif
`ifdef COV
 initial begin sd_cmd=4'hF; reset_cnt=8'hA8; initstate=4'd14; end
 reg [7:0] cyc; initial cyc=0; always @(posedge sysclk) cyc<=cyc+1;
 reg cv; reg [1:0] bk; reg cr; always @(posedge sysclk) begin if (!reset) begin cv<=0; cr<=0; end else begin if (g_v && !cache_rst && writebuffer_req && !writebuffer_hold) cv<=1; end end
 always @(*) begin c00: cover(cyc==28); c05: cover(cyc==60); c06: cover(cyc==100); c07: cover(initstate==15); c01: cover(init_done && cyc!=0); c02: cover(f_acc); c03: cover(g_v && !cache_rst); c04: cover(q_s); c1: cover(reset && cv && q_s && ka[24:23]==0 && cache_rst); c2: cover(reset && cv && q_s && ka[24:23]==2 && sdram_state==ph3); c3: cover(reset && cv && q_s && ka[24:23]==2 && sdram_state==ph11);
   c4: cover(q_i && !reset && writebuffer_hold); end
`endif
