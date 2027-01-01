// honig_regs: the registers of the span unit, $DFF250-$DFF28F, and the job that waits (doc/honig.md, plan/honig/README.md).
//
// There is no copy of the registers for the waiting job: while one waits the CPU's next write is held (reg_busy), so the registers
// ARE the waiting job.  honig_span reads them over one port, a long a clock, and then says job_taken.
//
// reg_we is a strobe of one clock; it may come in a clock where reg_busy is low, or was low the clock before (a wrapper with a
// registered strobe).  The register behind it holds that write until the waiting job is taken: no write is lost.
//
// The Copper's words (rtl/eaga/eaga_tap.v) go into the same register, in the first clock in which the CPU writes nothing and neither a
// write nor a job waits.  Nothing holds the Copper: if its next word, for whatever unit, comes before that, this one is lost.
module honig_regs #(
    parameter [15:0] BOARD = 16'h0510,      // $DFF3FC: board 5 = V4 standalone (guess: which V4 is ours to say), clock = 16 x 7.09 MHz
    parameter [15:0] CORE  = 16'd12847      // $DFF3EA: decimal core number, below the divide core's 12857 (STUDY.md, section 2)
) (
    input             clk,
    input             reset_n,
    // CPU
    input             reg_we,
    input             reg_long,             // 1: a long at an address with bit 1 = 0;  0: a word, in reg_d[15:0].  Nothing else may come here
    input      [5:1]  reg_a,                // address bits, in reads too
    input      [31:0] reg_d,
    output            reg_busy,             // hold the next write
    // Copper: x_tgl changes with each of its words, x_hit: it is one for $DFF250-$DFF28F; they stand until the next one
    input             x_tgl,
    input             x_hit,
    input      [5:1]  x_a,
    input      [15:0] x_d,
    output            x_we,                 // this clock takes it
    output     [15:0] reg_q,                // the word at reg_a: $DFF264 status, $DFF3EA, $DFF3FC (decoded outside); others undefined
    output            busy,                 // until the last write of the last job is accepted
    // honig_mem
    input             bad_addr,
    output reg        bad_clr,
    // honig_span
    output reg        job,                  // a job waits
    output reg        job_tex,              // one of TEXTPT, TEXMIP, TEXMODE, TEXLightcolor was written since the last job
    output reg        job_new,              // TEXTPT was
    output reg        job_cont,             // bit 15 of its length
    output reg [10:0] job_len,
    input             job_taken,
    input      [3:0]  rd_a,                 // bits 5-2 of the address
    output     [31:0] rd_q,
    input             span_busy             // a job runs, or its pixels are not in memory yet
);
localparam [3:0] TEXTPT = 4'h4, TEXSTRT = 4'h7, TEXMIP = 4'h8, TEXDMOD = 4'h9, TEXCOL = 4'h1;   // address bits 5-2

reg         w_v = 1'b0;
reg         w_long;
reg  [5:1]  w_a;
reg  [31:0] w_d;
wire        put     = w_v && !job;
reg         x_seen = 1'b0, x_due = 1'b0;
wire        x_new   = x_tgl != x_seen;
assign      x_we    = x_due && !x_new && !reg_we && !reg_busy;
wire        in_long = reg_long && !x_we;
wire [5:1]  in_a    = x_we ? x_a : reg_a;
wire [15:0] in_lo   = x_we ? x_d : reg_d[15:0];
wire        in_dmod = in_a[5:2] == TEXDMOD;
wire        dmod    = w_a[5:2] == TEXDMOD;
wire        cpu_lo  = w_long || w_a[1];
// The step's long has a free upper half ($DFF264): it takes the sign, so that every long is ready to be added.
wire        we_hi   = put && (dmod ? cpu_lo : w_long || !w_a[1]);
wire        we_lo   = put && cpu_lo;
wire        go      = we_lo && w_a[5:2] == TEXSTRT;

always @(posedge clk) begin
    x_seen <= x_tgl;
    x_due  <= reset_n && (x_new ? x_hit : x_due && !x_we);
    if (reg_we || x_we) begin
        w_long <= in_long;
        w_a    <= in_a;
        w_d    <= {in_dmod ? {16{in_lo[15]}} : in_long ? reg_d[31:16] : in_lo, in_lo};
    end
    if (go) begin
        job_len  <= w_d[10:0];
        job_cont <= w_d[15];
    end
    bad_clr <= put && dmod && !cpu_lo;
    if (!reset_n) begin
        w_v     <= 1'b0;
        job     <= 1'b0;
        job_tex <= 1'b1;
        job_new <= 1'b1;
    end else begin
        w_v <= reg_we || x_we || (w_v && job);
        job <= go || (job && !job_taken);
        if (put && (w_a[5:2] == TEXTPT || w_a[5:2] == TEXMIP || w_a[5:2] == TEXCOL)) job_tex <= 1'b1;
        else if (job_taken) job_tex <= 1'b0;
        if (put && w_a[5:2] == TEXTPT) job_new <= 1'b1;
        else if (job_taken) job_new <= 1'b0;
    end
end

// 0 at power up, not cleared by a reset (guess).
(* ram_style = "distributed" *) reg [15:0] hi [0:15];
(* ram_style = "distributed" *) reg [15:0] lo [0:15];
integer i;
initial for (i = 0; i < 16; i = i + 1) begin hi[i] = 16'd0; lo[i] = 16'd0; end
always @(posedge clk) begin
    if (we_hi) hi[w_a[5:2]] <= w_d[31:16];
    if (we_lo) lo[w_a[5:2]] <= w_d[15:0];
end
assign rd_q = {hi[rd_a], lo[rd_a]};

assign reg_busy = w_v || job;
assign busy     = reg_busy || span_busy;
assign reg_q    = reg_a[1] ? CORE : reg_a[4] ? BOARD : {14'd0, bad_addr, busy};
endmodule
