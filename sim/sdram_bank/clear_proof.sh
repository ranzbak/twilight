#!/usr/bin/env bash
# C05 (critic): proof by induction (yosys, yices) for cpu_cache_new.v with its ways: while the tables are cleared no access uses them, no entry is written, no read starts that nobody asked for,
# and every clear that is asked for with cpu_req low is done, whatever snoops, acknowledges and resets come.  ./clear_proof.sh ; CACHE=<file> another version; the planted faults must be found
cd "$(dirname "$0")"; mkdir -p build; R=../../rtl/sdram; C=${CACHE:-$R/cpu_cache_new.v}; bad=0
cat > build/props.v <<'P'
`ifdef FORMAL
  reg f_p = 0; always @(posedge clk) f_p <= 1; initial assume (rst);
  wire f_tab = sdr_sm_state < 2;                                  // the tables are being cleared
  wire f_clr = cc_clr || f_tab || !cache_init_done;
  wire f_hit = cc_en && (itag0_match && itag0_valid || itag1_match && itag1_valid || dtag0_match && dtag0_valid || dtag1_match && dtag1_valid);
  reg f_h1 = 0, f_ask = 0;  
  reg f_w = 0; always @(posedge clk) f_w <= cpu_req && !rst && (f_w || f_tab);      // an access that waited
  always @(posedge clk) begin f_h1 <= f_hit;
    f_ask <= !rst && (f_ask || cpu_cache_clear && !cpu_req) && !(sdr_sm_state == SDR_SM_INIT0); end
  always @(posedge clk) if (f_p) begin
    // the port: the request falls only behind an answer (or a reset), the fields stand while it is up and a clock longer
    if (!$past(rst) && $past(cpu_req) && !$past(cpu_ack)) assume (cpu_req);
    if ($past(cpu_req)) assume ($stable(cpu_wadr) && $stable(cpu_bs) && $stable(cpu_we) && $stable(cpu_ir) && $stable(cache_inhibit));
    // the tag RAMs: what stood in the row still stands there while nobody writes it
    if (cpu_sm_state == CPU_SM_READ && cpu_cacheline_cnt > 0 && $past(!sdr_sm_itag_we && !sdr_sm_dtag_we)) assume (f_hit == f_h1);
    if (!rst) begin
      // the claims
      if (f_clr) a_wait: assert (cpu_sm_state == CPU_SM_INIT || cpu_sm_state == CPU_SM_IDLE || cpu_sm_state == CPU_SM_WB || cpu_sm_state == CPU_SM_WAIT || cpu_sm_state == CPU_SM_FILL2 || cpu_sm_state == CPU_SM_FILLW);
      if (f_tab || sdr_sm_itag_we) a_entry: assert (!cpu_sm_itag_we && !cpu_sm_dtag_we);
      if (cpu_sm_state == CPU_SM_SDWAI || cpu_sm_state == CPU_SM_FILL1 || cpu_sm_state == CPU_SM_WRITE || cpu_sm_state == CPU_SM_WRITE2) a_owner: assert (cpu_req);
      if (f_ask) a_kept: assert (cc_clr || sdr_sm_state == SDR_SM_INIT0);
      // what the induction needs
      assert (cpu_sm_state < 12 && cpu_sm_state != 3);
      if (sdr_sm_itag_we || sdr_sm_dtag_we) assert (!cache_init_done);
      if (f_tab && cache_init_done) assert (0);
      if (cpu_cache_ack) assert (cpu_sm_state == CPU_SM_READ || cpu_sm_state == CPU_SM_WB || cpu_sm_state == CPU_SM_WAIT || cpu_sm_state == CPU_SM_FILL2 || cpu_sm_state == CPU_SM_FILLW);
      if (cpu_sm_state == CPU_SM_SDWAI || cpu_sm_state == CPU_SM_FILL1) assert (!cpu_cache_ack && !cpu_acked);
      if (cpu_sm_state == CPU_SM_WRITE || cpu_sm_state == CPU_SM_WRITE2) assert (!cpu_cache_ack);
      if (cpu_sm_state == CPU_SM_FILL2 && cpu_acked) assert (!cpu_cache_ack && !fill_first);
      if (cpu_sm_state == CPU_SM_FILL2 && fill_first && cpu_two) assert (!cpu_cache_ack && cpu_req);
      if (cpu_sm_state == CPU_SM_READ && !cpu_req) assert (cpu_cacheline_cnt == 3 && f_h1 && !cc_clr);
      if (cpu_sm_state == CPU_SM_READ && cpu_cacheline_cnt > 0) assert (f_h1);
      if (cpu_sm_state == CPU_SM_READ && cpu_cache_ack) assert (cpu_cacheline_cnt > (cpu_two ? 2 : 1));
    end
    cover (!rst && f_w && cpu_req && cpu_sm_state == CPU_SM_READ); cover (!rst && f_tab && cc_clr && cpu_req); cover (!rst && f_ask && sdr_sm_state == SDR_SM_SNOOP);
  end
`endif
P
leg() { # name, wanted, WCOMB, sed, smtbmc's switches
	local T=cp_$1 g=FAILED Z=; [[ $5 == *-i* ]] || Z="setundef -init -zero;"
	sed -E "$4" "$C" > build/$T.v; [ -z "$4" ] || ! cmp -s "$C" build/$T.v || { echo "$1: the sed changes nothing"; bad=1; return; }
	python3 -I - build/$T.v <<'Y'
import sys; p=sys.argv[1]; s=open(p).read(); i=s.rindex("endmodule"); open(p,"w").write(s[:i]+open("build/props.v").read()+s[i:])
Y
	[[ $5 != *-c* ]] || sed -i 's/&sdr_sm_adr\[9:2\]/\&sdr_sm_adr[3:2]/' build/$T.v    # the cases: short tables
	yosys -ql build/$T.ylog -p "read_verilog -formal -sv build/$T.v; read_verilog -sv -lib -DSOC_SIM $R/dpram_256x32.v $R/dpram_be_1024x32.v; chparam -set WAYS 1 -set WCOMB $3 cpu_cache_new; hierarchy -top cpu_cache_new
		proc; flatten; cutpoint */t:dpram*; opt -fast; memory_map; async2sync; dffunmap; $Z setundef -undriven -anyseq; opt_clean; write_smt2 -wires build/$T.smt2" > /dev/null 2>&1 || { echo "$1: yosys, see build/$T.ylog"; bad=1; return; }
	nice -n 19 yosys-smtbmc -s yices $5 build/$T.smt2 > build/$T.log 2>&1; ! grep -q "Status: PASSED" build/$T.log || g=PASSED
	[ $g = $2 ] && echo "$1: $g, as it must be  $(grep -o 'Assert failed.*' build/$T.log | head -1)" || { echo "$1: $g, WRONG, see build/$T.log  $(grep -o 'Assert failed.*' build/$T.log | head -1)"; bad=1; }
}
for w in 0 1; do leg proof_wc$w PASSED $w "" "-i -t ${K:-4}"; leg base_wc$w PASSED $w "" "-t 16"; done
leg cases PASSED 1 "" "-c -t 40"
M="-t 30"
leg fault_nowait FAILED 1 "s/WAYS != 0 \&\& \(cc_clr \|\| !cache_init_done\)/0/; s/&sdr_sm_adr\[9:2\]/\&sdr_sm_adr[3:2]/" "$M"
leg fault_start  FAILED 1 "s/\(cc_clr \|\| !cache_init_done\)/!cache_init_done/; s/&sdr_sm_adr\[9:2\]/\&sdr_sm_adr[3:2]/" "$M"
leg fault_pulse  FAILED 1 "s/\(cc_clr \|\| !cache_init_done\)/cc_clr/; s/&sdr_sm_adr\[9:2\]/\&sdr_sm_adr[3:2]/" "$M"
leg fault_late   FAILED 1 "s/if \(WAYS != 0\) cache_init_done <= #1 1'b0;//; s/&sdr_sm_adr\[9:2\]/\&sdr_sm_adr[3:2]/" "$M"
leg fault_lost   FAILED 1 "s/\|\| \(cc_clr \&\& sdr_sm_state != SDR_SM_IDLE\)//; s/&sdr_sm_adr\[9:2\]/\&sdr_sm_adr[3:2]/" "$M"
[ $bad = 0 ] && echo "CLEAR PROOF: PASS" || echo "CLEAR PROOF: FAIL"; exit $bad
