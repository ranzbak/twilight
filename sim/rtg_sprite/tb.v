// rtg_sprite bench (rtl/rtg/rtg_sprite.v): bash sim/rtg_sprite/run.sh
//
// The RTG pixel path of minimig_virtual_top.v around the sprite, copied: the
// fetch counter, rtg_pixel, the CLUT byte select, VGA_PIXEL's RTG term, the
// blank delays and the colour register (red_reg & co., with and without the
// sprite); VideoStream.vhd's read side (q registered from the read pointer,
// which rdreq advances) and akiko.vhd's CLUT register.
//
// The picture names its own pixels: HiColor (R5G6B5) word {y[5:0], x[9:0]},
// CLUT byte {y[0], x[6:0]} through a CLUT of {index, 0, 0}.  Sprite colours
// are none of those.  Every clock the colour register shows an RTG pixel, the
// colour without the sprite says which pixel (x, y) that is, and the bench
// requires the sprite's colour exactly where the sprite has an opaque pixel
// at (x, y), the picture's elsewhere: the sprite moves with the picture
// whatever the clock (HiColor stage 0, CLUT one later).  Per frame, every
// covered pixel that was shown must have shown the sprite (no empty pass).
//
// +clut      CLUT (8 bit) instead of HiColor
// +cpp=N     clk_114 per pixel (default 2)
// +door      EAGA (tb.EAGA = 1): and Apollo's old pointer after that, through its own door
// +pw=N      the fetch divider itself; CLUT with +pw=2: 1.5 clk_114 per pixel
// +w=N +h=N  active pixels / lines (default 320 x 40; CLUT at most 126 wide)
`timescale 1ns/1ps
module tb;
parameter EAGA = 0;

reg clk = 0;
always #4.4 clk = ~clk;

integer W = 320, H = 40, CPP = 2;
reg     CLUT = 0;
integer HB = 48, VB = 4;
integer HT, VT, PW;

// ---------------------------------------------------------------- timing
integer hcount = 0, vcount = 0, vboff = 0;
reg     hblank = 1, rtg_vblank = 1;
always @(posedge clk) begin
    if (hcount == HT - 1) begin
        hcount <= 0;
        vcount <= vcount == VT - 1 ? 0 : vcount + 1;
    end else
        hcount <= hcount + 1;
end
always @* begin
    hblank     = hcount < HB;
    rtg_vblank = vcount < VB || (vcount == VB && hcount < vboff);
end
wire [31:0] yc = vcount - VB; // the line whose words the FIFO holds

// ---------------------------------------------------------------- the top's RTG path (copied)
wire       rtg_ena = 1'b1;
wire       rtg_ext = 1'b0;
wire       rtg_16bit = 1'b1;
reg  [3:0] rtg_pixelwidth;
reg  [3:0] rtg_pixelctr = 0;
reg        rtg_clut_in_sel = 0, rtg_clut_in_sel_d = 0, rtg_pixel_d = 0;
reg        rtg_blank_d = 1, rtg_blank_d2 = 1;
wire       rtg_blank = rtg_vblank | hblank;
wire       rtg_clut = CLUT;
wire       rtg_pixel = (rtg_ena && (!rtg_blank || (!rtg_blank_d && rtg_ext)) &&
                        rtg_pixelctr == rtg_pixelwidth) ? 1'b1 : 1'b0;
wire       rtg_clut_pixel = rtg_clut_in_sel & !rtg_clut_in_sel_d;
always @(posedge clk) begin
    rtg_pixel_d <= rtg_pixel;
    rtg_blank_d <= rtg_blank;
    rtg_blank_d2 <= rtg_blank_d;
    rtg_clut_in_sel_d <= rtg_clut_in_sel;
    if (rtg_pixelctr == {1'b0, rtg_pixelwidth[3:1]})
        rtg_clut_in_sel <= 1'b1;
    if (rtg_blank || rtg_pixel) begin
        rtg_pixelctr <= 0;
        rtg_clut_in_sel <= 1'b0;
    end else
        rtg_pixelctr <= rtg_pixelctr + 1;
end

// VideoStream's read side: the words of line yc, word k (from 0 each blank)
integer    k = 0;
reg [15:0] rtg_dat = 0;
function [15:0] word(input integer y, input integer kk);
    if (CLUT) word = {y[0], 7'(2 * kk), y[0], 7'(2 * kk + 1)};
    else      word = {y[5:0], 10'(kk)};
endfunction
always @(posedge clk) begin
    if (rtg_pixel) k <= k + 1;
    if (hblank)    k <= 0;
    rtg_dat <= word(yc, k);
end

wire [7:0] rtg_clut_idx = rtg_clut_in_sel_d ? rtg_dat[7:0] : rtg_dat[15:8];
wire [7:0] rtg_r = rtg_16bit ? {rtg_dat[15:11], rtg_dat[15:13]} : {rtg_dat[14:10], rtg_dat[14:12]};
wire [7:0] rtg_g = rtg_16bit ? {rtg_dat[10:5], rtg_dat[10:9]} : {rtg_dat[9:5], rtg_dat[9:7]};
wire [7:0] rtg_b = {rtg_dat[4:0], rtg_dat[4:2]};
reg  [23:0] clut_rgb = 0;   // akiko.vhd: clut_rgb <= clut(idx), clut(i) = {i, 0, 0}
always @(posedge clk) clut_rgb <= {rtg_clut_idx, 16'h0};

// ---------------------------------------------------------------- the sprite
reg        reg_we = 0, img_we = 0;
reg [7:1]  a = 0;
reg [15:0] d = 0;
reg        col_we = 0, pimg_we = 0, pos_we = 0, pos_y = 0, app = 0;
reg [13:0] pos_d = 0;
wire       spr_on;
wire [23:0] spr_rgb;
rtg_sprite #(.EAGA(EAGA)) dut (
    .clk(clk), .reset_n(1'b1),
    .reg_we(reg_we), .img_we(img_we), .a(a), .d(d),
    .col_we(col_we), .pimg_we(pimg_we), .pos_we(pos_we), .pos_y(pos_y), .pos_d(pos_d), .app(app),
    .rep(1'b0), .np_we(1'b0), .np_win(1'b0), .np_a(10'd0), .np_d(16'd0), .half(),     // (the new pointer: sim/eaga/run.sh new)
    .x_tgl(1'b0), .x_hit(1'b0), .x_a(5'd0), .x_d(16'd0),                                  // (the Copper: sim/eaga/regs.sh ptr)
    .pix_adv(rtg_pixel_d | (rtg_clut_pixel & rtg_clut)),
    .blank(rtg_blank), .vblank(rtg_vblank), .clut(rtg_clut),
    .on(spr_on), .rgb(spr_rgb)
);

// the colour register, as minimig_virtual_top.v (red = green = blue = 0: the chipset)
wire [23:0] pic = rtg_clut ? clut_rgb : {rtg_r, rtg_g, rtg_b};
reg  [23:0] out = 0, pref = 0;
reg         show = 0;
always @(posedge clk) begin
    out  <= rtg_ena && !rtg_blank_d2 ? (spr_on ? spr_rgb : pic) : 24'h0;
    pref  <= rtg_ena && !rtg_blank_d2 ? pic : 24'h0;
    show <= rtg_ena && !rtg_blank_d2;
end

// ---------------------------------------------------------------- bus writes (akiko: level, then a gap)
task wr(input [8:0] addr, input [15:0] data, input img);
begin
    @(posedge clk);
    a <= addr[7:1]; d <= data;
    reg_we <= !img; img_we <= img;
    @(posedge clk); @(posedge clk);
    reg_we <= 0; img_we <= 0;
    @(posedge clk);
end
endtask

reg [23:0] C1 = 24'h01_23_45, C2 = 24'h0F_0E_0D, C3 = 24'h07_00_09;

// Apollo's: $DFF800 + a, $DFF300 + a on akiko's bus; the place, a clock a word
task awr(input [8:0] addr, input [15:0] data, input img);
begin
    @(posedge clk);
    a <= addr[7:1]; d <= data;
    pimg_we <= img; col_we <= !img;
    repeat (2) @(posedge clk);
    pimg_we <= 0; col_we <= 0;
    @(posedge clk);
end
endtask
task apos(input isy, input [15:0] v);
begin @(posedge clk); pos_we <= 1; pos_y <= isy; pos_d <= v[13:0]; @(posedge clk); pos_we <= 0; end
endtask
reg [1:0]  img [0:31][0:31];
integer    sx, sy, sen, szoom;
reg        started = 0, door = 0;    // door: Apollo's 16 x 16 pointer is the one shown

task load_image(input integer seed);
    integer r, c, s;
    reg [31:0] p0, p1;
begin
    s = seed;
    for (r = 0; r < 32; r = r + 1) begin
        p0 = 0; p1 = 0;
        for (c = 0; c < 32; c = c + 1) begin
            img[r][c] = $random(s);
            p0[31 - c] = img[r][c][0];
            p1[31 - c] = img[r][c][1];
        end
        wr(9'h100 + 8 * r + 0, p0[31:16], 1);
        wr(9'h100 + 8 * r + 2, p0[15:0], 1);
        wr(9'h100 + 8 * r + 4, p1[31:16], 1);
        wr(9'h100 + 8 * r + 6, p1[15:0], 1);
    end
end
endtask

function [1:0] e(input integer x, input integer y);
    integer rx, ry, n;
begin
    rx = x - sx; ry = y - sy; n = door ? 16 : szoom ? 64 : 32;
    if (door) e = (sen && rx >= 0 && rx < n && ry >= 0 && ry < n) ? img[ry][rx] : 2'd0;
    else e = (sen && rx >= 0 && rx < n && ry >= 0 && ry < n) ?
        img[szoom ? ry / 2 : ry][szoom ? rx / 2 : rx] : 2'd0;
end
endfunction

task load_apollo(input integer seed);
    integer r, c, s;
    reg [15:0] p0, p1;
begin
    s = seed;
    for (r = 0; r < 16; r = r + 1) begin
        for (c = 0; c < 16; c = c + 1) begin
            img[r][c] = $random(s);
            p0[15 - c] = img[r][c][0];
            p1[15 - c] = img[r][c][1];
        end
        awr(4 * r, p0, 1); awr(4 * r + 2, p1, 1);
    end
end
endtask

// ---------------------------------------------------------------- the check
integer errors = 0, oline = -1, frames = 0, sprpix = 0, total_spr = 0, skipped = 0;
reg     show_d = 0;
reg     refseen [0:127][0:1023];
reg     sprseen [0:127][0:1023];
integer x, y, i, j, ol;
reg [1:0] ev;
reg [23:0] want;
always @(posedge clk) begin
    show_d <= show;
    if (rtg_vblank && !show) oline <= -1;   // not before the last line has left the register
    else if (show && !show_d) oline <= oline + 1;
    ol = (show && !show_d) ? oline + 1 : oline;   // this clock's line
    if (show && ol >= 0) begin
        if (CLUT) begin
            x = pref[22:16]; y = ol;
            if (pref[15:0] != 0 || pref[23] != ol[0]) begin skipped = skipped + 1; y = -1; end
        end else begin
            x = {pref[23:19], pref[15:10], pref[7:3]} & 10'h3ff;
            y = {pref[23:19], pref[15:10], pref[7:3]} >> 10;
            if (y != (ol & 63)) begin skipped = skipped + 1; y = -1; end
            else y = ol;
        end
        if (y >= 0) begin
            ev = e(x, y);
            want = ev == 1 ? C1 : ev == 2 ? C2 : ev == 3 ? C3 : pref;
            refseen[y][x] = 1;
            if (ev != 0) sprseen[y][x] = 1;
            if (out != want) begin
                errors = errors + 1;
                if (errors < 10)
                    $display("FAIL frame %0d (%0d,%0d): out %06x want %06x (sprite %0d at %0d,%0d en %0d zoom %0d)",
                             frames, x, y, out, want, ev, sx, sy, sen, szoom);
            end
        end
    end
end

task frame_check;
begin
    sprpix = 0;
    for (j = 0; j < H; j = j + 1)
        for (i = 0; i <= W; i = i + 1) begin
            if (refseen[j][i] && e(i, j) != 0) begin
                sprpix = sprpix + 1;
                if (!sprseen[j][i]) begin
                    errors = errors + 1;
                    $display("FAIL frame %0d: (%0d,%0d) shown without its sprite pixel", frames, i, j);
                end
            end
            if (i < W && !refseen[j][i]) begin
                errors = errors + 1;
                if (errors < 10) $display("FAIL frame %0d: pixel (%0d,%0d) never shown", frames, i, j);
            end
            refseen[j][i] = 0; sprseen[j][i] = 0;
        end
    total_spr = total_spr + sprpix;
    $display("frame %0d: sprite at %0d,%0d en %0d zoom %0d vblank+%0d: %0d sprite pixels shown",
             frames, sx, sy, sen, szoom, vboff, sprpix);
    frames = frames + 1;
end
endtask

// Apollo's, at (nx, ny) of the picture; off: bit 13
task apo(input integer nx, input integer ny, input integer noff, input integer nvboff);
begin
    wait (vcount == 0 && hcount == 8);
    if (started) frame_check;
    started = 1; door = 1;
    sx = nx; sy = ny; sen = !noff; szoom = 0; vboff = nvboff;
    apos(0, (noff ? 16'h2000 : 16'd0) + nx + 16);
    apos(1, (noff ? 16'h2000 : 16'd0) + ny + 8);       // (both, as the drivers' 16383: the later one counts)
    @(posedge clk);
end
endtask

// one frame per position: set during the vblank, checked in the next one
task pos(input integer nx, input integer ny, input integer nen, input integer nzoom, input integer nvboff);
begin
    wait (vcount == 0 && hcount == 8);   // the last line has left the colour register
    if (started) frame_check;  // the frame before (none before the first)
    started = 1;
    sx = nx; sy = ny; sen = nen; szoom = nzoom; vboff = nvboff;
    wr(9'h080, nx[15:0], 0);
    wr(9'h082, ny[15:0], 0);
    wr(9'h084, nen[15:0], 0);
    wr(9'h086, nzoom[15:0], 0);
    @(posedge clk);
end
endtask

initial begin
    if ($test$plusargs("clut")) CLUT = 1;
    if ($value$plusargs("cpp=%d", CPP)) ;
    if ($value$plusargs("w=%d", W)) ;
    if ($value$plusargs("h=%d", H)) ;
    if (CLUT && W > 126) W = 126;
    PW = CLUT ? 2 * CPP - 1 : CPP - 1;
    if ($value$plusargs("pw=%d", PW)) ;
    rtg_pixelwidth = PW;
    HT = HB + (CLUT ? W * (PW + 1) / 2 : W * CPP);
    VT = VB + H;
    for (j = 0; j < 128; j = j + 1)
        for (i = 0; i < 1024; i = i + 1) begin refseen[j][i] = 0; sprseen[j][i] = 0; end
    $display("rtg_sprite bench: %s, %0d clk/pixel (pixelwidth %0d), %0d x %0d",
             CLUT ? "CLUT" : "HiColor", CPP, PW, W, H);
    sx = 0; sy = 0; sen = 0; szoom = 0;
    // the first vblank: colours and image (also checks they need no frame latch)
    wait (vcount == 0 && hcount == 1);
    wr(9'h088, C1[23:16], 0); wr(9'h08A, C1[15:0], 0);
    wr(9'h08C, C2[23:16], 0); wr(9'h08E, C2[15:0], 0);
    wr(9'h090, C3[23:16], 0); wr(9'h092, C3[15:0], 0);
    load_image(1);
    wait (vcount == VB + 1);
    pos(10, 5, 1, 0, 0);            // inside
    pos(-7, 3, 1, 0, 1);            // left edge
    pos(W - 9, 6, 1, 0, 2);         // right edge
    pos(20, -11, 1, 0, 3);          // top edge
    pos(40, H - 6, 1, 0, 5);        // bottom edge
    pos(-20, -20, 1, 1, 0);         // zoom, top left corner
    pos(W - 40, H - 30, 1, 1, 7);   // zoom, right and bottom edges
    pos(W - 5, H - 3, 1, 0, 1);     // bottom right corner
    pos(0, 0, 1, 0, 2);             // the origin
    pos(5, 5, 0, 0, 0);             // off
    pos(-32, 2, 1, 0, 0);           // just out at the left
    pos(W + 1, 2, 1, 0, 0);         // out at the right
    pos(3, -32, 1, 0, 0);           // just out at the top
    wait (vcount == 0 && hcount == 8);   // the last line has left the colour register
    frame_check;
    // a new image, written in the vblank
    wait (vcount == 0 && hcount == 9);
    load_image(7);
    pos(-3, 2, 1, 0, 4);
    pos(W / 2, H / 2, 1, 1, 6);
    wait (vcount == 0 && hcount == 8);   // the last line has left the colour register
    frame_check;
    if ($test$plusargs("door")) begin
        wait (vcount == 0 && hcount == 9);
        started = 0; load_apollo(3);
        C1 = 24'h11_22_33; C2 = 24'h00_FF_00; C3 = 24'hEE_00_DD;
        awr(9'h0A2, 16'h0123, 0); awr(9'h0A4, 16'h00F0, 0); awr(9'h0A6, 16'hFE0D, 0);
        apo(10, 5, 0, 0);
        app = 1;                        // in Apollo's sizes too
        apo(-7, 3, 0, 1);               // left edge
        apo(W - 9, 6, 0, 2);            // right
        apo(20, -8, 0, 3);              // top: Y + 8 = 0
        apo(40, H - 6, 0, 5);           // bottom
        apo(-16, 2, 0, 0);              // X + 16 = 0: just out
        apo(W + 1, 2, 0, 0);
        apo(5, 5, 1, 0);                // hidden
        apo(0, 0, 0, 2);
        app = 0;
        wait (vcount == 0 && hcount == 8);
        frame_check;
        // the driver's again: its place and size as it left them, its image and colours loaded anew
        wait (vcount == 0 && hcount == 9);
        started = 0; door = 0;
        C1 = 24'h01_23_45; C2 = 24'h0F_0E_0D; C3 = 24'h07_00_09;
        load_image(11);
        wr(9'h088, C1[23:16], 0); wr(9'h08A, C1[15:0], 0);
        wr(9'h08C, C2[23:16], 0); wr(9'h08E, C2[15:0], 0);
        wr(9'h090, C3[23:16], 0); wr(9'h092, C3[15:0], 0);
        sx = W / 2; sy = H / 2; sen = 1; szoom = 1; started = 1;
        app = 1;                        // but not in Apollo's sizes
        sen = 0;
        wait (vcount == 1); wait (vcount == 0 && hcount == 8);
        frame_check;
        app = 0; sen = 1;
        wait (vcount == 1); wait (vcount == 0 && hcount == 8);
        frame_check;
    end
    if (total_spr < 1000) begin
        errors = errors + 1;
        $display("FAIL only %0d sprite pixels in all frames", total_spr);
    end
    if (skipped > (frames + 2) * H) begin   // about one a line (and the unchecked frames)
        errors = errors + 1;
        $display("FAIL %0d clocks not decoded (more than the one a line past the last pixel)", skipped);
    end
    $display("%s: %0d errors, %0d frames, %0d sprite pixels, %0d clocks past the line",
             errors ? "FAIL" : "PASS", errors, frames, total_spr, skipped);
    $finish;
end

endmodule
