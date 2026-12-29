// maggie_span: takes the waiting job from maggie_regs and steps it, a pixel a clock (doc/maggie.md, "A job"; plan/maggie/README.md, "Pixels").
//
// Loading, a long a clock over rd_q, step k:
//   0-2    TEXTPT, TEXMIP/TEXMODE, TEXLightcolor   only if one was written since the last job; waits first until the pipeline has no pixel.
//          Step 2 waits until everything drawn is in memory if this job may read it: as a texture (TEXTPT written, another size) or as depth values
//   3-7    U, V, Z, depth and target address       only if bit 15 of the length is 0
//   8-14   dU, dV, dZ, dstep, light, ddU, ddV      always
// Every accumulator is p <= (running ? p : 0) + x and the bus goes to x alone, first with the start value, then with the step, so nothing
// needs a load multiplexer.  U goes through dU's accumulator: x_u -> du -> u.
module maggie_span #(
    parameter MIP = 1,
    parameter ACC_DSP = "yes"               // the 32-bit accumulators in DSP blocks ("no": 224 LUTs more)
) (
    input             clk,
    input             reset_n,
    // maggie_regs
    input             job,
    input             job_tex,
    input             job_new,
    input             job_cont,
    input      [10:0] job_len,
    output            job_taken,
    output reg [3:0]  rd_a,
    input      [31:0] rd_q,
    output            span_busy,
    // maggie_draw
    output            px_valid,
    input             px_ready,
    output reg        px_first,
    output     [31:0] px_u,
    output     [31:0] px_v,
    output reg [3:0]  px_size,
    output     [7:0]  px_light,
    output     [15:0] px_z,
    output     [31:0] px_daddr,
    output     [31:0] px_zaddr,
    output reg [31:0] b_tex,
    output reg [3:0]  b_top,
    output reg [8:0]  b_mode,
    output reg [23:0] b_col,
    output reg        b_new,
    input             px_idle,              // no pixel in the pipeline
    input             idle,                 // and everything it drew is in memory
    output reg        hurry                 // a job waits for that (a clock late: idle is a long path)
);
localparam [3:0] K_TEX = 4'd0, K_FIRST = 4'd3, K_ALL = 4'd8, K_LAST = 4'd14, K_NONE = 4'd15;
reg  [3:0]  k = K_NONE;
reg  [11:0] left = 12'd0;                   // minus the pixels still to come
wire        run  = left[11];
wire        step = run && px_ready;
assign px_valid  = run;
assign job_taken = k == K_LAST;
assign span_busy = run || !idle;            // while a job is loaded it still counts as waiting
reg         other_top;                      // another size: the lines in the cache are of other places
wire        new_tex = job_new || other_top;
wire        hold2 = k == 4'd2 && !idle && (new_tex || b_mode[1]);
always @(posedge clk) hurry <= hold2;

always @(posedge clk) begin
    if (!reset_n) begin
        k    <= K_NONE;
        left <= 12'd0;
    end else begin
        if (k != K_NONE)
            k <= hold2 ? k : k == K_FIRST - 4'd1 && job_cont ? K_ALL : k + 4'd1;
        else if (job && !run && (px_idle || !job_tex))
            k <= job_tex ? K_TEX : job_cont ? K_ALL : K_FIRST;
        if (step || k == K_LAST)
            left <= (run ? left : {1'b1, ~job_len}) + 12'd1;
    end
end

always @* case (k)                          // address bits 5-2
    4'd0:    rd_a = 4'h4;                   // $DFF250 TEXTPT
    4'd1:    rd_a = 4'h8;                   // $DFF260 TEXMIP, TEXMODE
    4'd2:    rd_a = 4'h1;                   // $DFF284 light colour
    4'd3:    rd_a = 4'hc;                   // $DFF270 U
    4'd4:    rd_a = 4'hd;                   // $DFF274 V
    4'd5:    rd_a = 4'h2;                   // $DFF288 Z
    4'd6:    rd_a = 4'h6;                   // $DFF258 depth address
    4'd7:    rd_a = 4'h5;                   // $DFF254 target address
    4'd8:    rd_a = 4'he;                   // $DFF278 dU
    4'd9:    rd_a = 4'hf;                   // $DFF27C dV
    4'd10:   rd_a = 4'h3;                   // $DFF28C dZ
    4'd11:   rd_a = 4'h9;                   // $DFF264 sign of the target step, step
    4'd12:   rd_a = 4'h0;                   // $DFF280 light, dlight
    4'd13:   rd_a = 4'ha;                   // $DFF268 ddU
    default: rd_a = 4'hb;                   // $DFF26C ddV
endcase

// ---- the batch ----
reg mip;
always @(posedge clk) begin
    b_new <= k == 4'd2 && !hold2 && new_tex;
    if (k == 4'd1) other_top <= rd_q[19:16] != b_top;
    if (k == 4'd0) b_tex <= rd_q;
    if (k == 4'd1) {mip, b_top, b_mode} <= {rd_q[20], rd_q[19:16], rd_q[8:0]};
    if (k == 4'd2) b_col <= rd_q[23:0];
end

// ---- what is added ----
reg  [31:0] x_u, x_v, x_z, x_za, x_da;
reg  [15:0] x_l;
always @(posedge clk) begin
    if (k == 4'd3 || k == 4'd8 || k == 4'd13) x_u  <= rd_q;
    if (k == 4'd4 || k == 4'd9 || k == 4'd14) x_v  <= rd_q;
    if (k == 4'd5 || k == 4'd10)              x_z  <= rd_q;
    if (k == 4'd7 || k == 4'd11)              x_da <= rd_q;
    if (k == 4'd8)                            x_za <= 32'd2;
    else if (k == 4'd6)                       x_za <= rd_q;
    if (k == 4'd8)                            x_l  <= 16'd0;      // for the light itself at 12
    else if (k == 4'd12)                      x_l  <= rd_q[15:0];
end

// ---- the accumulators ----
wire [31:0] du, dv, z;
maggie_acc #(.DSP(ACC_DSP)) a_du (.clk(clk), .run(run), .ce(step || k == 4'd4 || k == 4'd9),  .x(x_u),  .p(du));
maggie_acc #(.DSP(ACC_DSP)) a_dv (.clk(clk), .run(run), .ce(step || k == 4'd5 || k == 4'd10), .x(x_v),  .p(dv));
maggie_acc #(.DSP(ACC_DSP)) a_u  (.clk(clk), .run(run), .ce(step || k == 4'd5),               .x(du),   .p(px_u));
maggie_acc #(.DSP(ACC_DSP)) a_v  (.clk(clk), .run(run), .ce(step || k == 4'd6),               .x(dv),   .p(px_v));
maggie_acc #(.DSP(ACC_DSP)) a_z  (.clk(clk), .run(run), .ce(step || k == 4'd6),               .x(x_z),  .p(z));
maggie_acc #(.DSP(ACC_DSP)) a_za (.clk(clk), .run(run), .ce(step || k == 4'd7),               .x(x_za), .p(px_zaddr));
maggie_acc #(.DSP(ACC_DSP)) a_da (.clk(clk), .run(run), .ce(step || (k == 4'd8 && !job_cont)), .x(x_da), .p(px_daddr));
assign px_z = z[31:16];

reg  [15:0] l;
always @(posedge clk)
    if (step || (k == 4'd12 && !job_cont)) l <= (run ? l : rd_q[31:16]) + x_l;
assign px_light = l[15:8];

// ---- level and first pixel ----
wire [3:0] level;                           // du and dv hold the job's steps from step 11 on, so it is there at 13
maggie_lod #(.MIP(MIP)) u_lod (.clk(clk), .du(du), .dv(dv), .size(b_top), .mip(mip), .level(level));
always @(posedge clk) begin
    if (k == K_LAST && !job_cont) px_size <= level;
    if (k == K_LAST)              px_first <= !job_cont;
    else if (step)                px_first <= 1'b0;
end
endmodule

module maggie_acc #(
    parameter DSP = "yes"
) (
    input             clk,
    input             run,
    input             ce,
    input      [31:0] x,
    output     [31:0] p
);
(* use_dsp = DSP *) reg [31:0] acc;
always @(posedge clk) if (ce) acc <= (run ? acc : 32'd0) + x;
assign p = acc;
endmodule
