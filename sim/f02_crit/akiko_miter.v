// Critic's proof (F02): the chunky-to-planar converter before and after 7c77a347, side by side, k=1 induction.
// The master keeps req and wr until the acknowledge (TG68K.vhd does).  Any order of reads and writes, no limit in time.
module miter(input clk, input req, input wr, input [15:0] d);
  wire [15:0] qo, qn; wire acko, ackn;
  wire req_d, done; wire [3:0] o_wp, o_rp, wp, nxt; wire [2:0] cnt; wire [15:0] col; wire [255:0] o_m; wire [127:0] even, odd;
  ct_old o(.clk(clk), .reset_n(1'b1), .d(d), .q(qo), .wr(wr), .req(req), .ack(acko), .x_req_d(req_d), .x_wp(o_wp), .x_rp(o_rp), .x_m(o_m));
  ct_new n(.clk(clk), .reset_n(1'b1), .d(d), .q(qn), .wr(wr), .req(req), .ack(ackn), .x_done(done), .x_wp(wp), .x_nxt(nxt), .x_cnt(cnt), .x_col(col),
           .x_even(even), .x_odd(odd));
  wire w = req_d && !done;                   // the old one has taken a read that the new one still waits with
  reg rd = 0;                                    // the last access the new one took was a read
  reg [2:0] age = 0;                             // clocks since then
  wire take = req && !done && (wr || cnt[2]);
  always @(posedge clk) begin
    if (take) begin rd <= !wr; age <= 0; end else if (age != 7) age <= age + 1;
  end
  function [15:0] word(input [3:0] r);           // what the old one shows at read pointer r, written out again from the table in its header
    integer i; reg [15:0] b;
    for (i = 0; i < 16; i = i + 1) begin b = buf_(r[0] ? 7 - i/2 : 15 - i/2); word[i] = b[7 + 8*(i%2) - r[3:1]]; end
  endfunction
  function [15:0] buf_(input [3:0] a); buf_ = a[0] ? odd[16*a[3:1] +: 16] : even[16*a[3:1] +: 16]; endfunction
  wire [15:0] e = word(-nxt - 4'd1);
  integer k; reg same;
  always @* begin same = 1; for (k = 0; k < 16; k = k + 1) if (o_m[16*(15-k) +: 16] != buf_(k)) same = 0; end
  always @* if (w) assume(req && !wr);
  always @* begin
    assert(same);
    assert(!done || req_d);
    assert(acko == req_d);
    assert(ackn == done);
    assert(o_rp == (w ? -nxt - 4'd1 : -nxt));
    assert(o_wp == (w ? 4'd0 : wp));
    assert(cnt <= 4);
    assert(cnt < 1 || col[3:0]   == (cnt == 1 ? e[15:12] : cnt == 2 ? e[11:8] : cnt == 3 ? e[7:4] : e[3:0]));
    assert(cnt < 2 || col[7:4]   == (cnt == 2 ? e[15:12] : cnt == 3 ? e[11:8] : e[7:4]));
    assert(cnt < 3 || col[11:8]  == (cnt == 3 ? e[15:12] : e[11:8]));
    assert(cnt < 4 || col[15:12] == e[15:12]);
    assert(cnt == (age > 4 ? 4 : age));
    // the claims
    if (!w && rd) assert(qn == qo);              // from the acknowledge of a read until the next access
    if (ackn && !acko) assert(0);
    if (w) assert(age <= 4);                     // it waits only if the access came less than five clocks after the last one
  end
endmodule
