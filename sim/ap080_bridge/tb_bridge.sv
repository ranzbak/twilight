//--------------------------------------------------------------------------//
// sim/ap080_bridge -- the AP68080 behind rtl/soc/ap68080_minimig.sv, on a  //
// model of TG68K.vhd's master port.  From sim/ap040_bridge.                //
//                                                                          //
// Under test: which code and data the core caches in this design, and the  //
// way of the chipset's writes (snoop_stb, snoop_addr) to its instruction   //
// cache: no stale code, and no stop however many writes there are.         //
//                                                                          //
// The memory behind the port is flat (16 MB, everything readable and       //
// writable), with the Minimig's latencies in clocks of 113.44 MHz: chip    //
// RAM, slow RAM and the ROM CHIPLAT (a chip slot, ~480 ns), fast RAM       //
// ($200000-$9FFFFF, configured) FASTLAT, the bench registers 2.            //
//                                                                          //
// Bench registers ($DE0000, device space: never cached):                   //
//   $DE0000 word  a test failed: its number (bit n of the failure mask)    //
//   $DE0002 word  $600D: the program is done                               //
//   $DE0010 long  fetch-count window start, $DE0014 its end (exclusive)    //
//   $DE0018 long  (read) instruction-fetch transfers in the window since   //
//                 the last write to it (a write clears)                    //
//   $DE001C long  (read) lines dropped from the instruction cache          //
//                 (a write clears)                                         //
//   $DE0020 long  DMA poke data;  $DE0024 long  DMA poke address: memory   //
//                 is written behind the processor's back and, SNDLY clocks //
//                 later, snoop_stb is high for one clock, as sdram_ctrl's  //
//                 chip-slot write does                                     //
//   $DE0028 word  bit 0: ichip_ena (chip RAM is 2 MB, no overlay; 1 at     //
//                 reset)                                                   //
//   $DE002C word  (read) nonzero while a poke's snoop is on its way, and   //
//                 PKTAIL clocks after it (a chip-register poll's latency:  //
//                 the program's "is the DMA done")                         //
//   $DE0030 long  (read) data reads above 16 MB; a write clears it         //
//   $DE0034 word  a write takes the interrupt request away, 0: and there   //
//                 will be no more; (read) 1: +irq                          //
//   $DE0038 long  (read) interrupt requests so far                         //
//   $DE003C long  the next poke's write waits so many clocks more          //
//                                                                          //
// The core's own stores to chip RAM come back as snoops too: they go       //
// through the same slot of sdram_ctrl (with the answer here).              //
//                                                                          //
// +prog=<hex> (16-bit words, loaded at 0).                                 //
// +sngap=<n>: a chipset write every n clocks as well, in turn to the 1 KB  //
// at +snbase=<hex> (C00); memory keeps its value.  The real chipset writes //
// every 16 clocks at most.  +irq: interrupt requests, random levels.       //
// +slow: the program's tests that count on its own lines staying in the    //
// cache (1, 10) may fail: for a stream into the lines of the program.      //
// +rstipl=<n>: the interrupt pins show level 7 through the reset and for n  //
// clocks more, as TG68K.vhd's cpuIPL does (no reset value, so 000 behind    //
// the FPGA's configuration, until the first ena7RDreg): no interrupt may    //
// come of it.  +rstnmi=<n>: level 7 rises n clocks behind the reset.        //
//--------------------------------------------------------------------------//

`timescale 1ns/1ps

// Z3BLK: z3ram_blk (256 MB blocks holding a configured DDR3
// board; bit 4 = $4xxxxxxx); DDRLAT: the latency of everything above
// 16 MB (the memory there aliases the low 16 MB).  t_ddr3.s.
`ifndef Z3BLK
`define Z3BLK 0
`endif
`ifndef DDRLAT
`define DDRLAT 2
`endif
// BURSTM: a line read above 16 MB (mem_line) is answered as TG68K.vhd's DDR3
// line port does, four acks with mem_burst in the wrapped order, BGAP clocks
// apart (1: back to back); 0: the first long word only.
`ifndef BURSTM
`define BURSTM 1
`endif
`ifndef BGAP
`define BGAP 2
`endif

module tb_bridge;

localparam int CHIPLAT = 52;
localparam int FASTLAT = 8;
localparam int SNDLY   = 12;
localparam int PKTAIL  = 48;
localparam int PAUSE   = 4 * 16 * (CHIPLAT + 4);   // four line fills from chip RAM

logic clk = 1'b0;
always #4.4 clk = ~clk;          // 113.6 MHz
logic nreset = 1'b0;

logic        mem_req, mem_write, mem_instr, mem_ack, mem_line, mem_burst;
logic  [1:0] mem_size;
logic [31:0] mem_addr, mem_wdata, mem_rdata;
logic  [2:0] mem_fc;
logic        ichip_ena = 1'b1;
logic        snoop_stb;
logic [31:0] snoop_addr;
logic [31:0] dbg_pc;
logic        halted;

logic  [2:0] ipl = 3'd0;

ap68080_minimig dut (
	.clk(clk), .nreset(nreset), .rst_req(1'b0), .rst_ack(),
	.z2ram_ena(1'b1), .z3ram_base0(5'b01000), .z3ram_ena0(1'b0), .z3ram_blk(16'(`Z3BLK)), .z3ram_base2(8'd0), .z3ram_ena2(1'b0), .z3ram_rtg(1'b0),
	.ichip_ena(ichip_ena), .chip8m(1'b0), .slow_cfg(2'b01),
	.snoop_stb(snoop_stb), .snoop_addr(snoop_addr),
	.ext_stb(1'b0), .ext_busy(1'b0), .ext_addr(16'd0), .ext_scr(1'b0),
	.ext_card(1'b0), .scr_n(7'd0), .scr_all(1'b0), .snd_req(1'b0), .snd_ln(26'd0), .snd_ok(),
	.mem_req(mem_req), .mem_write(mem_write), .mem_instr(mem_instr), .mem_size(mem_size), .mem_line(mem_line),
	.mem_addr(mem_addr), .mem_wdata(mem_wdata), .mem_fc(mem_fc), .mem_ack(mem_ack), .mem_burst(mem_burst),
	.mem_rdata(mem_rdata), .ipl_n(~ipl), .irq_v20(1'b0),
	.nresetout(), .vbr_out(), .cache_maint(), .debug_halted(halted), .debug_pc(dbg_pc)
);

//--------------------------------------------------------------------------
// memory and the bench registers
//--------------------------------------------------------------------------
logic [31:0] mem [0:(1 << 22) - 1];
logic [15:0] img [0:65535];
string       prog;

function automatic int lat(input logic [31:0] a);
	if (a[31:24] != 8'd0)                       lat = `DDRLAT;  // Zorro III (aliases the low 16 MB)
	else if (a[23:16] == 8'hDE)                 lat = 2;        // bench registers
	else if (a[23:21] >= 3'd1 && a[23:21] <= 3'd4) lat = FASTLAT;  // Zorro II fast RAM
	else                                        lat = CHIPLAT;  // chip bus: chip, slow, ROM, the rest
endfunction

int          cnt;
logic        busy;
logic [31:0] w_lo, w_hi, fetches, xinvs, pk_data, pk_addr, dreads;
int          pk_dly, pk_tail, pk_more;
int          sngap = 0, sn_cnt = 0, snbase = 'hC00;
logic  [5:0] sn_line = 6'd0;
logic        irq_on = 1'b0;
int          irqs = 0, irq_gap = 1000;
int          rstipl = 0, rstnmi = 0, nmis = 0;
int          pause = 0, longest = 0, stalled = 0;      // clocks since the last commit; clocks beyond PAUSE
int          bk = 0, bg = 0;       // burst beats still to come, clocks to the next
logic [31:0] ba;                   // the burst's line address and beat (A3:A2)
// (public: Verilator 5.020 otherwise loses the always_ff updates the initial
// loop polls -- as tb_ap68040.sv's result)
logic        done  /*verilator public_flat_rw*/ = 1'b0;
logic [31:0] fails /*verilator public_flat_rw*/ = 32'd0;
int          cycles = 0;

always_ff @(posedge clk) begin
	mem_ack   <= 1'b0;
	mem_burst <= 1'b0;
	snoop_stb <= 1'b0;
	cycles    <= cycles + 1;
	if (dut.core.fetch.inv_c2 && |dut.core.fetch.hw_r) xinvs <= xinvs + 32'd1;
	if (nreset) begin
		pause <= dut.core.cmt[0].valid || done ? 0 : pause + 1;
		if (pause > longest) longest <= pause;
		if (pause > PAUSE) stalled <= stalled + 1;
	end
	if (irq_on && ipl == 3'd0) begin
		if (irq_gap > 0) irq_gap <= irq_gap - 1;
		else begin ipl <= 3'($urandom_range(6, 1)); irqs <= irqs + 1; irq_gap <= $urandom_range(3000); end
	end
	if (dut.core.cmt[0].valid && dut.core.cmt[0].exc && dut.core.cmt[0].last && dut.core.cmt[0].vec == 8'd31) nmis <= nmis + 1;
	if (pk_tail > 0) pk_tail <= pk_tail - 1;
	if (pk_dly > 0) pk_dly <= pk_dly - 1;
	if (pk_dly == SNDLY) mem[pk_addr[23:2]] <= pk_data;
	if (pk_dly == 1) begin
		snoop_stb  <= 1'b1;
		snoop_addr <= {pk_addr[31:1], 1'b0};
		pk_tail    <= PKTAIL;
	end
	// +sngap
	else if (nreset && sngap != 0) begin
		if (sn_cnt >= sngap - 1) begin
			sn_cnt     <= 0;
			sn_line    <= sn_line + 6'd1;
			snoop_stb  <= 1'b1;
			snoop_addr <= 32'(snbase) + {22'd0, sn_line, 4'd0};
		end
		else sn_cnt <= sn_cnt + 1;
	end
	if (!nreset) begin
		busy <= 1'b0;
		bk   <= 0;
	end
	else if (bk > 0) begin
		// the rest of a burst
		if (bg > 1) bg <= bg - 1;
		else begin
			logic [31:0] na;
			na = {ba[31:4], ba[3:2] + 2'd1, 2'b00};
			ba        <= na;
			mem_rdata <= mem[na[23:2]];
			mem_ack   <= 1'b1;
			mem_burst <= 1'b1;
			bk        <= bk - 1;
			bg        <= `BGAP;
		end
	end
	else if (mem_req && !busy && !mem_ack) begin
		busy <= 1'b1;
		cnt  <= lat(mem_addr);
	end
	else if (busy) begin
		if (cnt > 1) cnt <= cnt - 1;
		else begin
			logic [31:0] a, w, r;
			a = mem_addr;
			w = mem[a[23:2]];
			busy    <= 1'b0;
			mem_ack <= 1'b1;
			if (mem_write && a[31:21] == '0) begin snoop_stb <= 1'b1; snoop_addr <= a; end
			if (mem_instr && !mem_write && a >= w_lo && a < w_hi) fetches <= fetches + 32'd1;
			if (!mem_instr && !mem_write && a[31:24] != 8'd0) dreads <= dreads + 32'd1;
			if (`BURSTM && mem_line && a[31:24] != 8'd0) begin
				mem_burst <= 1'b1;
				bk        <= 3;
				bg        <= `BGAP;
				ba        <= a;
			end
			if (a[31:16] == 16'h00DE) begin
				// bench registers
				r = 32'd0;
				case (a[7:0])
					8'h18: begin
						r = fetches;
						if (!mem_write) $display("  fetch transfers [%h, %h): %0d (cycle %0d, a %h size %0d fc %0d pc %h)", w_lo, w_hi, fetches, cycles, a, mem_size, mem_fc, dbg_pc);
					end
					8'h1C: r = xinvs;
					8'h30: begin   // data reads above 16 MB (t_ddr3.s)
						r = dreads;
						if (!mem_write) $display("  data reads above 16 MB: %0d (cycle %0d)", dreads, cycles);
					end
					8'h34: r = {15'd0, irq_on, 16'd0};
					8'h38: r = irqs;
					8'h2C: r = {16'd0, 16'(pk_dly != 0 || pk_tail != 0)};
					default: ;
				endcase
				if (mem_write) begin
					case (a[7:0])
						8'h00: begin
							fails <= fails | (32'd1 << mem_wdata[4:0]);
							$display("test %0d FAILED (pc %h, cycle %0d)", mem_wdata[15:0], dbg_pc, cycles);
						end
						8'h02: if (mem_wdata[15:0] == 16'h600D) done <= 1'b1;
						8'h10: w_lo <= mem_wdata;
						8'h14: w_hi <= mem_wdata;
						8'h18: fetches <= 32'd0;
						8'h1C: xinvs <= 32'd0;
						8'h30: dreads <= 32'd0;
						8'h20: pk_data <= mem_wdata;
						8'h24: begin
							pk_addr <= mem_wdata;
							pk_dly  <= SNDLY + pk_more;
							pk_more <= 0;
						end
						8'h28: ichip_ena <= mem_wdata[0];
						8'h3C: pk_more <= mem_wdata;
						8'h34: begin ipl <= 3'd0; if (!mem_wdata[0]) irq_on <= 1'b0; end
						default: ;
					endcase
				end
				mem_rdata <= (mem_size == 2'd2) ? r : (mem_size == 2'd1) ? {16'd0, a[1] ? r[15:0] : r[31:16]} : 32'd0;
			end
			else if (mem_write) begin
				case (mem_size)
					2'd0: case (a[1:0])
						2'd0: mem[a[23:2]] <= {mem_wdata[7:0], w[23:0]};
						2'd1: mem[a[23:2]] <= {w[31:24], mem_wdata[7:0], w[15:0]};
						2'd2: mem[a[23:2]] <= {w[31:16], mem_wdata[7:0], w[7:0]};
						2'd3: mem[a[23:2]] <= {w[31:8], mem_wdata[7:0]};
					endcase
					2'd1: mem[a[23:2]] <= a[1] ? {w[31:16], mem_wdata[15:0]} : {mem_wdata[15:0], w[15:0]};
					default: mem[a[23:2]] <= mem_wdata;
				endcase
			end
			else begin
				case (mem_size)
					2'd0: mem_rdata <= {24'd0, w[8 * (3 - a[1:0]) +: 8]};
					2'd1: mem_rdata <= {16'd0, a[1] ? w[15:0] : w[31:16]};
					default: mem_rdata <= w;
				endcase
			end
		end
	end
end

// a write must never be cached-allowed, nor any transfer outside the windows
always_ff @(posedge clk)
	if (nreset && mem_ack && dut.core.mem_cach) begin
		logic [31:0] a;
		a = mem_addr;
		if (!mem_instr && !(a[31:24] == 8'd0 && a[23:21] >= 3'd1 && a[23:21] <= 3'd4) && !(16'(`Z3BLK) >> a[31:28] & 16'd1)) begin
			$display("FAIL: a data transfer outside fast RAM may be cached: %h", a);
			fails <= fails | 32'h8000_0000;
		end
		if (a[31:16] == 16'h00DE) begin
			$display("FAIL: a device register transfer may be cached: %h", a);
			fails <= fails | 32'h8000_0000;
		end
	end

initial begin
	int n;
	logic [31:0] may;
	for (int i = 0; i < (1 << 22); i++) mem[i] = 32'd0;
	for (int i = 0; i < 65536; i++) img[i] = 16'd0;
	if (!$value$plusargs("prog=%s", prog)) begin
		$display("FAIL: +prog=<hex>");
		$finish;
	end
	void'($value$plusargs("sngap=%d", sngap));
	void'($value$plusargs("snbase=%h", snbase));
	irq_on = $test$plusargs("irq") != 0;
	void'($value$plusargs("rstipl=%d", rstipl));
	void'($value$plusargs("rstnmi=%d", rstnmi));
	$readmemh(prog, img);
	for (int i = 0; i < 32768; i++) mem[i] = {img[2 * i], img[2 * i + 1]};
	w_lo = 32'd0; w_hi = 32'd0; fetches = 32'd0; dreads = 32'd0; xinvs = 32'd0; pk_dly = 0; pk_more = 0; pk_tail = 0;
	snoop_addr = 32'd0; mem_rdata = 32'd0;
	if (rstipl != 0) ipl = 3'd7;
	repeat (20) @(posedge clk);
	nreset = 1'b1;
	n = 0;
	if (rstipl != 0) begin repeat (rstipl) @(posedge clk); #1 ipl = 3'd0; end
	if (rstnmi != 0) begin repeat (rstnmi) @(posedge clk); #1 ipl = 3'd7; repeat (2000) @(posedge clk); #1 ipl = 3'd0; end
	while (!done && !halted && n < 20000000) begin
		@(posedge clk);
		n++;
	end
	$display("cpu stalled clocks %0d of %0d (beyond %0d in one pause), longest pause %0d, %0d interrupts", stalled, cycles, PAUSE, longest, irqs);
	if (nmis != 0) $display("FAIL: %0d level 7 interrupts", nmis);
	may = $test$plusargs("slow") ? 32'h402 : 32'd0;
	if (done && nmis == 0 && (fails & ~may) == 32'd0 && stalled * 100 < cycles) $display("PASS %s cycles=%0d", prog, cycles);
	else $display("FAIL %s mask=%h done=%0d halted=%0d cycles=%0d pc=%h", prog, fails, done, halted, cycles, dbg_pc);
	$finish;
end

endmodule
