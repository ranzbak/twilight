// maggie_fifo: 2^A words, the oldest one in the output register (q while valid).
// room: fewer than LIMIT words were in the memory two clocks ago; LIMIT leaves space for what is still under way.
module maggie_fifo #(
    parameter W = 8,
    parameter A = 5,
    parameter LIMIT = 24,
    parameter STYLE = "distributed"
) (
    input              clk,
    input              rst,
    input              wr,
    input      [W-1:0] d,
    output reg         room,
    output reg         valid,
    output reg [W-1:0] q,
    input              rd
);
(* ram_style = STYLE *) reg [W-1:0] mem [0:(1<<A)-1];
reg  [A:0] wp, rp;
wire [A:0] n = wp - rp;
wire load = (wp != rp) && (!valid || rd);
always @(posedge clk) begin
    if (wr) mem[wp[A-1:0]] <= d;
    if (load) q <= mem[rp[A-1:0]];
    if (rst) begin
        wp <= 0; rp <= 0; valid <= 1'b0; room <= 1'b0;
    end else begin
        if (wr) wp <= wp + 1'b1;
        if (load) rp <= rp + 1'b1;
        valid <= load || (valid && !rd);
        room  <= n < LIMIT;
    end
end
endmodule
