// The HRTmon freeze releases held keys first (amiga_keyboard.v: kbd_release_gate
// + freeze_release).  A small CIA-A/AmigaOS model takes key_strobe into SDR and,
// when "on", reads it OSLAT clocks later (keyack) and logs the code it got.
// Rule checked: at the freeze pulse the OS holds no key, the table is empty,
// and the pulse comes exactly once per freeze key press.
`timescale 1ns/1ps
module kbd_freeze_tb;

reg clk = 0;
always #70 clk = ~clk;          // ~7 MHz, clk7_en every cycle
wire clk7_en = 1'b1;
reg  reset = 1;

reg        strobe_a = 0;
reg  [7:0] code_a = 0;
reg        disabled = 0;
reg        freeze_key = 0;
reg        os_on = 1;
localparam OSLAT = 40;

wire pass_a, pass_b, inject, clr, fire;
wire [6:0] idx;
wire [127:0] down;              // the gate's table
wire [127:0] down_o;
`ifndef CHIPSET_LUTRAM
 `define CHIPSET_LUTRAM 0
`endif
genvar k;
generate for (k = 0; k < 128; k = k + 1) if (`CHIPSET_LUTRAM) assign down[k] = gate.g_ram.mem[k]; else assign down[k] = gate.down[k]; endgenerate

kbd_release_gate #(.CHIPSET_LUTRAM(`CHIPSET_LUTRAM)) gate (
  .clk(clk), .clk7_en(clk7_en), .reset(reset), .disabled(disabled),
  .strobe_a(strobe_a), .code_a(code_a), .strobe_b(1'b0), .code_b(8'h00),
  .pass_a(pass_a), .pass_b(pass_b), .clr(clr), .clr_idx(idx), .down_o(down_o));

reg keyack = 0;
freeze_release #(.RTO(17'd2000), .GAP(17'd200)) fz (
  .clk(clk), .clk7_en(clk7_en), .reset(reset), .freeze_key(freeze_key),
  .down(down_o), .busy(pass_a || pass_b), .keyack(keyack),
  .inject(inject), .idx(idx), .clr(clr), .fire(fire));

// CIA-A SDR + the OS keyboard handler
reg  [7:0] sdr = 0;
reg        pend = 0;
integer    lat = 0;
reg [127:0] os_down = 0;        // what AmigaOS believes is held
integer    fires = 0, errors = 0, injects = 0;

always @(posedge clk) begin
  keyack <= 0;
  if (pass_a) begin
    sdr <= code_a; pend <= 1; lat <= OSLAT;
  end else if (inject) begin
    sdr <= {1'b1, idx}; pend <= 1; lat <= OSLAT; injects <= injects + 1;
  end else if (pend && os_on) begin
    if (lat == 0) begin
      keyack <= 1; pend <= 0;
      os_down[sdr[6:0]] <= !sdr[7];
    end else
      lat <= lat - 1;
  end
  if (fire) begin
    fires <= fires + 1;
    if (os_on && os_down != 0) begin
      $display("FAIL: freeze with keys held by the OS: %h", os_down); errors = errors + 1;
    end
    if (down != 0) begin
      $display("FAIL: freeze with the table not empty: %h", down); errors = errors + 1;
    end
  end
end

task key(input [7:0] c);
  begin
    @(negedge clk); strobe_a = 1; code_a = c;
    @(negedge clk); strobe_a = 0;
    repeat (OSLAT + 10) @(negedge clk);
  end
endtask

task freeze(input integer wait_cycles);
  integer f0;
  begin
    f0 = fires;
    @(negedge clk); freeze_key = 1;
    repeat (wait_cycles) @(negedge clk);
    freeze_key = 0;
    repeat (20) @(negedge clk);
    if (fires != f0 + 1) begin
      $display("FAIL: %0d freeze pulses, want 1", fires - f0); errors = errors + 1;
    end
  end
endtask

integer t, i0;
initial begin
  repeat (130) @(negedge clk); reset = 0;
  repeat (5) @(negedge clk);

  // T1 Ctrl held, freeze
  key(8'h63);
  i0 = injects; freeze(3000);
  if (injects - i0 != 1) begin $display("FAIL T1: %0d releases sent, want 1", injects - i0); errors = errors + 1; end
  if (os_down[7'h63]) begin $display("FAIL T1: Ctrl still held by the OS"); errors = errors + 1; end
  key(8'hE3);   // the physical release, inside HRTmon

  // T2 nothing held: the pulse comes at once (128-entry scan)
  i0 = injects;
  @(negedge clk); freeze_key = 1; t = 0;
  while (fires == 0 + 1 && t < 400) begin @(negedge clk); t = t + 1; end
  repeat (200) @(negedge clk); freeze_key = 0; repeat (20) @(negedge clk);
  if (fires != 2) begin $display("FAIL T2: %0d pulses in all, want 2", fires); errors = errors + 1; end
  if (injects != i0) begin $display("FAIL T2: a release sent with nothing held"); errors = errors + 1; end

  // T3 Ctrl + LAlt held
  key(8'h63); key(8'h64);
  i0 = injects; freeze(3000);
  if (injects - i0 != 2) begin $display("FAIL T3: %0d releases, want 2", injects - i0); errors = errors + 1; end
  key(8'hE3); key(8'hE4);

  // T4 keyboard interrupt off (no keyack): the freeze still comes, after the timeout
  key(8'h63);
  os_on = 0;
  freeze(6000);
  os_on = 1; pend = 0;
  if (down != 0) begin $display("FAIL T4: table not empty after the timeout"); errors = errors + 1; end
  os_down = 0;

  // T5 a key event lands while a release waits for its keyack: sent again
  key(8'h63);
  i0 = injects;
  @(negedge clk); freeze_key = 1;
  wait (inject); repeat (5) @(negedge clk);       // the release is in SDR, not read yet
  strobe_a = 1; code_a = 8'h20; @(negedge clk); strobe_a = 0;   // 'A' down overwrites it
  repeat (6000) @(negedge clk); freeze_key = 0; repeat (20) @(negedge clk);
  if (fires != 5) begin $display("FAIL T5: %0d pulses in all, want 5", fires); errors = errors + 1; end
  if (os_down != 0) begin $display("FAIL T5: OS holds %h", os_down); errors = errors + 1; end
  if (injects - i0 < 3) begin $display("FAIL T5: %0d releases, want Ctrl twice + A", injects - i0); errors = errors + 1; end

  // T6 OSD open: a press is blocked, the release of a held key passes (unchanged)
  key(8'h63); disabled = 1;
  key(8'h21);
  if (os_down[7'h21]) begin $display("FAIL T6: a press reached the OS with the OSD open"); errors = errors + 1; end
  key(8'hE3);
  if (os_down[7'h63]) begin $display("FAIL T6: the held key's release was blocked"); errors = errors + 1; end
  disabled = 0;

  if (errors == 0) $display("PASS (%0d freezes, %0d releases sent)", fires, injects);
  else             $display("FAIL (%0d errors)", errors);
  $finish;
end

endmodule
