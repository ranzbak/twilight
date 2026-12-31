`timescale 1ns / 1ns
// sdram_ctrl against an earlier version of itself (sdram_ctrl_old, run.sh): the same random requests on every port,
// every output and the DQ pins compared at every clock.  The data the SDRAM would answer is random: no model needed.
//   +n=<clocks> +seed=<n>
//   +chaos   every input random at every clock, no protocol, phase slips and resets: an input read in another clock shows
// Without +chaos the ports hold a request until it is answered, as the real ones do, and the chipset's inputs get their
// last value as ph0 begins, two clocks before the edge that reads them (wizard.xdc, Rule 1), after garbage from ph12 on.
module sdram_ctrl_ab_tb;
reg clk = 0; always #5 clk = !clk;

integer n = 200000, seed = 1; reg chaos = 0;
initial begin
	if ($value$plusargs("n=%d", n)); if ($value$plusargs("seed=%d", seed)); chaos = $test$plusargs("chaos");
end
function integer pc(input integer p); pc = ($unsigned($random(seed)) % 100) < p; endfunction   // true in p %
`define R $random(seed)

// ---- inputs
reg clk7_en = 0, reset_in = 0, cache_rst = 0, cache_inhibit = 0, cacheline_clr = 0;
reg [3:0] cpu_cache_ctrl = 4'b0011;
reg [31:0] hostWR = 0; reg [23:2] hostAddr = 0; reg hostce = 0, hostwe = 0; reg [3:0] hostbytesel = 0;
reg [23:1] chipAddr = 0; reg chipL = 1, chipU = 1, chipL2 = 1, chipU2 = 1, chipRW = 1, chip_dma = 1; reg [15:0] chipWR = 0, chipWR2 = 0;
reg [25:0] rtgAddr = 0; reg rtgce = 0; reg [22:0] audAddr = 0; reg audce = 0;
reg cpu_req = 0, cpu_we = 0, cpu_ir = 0; reg [25:1] cpu_wadr = 0; reg [3:0] cpu_bs = 0; reg [31:0] cpu_wdat = 0;
reg bl_rd_req = 0, bl_wr_req = 0, bl_fence = 0; reg [25:4] bl_rd_adr = 0, bl_wr_adr = 0; reg [127:0] bl_wr_dat = 0; reg [15:0] bl_wr_dqm = 0;
reg [15:0] dq = 0;

// ---- both controllers; all outputs of one in one vector
localparam W = 232;
wire [15:0] dq_n, dq_o;
wire [W-1:0] o_n, o_o;
`define PORTS(o, d) \
	.sysclk(clk), .clk7_en(clk7_en), .reset_in(reset_in), .cache_rst(cache_rst), .cache_inhibit(cache_inhibit), \
	.cacheline_clr(cacheline_clr), .cpu_cache_ctrl(cpu_cache_ctrl), .sdata(d), \
	.hostWR(hostWR), .hostAddr(hostAddr), .hostce(hostce), .hostwe(hostwe), .hostbytesel(hostbytesel), \
	.chipAddr(chipAddr), .chipL(chipL), .chipU(chipU), .chipL2(chipL2), .chipU2(chipU2), .chipRW(chipRW), .chip_dma(chip_dma), \
	.chipWR(chipWR), .chipWR2(chipWR2), .rtgAddr(rtgAddr), .rtgce(rtgce), .audAddr(audAddr), .audce(audce), \
	.cpu_req(cpu_req), .cpu_we(cpu_we), .cpu_ir(cpu_ir), .cpu_wadr(cpu_wadr), .cpu_bs(cpu_bs), .cpu_wdat(cpu_wdat), \
	.bl_rd_req(bl_rd_req), .bl_rd_adr(bl_rd_adr), .bl_wr_req(bl_wr_req), .bl_wr_adr(bl_wr_adr), .bl_wr_dat(bl_wr_dat), \
	.bl_wr_dqm(bl_wr_dqm), .bl_fence(bl_fence), \
	.sdaddr(o[12:0]), .sd_cs(o[16:13]), .ba(o[18:17]), .sd_we(o[19]), .sd_ras(o[20]), .sd_cas(o[21]), .dqm(o[23:22]), \
	.reset_out(o[24]), .snoop_stb_out(o[25]), .snoop_addr_out(o[57:26]), .hostRD(o[73:58]), .hostena(o[74]), .chipRD(o[90:75]), \
	.chip48(o[138:91]), .rtgfill(o[139]), .rtgRd(o[155:140]), .audfill(o[156]), .audRd(o[172:157]), .cpu_rdat(o[204:173]), \
	.enaWRreg(o[205]), .ena7RDreg(o[206]), .ena7WRreg(o[207]), .cpu_ack(o[208]), .cpu_hit(o[209]), .bl_rd_ack(o[210]), \
	.bl_rd_valid(o[211]), .bl_rd_dat(o[227:212]), .bl_wr_ack(o[228]), .bl_fence_ok(o[229]), .bl_wr_idle(o[230])
assign o_n[231] = 0, o_o[231] = 0;
sdram_ctrl     #(.WCOMB(`WCOMB), .BLIT(`BLIT), .WAYS(`WAYS)) dut (`PORTS(o_n, dq_n));
sdram_ctrl_old #(.WCOMB(`WCOMB), .BLIT(`BLIT), .WAYS(`WAYS)) old (`PORTS(o_o, dq_o));
// the SDRAM side drives when a controller does not
wire oe_n = !dut.sdata_oe_n[0], oe_o = !old.sdata_oe_n[0];
assign dq_n = oe_n ? 16'bz : dq;
assign dq_o = oe_o ? 16'bz : dq;

// ---- stimulus, just after the clock
reg [3:0] c16 = 0; integer t = 0, rst_left = 20, burst = 0, load = 0, hold_c = 0;
wire [3:0] ph = old.sdram_state;
task chip_random; begin
	{chipAddr, chipL, chipU, chipL2, chipU2, chipWR, chipWR2} = {`R, `R}; chipAddr[23] = 0;   // (bank 1: chip RAM above 2 MB, which the old one does not know)
	{chip_dma, chipRW} = pc(load) ? `R : 2'b11;
end endtask
always @(posedge clk) begin
	#2;
	t = t + 1; dq = `R;
	if (t % 4096 == 0) load = 10 + $unsigned(`R) % 80;       // how busy the chipset is
	c16 = c16 + 1; if (chaos && pc(1) && pc(5)) c16 = `R;     // a phase slip
	clk7_en = c16 < 4;
	if (rst_left != 0) rst_left = rst_left - 1; else if (chaos && pc(1) && pc(2)) rst_left = 1 + $unsigned(`R) % 40;
	reset_in = rst_left == 0;
	cache_rst = reset_in && !(pc(1) && pc(2)); cache_inhibit = pc(1); cacheline_clr = pc(1);
	if (chaos) begin
		chip_random;
		{hostWR, hostAddr, hostwe, hostbytesel} = {`R, `R}; hostce = pc(40);
		rtgAddr = `R; rtgce = pc(40); audAddr = `R; audce = pc(40);
		cpu_req = pc(60); cpu_we = `R; cpu_ir = `R; cpu_wadr = `R; cpu_bs = `R; cpu_wdat = `R; cpu_cache_ctrl = `R;
		bl_rd_req = pc(60); bl_wr_req = pc(60); bl_fence = pc(5); bl_rd_adr = `R; bl_wr_adr = `R; bl_wr_dat = {`R, `R, `R, `R}; bl_wr_dqm = `R;
	end else begin
		if (ph >= 12 || ph == 0) chip_random;
		if (hostce) begin if (o_o[74]) hostce = 0; end
		else if (pc(8)) begin hostce = 1; hostwe = `R; hostAddr = `R; hostWR = `R; hostbytesel = `R; end
		if (rtgce) begin if (o_o[139]) begin rtgce = pc(50); rtgAddr = `R; end end else if (pc(5)) begin rtgce = 1; rtgAddr = `R; end
		if (audce) begin if (o_o[156]) audce = 0; end else if (pc(2)) begin audce = 1; audAddr = `R; end
		// the unit port: fields stable the clock before cpu_req, a word pair inside one line, few lines, so that some hit
		if (cpu_req) begin if (o_o[208] || pc(1) && pc(10)) begin cpu_req = 0; hold_c = 0; end end
		else if (hold_c == 0) begin
			hold_c = 1; cpu_we = pc(45); cpu_ir = !cpu_we && pc(40); cpu_wdat = `R; cpu_wadr = `R;
			if (pc(80)) cpu_wadr[22:7] = 0;
			cpu_bs = `R; if (cpu_wadr[3:1] == 7) cpu_bs[1:0] = 0; if (cpu_bs == 0) cpu_bs = 4'b1100;
		end else if (pc(50)) cpu_req = 1;
		if (pc(1) && pc(5)) cpu_cache_ctrl = `R;
		if (bl_rd_req) begin if (o_o[210]) bl_rd_req = 0; end
		else begin if (pc(4) && old.bl_rq_d == 0) begin bl_rd_req = 1; end else if (!old.bl_rq_d && pc(20)) bl_rd_adr = `R; end
		if (bl_wr_req) begin if (o_o[228]) bl_wr_req = 0; end
		else if (pc(4)) begin bl_wr_req = 1; bl_wr_adr = `R; bl_wr_dat = {`R, `R, `R, `R}; bl_wr_dqm = pc(50) ? 0 : `R; end
		bl_fence = pc(1);
	end
end

// ---- comparison and coverage, before the clock
integer errors = 0, k, busy, cmp = 0, slot1 [0:7], slot2 [0:7], beat [0:5], bad [0:231];
// what waited with everything it needs while the chipset took ph1: 0 refresh 1 write buffer 2 line 3 CPU read 4 audio 5 host, blitter
wire [5:0] want = {old.zatn || (old.bl_rq && old.bl_slot1ok && !old.bl_reservertg), old.aud_slot1req,
	old.cache_req && old.cpu_slot1ok && !old.cpu_reservertg, old.dr_req && old.dr_slot1ok && !old.dr_reservertg,
	old.writebuffer_req && old.wb_slot1ok && !old.wb_reservertg, old.refresh_pending && old.slot2_type == 7};
initial begin for (k = 0; k < 8; k = k + 1) begin slot1[k] = 0; slot2[k] = 0; end for (k = 0; k < 6; k = k + 1) beat[k] = 0; end
always @(negedge clk) if (t > 4) begin
	cmp = cmp + 1;
	if (o_n !== o_o || dq_n !== dq_o || oe_n !== oe_o || dut.sdata_oe_n !== old.sdata_oe_n) begin
		errors = errors + 1;
		if (errors <= 3) $display("DIFF at clock %0d ph%0d: outputs %h, DQ %h/%h new/old", t, ph, o_n ^ o_o, dq_n, dq_o);
	end
	if (old.init_done === 1) begin
		if (ph == 2) slot1[old.slot1_type] = slot1[old.slot1_type] + 1;
		if (ph == 10) slot2[old.slot2_type] = slot2[old.slot2_type] + 1;
		if (ph == 1 && (!chip_dma || !chipRW)) for (k = 0; k < 6; k = k + 1) if (want[k] === 1) beat[k] = beat[k] + 1;
	end
	if (errors > 20 || t >= n) begin
		$display("slot 1: refresh %0d chip %0d CPU read %0d write or blitter %0d host %0d audio %0d idle %0d; slot 2: read %0d write or blitter %0d RTG %0d idle %0d",
			slot1[0], slot1[1], slot1[2], slot1[3], slot1[4], slot1[6], slot1[7], slot2[2], slot2[3], slot2[5], slot2[7]);
		$display("the chipset took ph1 from: refresh %0d, write buffer %0d, line %0d, CPU read %0d, audio %0d, host or blitter %0d",
			beat[0], beat[1], beat[2], beat[3], beat[4], beat[5]);
		k = slot1[0] * slot1[1] * slot1[2] == 0 || slot1[3] == 0 || slot1[4] == 0 || slot1[6] == 0 || slot2[2] == 0 || slot2[5] == 0
			|| beat[0] == 0 || beat[1] == 0 || (`WCOMB && beat[2] == 0) || beat[3] == 0 || beat[4] == 0 || beat[5] == 0;
		if (errors == 0 && k) $display("AB: NOT COVERED");
		else if (errors == 0) $display("AB: PASS, %0d clocks equal", cmp);
		else $display("AB: FAIL, %0d differences in %0d clocks", errors, cmp);
		$finish;
	end
end
endmodule
