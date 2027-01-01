// The critic's part of the bench (DDR3_LINEW), put into a copy of ../tb_ap080_port.sv by run.sh: memory at the end against gen.py's list; a sound unit that asks for lines beside the
// program, with the real fence of ddr3_fastram (natty_mem.v, minimig_virtual_top.v), and the blitter's fence; interrupts; a memory and a room that come late
logic [7:0] sh [int], acc [int];                                   // the CPU's stores as they enter the store buffer; what the controller has taken
function automatic int phy(input logic [31:0] a); return int'(a[27:0]); endfunction
`define DC `CPU.core.backend.dcache
bit  snd = 0, blt = 0, nofence = 0; int sgap = 300, bgap = 400, hon = 0, hoff = 0, lat = 0, lwlate = 0, irqp = 0; string expf;
initial begin snd = $test$plusargs("snd") != 0; blt = $test$plusargs("blt") != 0; nofence = $test$plusargs("nofence") != 0;
	void'($value$plusargs("sgap=%d", sgap)); void'($value$plusargs("bgap=%d", bgap)); void'($value$plusargs("hon=%d", hon)); void'($value$plusargs("hoff=%d", hoff)); void'($value$plusargs("lat=%d", lat)); void'($value$plusargs("lwlate=%d", lwlate)); void'($value$plusargs("irqp=%d", irqp)); end
// room late: the front end sees the request only now and then
int lwh = 0; always @(posedge clk) lwh <= lwh != 0 ? lwh - 1 : lwlate != 0 && rnd(7) == 0 ? rnd(lwlate) : 0;
assign lw_req_f = lw_req && lwh == 0;
// the sound
logic [31:0] sad; logic [7:0] was [64][$]; int st = 0, sg = 1000, sw = 0, swmax = 0, sa = 0, samax = 0, nsnd = 0, nlate = 0; logic gone_ = 0;
assign snd_push = st == 2 || st == 3;
int lastln [$];
always @(posedge clk) begin
	gone_ <= !snd_req && !snd_ok && (gone_ || !wr_pend);
	if (`DC.push) for (int l = 0; l < 8; l++) if (`DC.push_e.a.be[l]) begin
		automatic logic [31:0] a = {`DC.push_e.a.ln, l < 4 ? `DC.push_e.a.ie : `DC.push_e.a.io, 3'(l)}; automatic logic [7:0] v = `DC.push_d[8 * (3 - l % 4) +: 8];
		if (a[31:28] == 4'h5) begin
			sh[phy(a)] = v;
			if (st != 0 && a[31:6] == sad[31:6]) was[a[5:0]].push_back(v);
			if (l[1:0] == 0) begin lastln.push_back(int'(a[31:6])); if (lastln.size() > 12) void'(lastln.pop_front()); end
		end
	end
	if (req_v && req_acc) for (int i = 0; i < 16; i++) if (req_wr[i]) acc[int'({req_a[27:4], 4'(i) ^ 4'd1})] = req_d[8 * i +: 8];
	case (st)
	0: if (snd && reset) begin if (sg != 0) sg <= sg - 1; else if (lastln.size() != 0) begin
			sad = {26'(lastln[rnd(lastln.size() - 1)]), 6'd0}; snd_ln <= sad[31:6]; snd_req <= 1; st <= 1; sa <= 0; sw <= 0; nsnd++;
			for (int i = 0; i < 64; i++) begin was[i].delete(); was[i].push_back(sh[phy(sad) + i]); end end end
	1: begin sa <= sa + 1; if (snd_ok) begin snd_req <= 0; st <= 2; if (sa > samax) samax = sa; end end
	2: begin sw <= sw + 1; if (fr.wr_took && (gone_ || POST == 0)) st <= 3; if (nofence) st <= 4; end
	3: begin sw <= sw + 1; if (fr.wr_sent) st <= 4; end
	4: if (!snd_ok) begin
		if (sw > swmax) swmax = sw; if (sw > 150) nlate++;
		for (int i = 0; i < 64; i++) begin automatic logic [7:0] v = acc[phy(sad) + i]; automatic bit ok = 0;   // no exists(): Verilator's answer was 0 for a key that is there
			foreach (was[i][k]) if (was[i][k] == v) ok = 1;
			if (!ok) complain($sformatf("the sound reads %h at %h, must be %h or later", v, sad + i, was[i][0])); end
		st <= 0; sg <= rnd(sgap); end
	endcase
end
// the RTG blitter's fence (minimig_virtual_top.v: blt_past)
bit [2:0] past = 0; bit brun = 0; int bw = 0, bwmax = 0, nblt = 0, nblate = 0; longint bt = 0;
assign blt_push = POST != 0 && brun && !past[2];
always @(posedge clk) if (blt && reset) begin
	past <= brun ? past | {past[1] && fr.wr_sent, (past[0] || !wr_pend) && fr.wr_took, past[0] || !wr_pend} : 3'd0;
	if (!brun) begin if (rnd(bgap) == 0) begin brun <= 1; bt <= stores.t; bw <= 0; nblt++; end end
	else if (past[2]) begin brun <= 0; if (bw > bwmax) bwmax = bw; if (bw > 400) nblate++; foreach (stores.at[i]) if (stores.at[i] < bt) stores.bad("the blitter starts before a store is written", i); end
	else bw <= bw + 1;
end
final begin if (snd) $display("CRIT sound: %0d questions, answers after %0d clocks at most, then the fence %0d at most, %0d over 150", nsnd, samax, swmax, nlate);
	if (blt) $display("CRIT blitter: %0d starts, the fence %0d clocks at most, %0d over 400", nblt, bwmax, nblate); end
// how long lw_on stays up without a pause; the fences of the front end
int lon = 0, lonmax = 0, unsent = 0, unsentmax = 0; always @(posedge clk) begin lon <= lw_on ? lon + 1 : 0; if (lon > lonmax) lonmax = lon; unsent <= fr.wr_sent ? 0 : unsent + 1; if (unsent > unsentmax) unsentmax = unsent; end
final $display("CRIT lw_on up for %0d clocks at most, wr_sent down for %0d", lonmax, unsentmax);
// +hon=<n> +hoff=<n>: wr_push besides, up for 1 to n + 1 clocks, down for 1 to n + 1, all the time
int hamc = 0; bit ham = 0; always @(posedge clk) if (hon != 0) begin if (hamc != 0) hamc <= hamc - 1; else begin ham <= !ham; hamc <= ham ? rnd(hoff) : rnd(hon); end end
// the other direction, what the fence costs the CPU: a line's wait for room, a CPUSHA or CPUSHP from its start to its end or its cut, an interrupt until its level is in SR, an instruction outside of a push
int lrw = 0, lrmax = 0, kw_ = 0, kwmax = 0, nkw = 0, iw = 0, iwmax = 0, pw = 0, pwmax = 0, up_ = 0, upmax = 0; wire kin = `DC.kcm && `DC.ks != 0; longint kwsum = 0, iwsum = 0, upsum = 0, lrsum = 0; logic [31:0] pcq = 0;
always @(posedge clk) if (reset) begin
	lrw <= lw_req && !lw_room ? lrw + 1 : 0; if (lrw > lrmax) lrmax = lrw; if (lw_req && !lw_room) lrsum++;
	kw_ <= kin ? kw_ + 1 : 0; if (kw_ > kwmax) kwmax = kw_; if (kin) kwsum++; if (kin && kw_ == 0) nkw++;
	iw <= !irqn && `CPU.core.backend.sr[10:8] == 0 ? iw + 1 : 0; if (iw > iwmax) iwmax = iw; if (iw != 0) iwsum++;
	pcq <= dbg_pc; pw <= dbg_pc == pcq && !kin && result == 0 && $time > 50000 ? pw + 1 : 0; if (pw > pwmax) pwmax = pw;
	up_ <= fr.wr_push ? up_ + 1 : 0; if (up_ > upmax) upmax = up_; if (fr.wr_push) upsum++;
end
final $display("CRIT push: wr_push up %0d clocks at most, %0d in all; a line waits for room %0d at most, %0d in all; %0d pushes of a page or all, %0d at most, %0d in all; interrupt %0d at most, %0d in all; an instruction %0d; end at %0d", upmax, upsum, lrmax, lrsum, nkw, kwmax, kwsum, iwmax, iwsum, pwmax, $time / 1000);
// resets in the middle of a line (+hard +cutlw, +cutbrd): where they hit, and that nothing of the line is left 40 clocks later
int rq_ = 0, ncut = 0, n1 = 0, n2 = 0, nhalf = 0, nfull = 0, nout = 0, ngo = 0, nrf = 0; int nword [0:4]; initial foreach (nword[i]) nword[i] = 0;
always @(posedge clk) begin
	rq_ <= hard || cut || !reset ? rq_ + 1 : 0;
	if (rq_ == 0 && (hard || cut) && lw_on) begin
		ncut++; if (fr.lw_n == 1) n1++; else n2++;
		if (fr.wc_v && fr.lw_full) nfull++; else if (fr.wc_v) begin nhalf++; nword[int'(fr.wc_be[0]) + int'(fr.wc_be[4]) + int'(fr.wc_be[8]) + int'(fr.wc_be[12])]++; end
		if (fr.bstate == fr.B_WRITE && fr.lw_out) nout++;
		if (lw_req) ngo++; end
	if (rq_ == 40 && !hard && !cut && (lw_on || fr.lw_n != 0 || lw_room || fr.lw_full || lw_req)) complain("something of a line is left behind a reset");
	if (rq_ == 0 && reset && lw_on && lw_req && fr.lw_n == 3) complain("three blocks have room");
end
final if (ncut != 0) $display("CRIT cut: %0d line writes cut by a reset: %0d with one block on its way, %0d with two; %0d in the middle of a block (behind 1, 2, 3 long words: %0d %0d %0d), %0d with a whole block waiting, %0d with one on its way to the controller, %0d with more to ask for", ncut, n1, n2, nhalf, nword[1], nword[2], nword[3], nfull, nout, ngo);
// interrupts: level 3 until the handler writes $F120
logic irqn = 1; int nirq = 0, irq_q = 0; assign ipl_c = irqn ? 3'b111 : 3'b100;
always @(posedge clk) begin if (irqn && irqp != 0 && reset && rnd(irqp) == 0) begin irqn <= 0; nirq++; end irq_q <= irq_w; if (irq_w != irq_q) irqn <= 1; end
// the whole DDR3 at the end.  The unit p2 writes its own addresses into $800000 to $80FFFF, the handler into $50008000 to $5000FFFF
task crit_end();
	static int known [int]; int fd, l, m, n = 0; logic [127:0] d;
	if (!$value$plusargs("exp=%s", expf)) return;
	eng = 0;      // (up to six writes stay in the scheduler as long as somebody reads without a pause; a read of their line sees them)
	for (int i = 0; i < 60000 && n < 4000; i++) begin @(posedge clk); n = fr.wr_idle && !lw_on ? n + 1 : 0; end      // (+stall: the controller may take nothing for 4,000 clocks, and the scheduler writes later than it accepts)
	if (n < 4000) complain("the last stores do not get into memory"); n = 0;
	fd = $fopen(expf, "r"); if (fd == 0) $fatal(1, "no %s", expf);
	while ($fscanf(fd, "%h %h %h", l, m, d) == 3) begin
		known[l] = m;
		for (int i = 0; i < 16; i++) if (m[i]) begin n++; if (dm[l][8 * (i ^ 1) +: 8] !== d[8 * (15 - i) +: 8]) complain($sformatf("at the end %h holds %h, must be %h", l * 16 + i, dm[l][8 * (i ^ 1) +: 8], d[8 * (15 - i) +: 8])); end
	end
	if (n == 0) complain("an empty list");
	for (int i = 0; i < 16777216; i++) if (dm[i] != 0) begin
		if (known.exists(i) || i inside {[24'h080000:24'h080FFF], [24'h000800:24'h000FFF]}) begin m = known.exists(i) ? known[i] : 32'hFFFF; for (int k = 0; k < 16; k++) if (!m[k] && dm[i][8 * (k ^ 1) +: 8] != 0) complain($sformatf("%h is written by nobody", i * 16 + k)); end
		else complain($sformatf("line %h0 is written by nobody", i)); end
	$display("CRIT memory: %0d bytes compared, %0d interrupts", n, nirq);
endtask
// +from=<ns/1000> +to=: what the data cache does, clock by clock
longint tf = 0, tt = 0; initial begin void'($value$plusargs("from=%d", tf)); void'($value$plusargs("to=%d", tt)); end
always @(posedge clk) if (tt != 0 && $time > tf && $time < tt)
	$display("T %0d ks %0d ins %b kln %h kq %b kd %b kc %b kcut %b kop %b kn %0d want %b is %0d snd %b st %0d | req %b ok %b ln %h st %0d | scnt %0d shut %b sl %b push %b %h pop %b loc %b | rdy %b cm %b %b cut %b replay %b fill %b irq %b | wv %b req %b w %b %h ack %b | sr %h pc %h ev %b", $time, `DC.ks, `DC.ins, {`DC.kln, 6'd0}, `DC.kq, `DC.kd, `DC.kc, `DC.kcut, `DC.kop, `DC.kn, `DC.want, `DC.is, `DC.snd, `DC.st,
		snd_req, snd_ok, {snd_ln, 6'd0}, st, `DC.scnt, `DC.shut, `DC.sl, `DC.push, {`DC.push_e.a.ln, 6'd0}, `DC.pop, `DC.sb[`DC.sr].loc, `DC.rdy, `DC.cm, `DC.cm_op, `DC.cm_cut, `DC.replay, `DC.filling, `DC.cm_int, dut.m_wv, `CPU.mem_req, `CPU.mem_write, `CPU.mem_addr, `CPU.mem_ack, `CPU.core.backend.sr, dbg_pc, `DC.dirty);
logic [31:0] wl = '1; initial void'($value$plusargs("line=%h", wl));       // +line=<address>: every store into it and every write of it
always @(posedge clk) if (wl != '1) begin
	if (`DC.push && `DC.push_e.a.ln == wl[31:6]) $display("L %0d store ie %0d io %0d be %b %h way %b", $time, `DC.push_e.a.ie, `DC.push_e.a.io, `DC.push_e.a.be, `DC.push_d, `DC.push_e.way);
	if (`CPU.mem_req && `CPU.mem_ack && `CPU.mem_addr[31:6] == wl[31:6]) $display("L %0d bus w %b %h w %h r %h", $time, `CPU.mem_write, `CPU.mem_addr, `CPU.mem_wdata, `CPU.mem_rdata);
	if (dut.m_wv && `CPU.mem_addr[31:6] == wl[31:6]) $display("L %0d line %h w %h", $time, `CPU.mem_addr, `CPU.mem_wdata);
	if (req_v && req_acc && req_wr != 0 && req_a[27:6] == wl[27:6]) $display("L %0d ddr %h %b %h", $time, req_a, req_wr, req_d);
end
