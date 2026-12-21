# minimig.card 0.8: the deferred, batched cache push

Branch `rtg-push` (from rtg-final ec0a2219, card 0.7). Nothing here ran on the
board.

## 1. Why

The 68040-style data cache keeps the RTG window (forced write-through in the
core, `dc_wt`), and the core does not snoop the data cache for the blit
engine. Lines the engine overwrote must be invalidated before the CPU reads
them. Up to 0.7 the card did that **before every engine start**: CPUSHL per
destination line (<= PushMax = 192 lines) or CPUSHA, inside an exec
`Supervisor()` call, serially in front of the blit (~0.3 us a line, ~50 us a
CPUSHA, plus the Supervisor() trip). Scan-out reads DDR3 directly and
write-through keeps memory current, so the screen never needed it; only a
later CPU read of the destination does.

## 2. Design (0.8 default: "deferred")

- **Record, do not push.** Every engine path (FillRect, InvertRect,
  BlitRect, BlitRectNoMaskComplete through `BltStart`; BlitTemplate,
  BlitPattern's engine pattern, BlitPlanar2Chunky, DrawLine through
  `HwStart`) calls `DstPush` where it used to call `PushDC`. By default
  `DstPush` falls into `PendAdd`: the rectangle (first byte, bytes a row,
  rows, stride: PushDC's arguments) goes into `Pend`, a list of
  `PEND_MAX` = 8 entries with a running line count (PushDC's count). Past 8
  rectangles or past `PushMax` lines the batch collapses to "CPUSHA pending"
  (`PD_N` = -1). No Supervisor(), no cache instruction, ~30 instructions.
- **Push before the CPU touches video memory.** `BltSync` = `PendFlush`,
  then the old `BltIdle`. `WaitBlitter` (the BoardInfo hook) falls into it,
  and so does every place the driver lets the CPU at video memory: the
  "engine idle first" of every software fallback (FillRect, InvertRect,
  BlitRect, NoMask, BlitPattern `.all` and its 0.5 first-period path,
  BlitTemplate, BlitPlanar2Chunky, DrawLine `.soft`). The waits that only
  protect the engine's registers or template RAM (BltStart, HwStart, the
  template/P2C batch loops) stay plain `BltIdle`: no CPU access to video
  memory follows them.
- **One Supervisor() a batch**: `PendPush` takes the list, empties it, and
  pushes each rectangle with PushDC's rule (`PushRange`: CPUSHL per line of
  each row, or CTL_OLDPUSH's span rule) or one CPUSHA. 68020/030: one
  `CacheClearE` of the whole data cache.
- **Push first, then poll.** The push runs while the engine still works; the
  status read (and 0.5's SH_RUN skip, unchanged) comes after it. A pending
  push happens even when SH_RUN says no read is needed.
- **A/B switches** (BltCtl, next to the other `CTL_` EQUs):
  - bit 8 `CTL_PUSHFIRST` ($100): 0.7, `PushDC` before the start, nothing
    recorded;
  - bit 9 `CTL_PUSHAFTER` ($200): record, then `PendAfter` pushes right
    after the start, in the same call (the overlap without the batching);
  - both 0: deferred. `CTL_OLDPUSH` still picks the push rule in all three.
- **Counters** (`BltCnt` 30, 31; the block now says 32 counters, layout
  stays 2 because RtgBench finds the tunables through the count): 30
  deferred pushes done (batches: one Supervisor() or CacheClearE each), 31
  engine blits put in a batch. Blits a batch = 31 / 30. CPUSHA (10) and
  CPUSHL lines (11) count what was actually pushed, as before.

## 3. Why it is safe

1. **What needs the invalidate.** A cached line of the destination that the
   CPU holds from before (or loads during) the blit is stale once the engine
   writes. Only a CPU *read* of it can go wrong. Writes are write-through:
   memory gets the written bytes whatever the line holds.
2. **When.** Picasso96's contract (the P96 driver docs, already relied on by
   0.4-0.7): it calls `WaitBlitter` before the CPU touches board memory
   again. The card's own CPU accesses are its software fallbacks, which now
   go through `BltSync`. So every CPU read of an engine-written area comes
   after a `BltSync`, which pushes every rectangle recorded since the last
   one: any line read before or during the blit is invalidated there.
3. **Pushing while the engine writes.** A CPUSHL/CPUSHA of a clean line is
   an invalidate. The window is write-through in the core, so there is no
   dirty line whose write-back could land over the engine's bytes. **This
   is the one new dependency**: 0.7 pushed before the start, so a copyback
   window would still have worked there; 0.8 (default and PUSHAFTER) needs
   `dc_wt`. 68020/030 data caches are write-through anyway.
4. **The window left.** A line the CPU loads after the push and before the
   engine finishes is stale. That can only be a read during the blit
   without WaitBlitter, the same exposure 0.7 had (0.7: from the push before
   the start to the end of the blit; 0.8: from the push in WaitBlitter to
   the end of the blit, a sub-interval).
5. **Another task.** Picasso96 serialises the drawing hooks of a board (the
   register shadow already assumes it), but WaitBlitter might come from
   another task while a hook is recording. `PendFlush` takes and clears the
   list inside the Supervisor() call (no task switch there); `PendAdd`
   reads `PD_N` once and writes `n + 1` last (never `addq` on memory), so a
   flush in between pushes the old entries again (harmless) and never
   drops the new one. A record that lands just after a flush is pushed by
   the next one, and that blit started after the flush, so the argument in
   2 holds. The 020/030 path clears the list *before* CacheClearE for the
   same reason.

## 4. Picasso96's WaitBlitter contract: what I am not sure of

- **0.8 leans on it harder than 0.7.** 0.7 needed WaitBlitter only for
  timing: a CPU read long after the blit had ended saw fresh memory,
  because the push had already run before the start. In 0.8 a line the CPU
  cached *before* the blit stays stale until the next BltSync, however long
  ago the blit ended. A program that reads the screen straight from the
  bitmap address (GetBitMapAttr, no p96LockBitMap, no graphics.library
  call that waits) after Picasso96 drew there with the engine could read
  old pixels; under 0.7 it would only have raced a running blit. I do not
  know whether p96LockBitMap and every Picasso96 software path call
  WaitBlitter unconditionally or only when they think a blit is pending
  (both should be fine: any hook call makes one pending). If such a stale
  read ever shows up on the board, **CTL_PUSHAFTER** keeps most of the gain
  (the overlap) with exactly 0.7's exposure.
- **Whether WaitBlitter is called under the board lock.** Not needed for
  safety (point 5 above), only noted.
- **Batch size.** card-05 noted WaitBlitter = ops on the board, i.e.
  Picasso96 waits after (or before) nearly every operation. Then a batch is
  ~1 blit and the default mode is PUSHAFTER moved into WaitBlitter: the
  gain is that the push no longer delays the start and overlaps the
  engine, not fewer Supervisor() calls. The fifth counter line will say.

## 5. Tests

`make test` in amiga_sw/rtg (vamos, user mode: the CPUSH instructions are
logged, not run) and in amiga_sw/RtgBench.

- **test_card.sh** (FillRect, InvertRect, BlitRect, NoMask, BlitPattern
  0.5 path; 406 calls): now each call is followed by WaitBlitter, and the
  calls run three times: `CTL_ALLREGS + CTL_PUSHFIRST` (reference),
  default, `CTL_PUSHAFTER`. Per call: CPUSHA / CPUSHL lines equal the
  PushDC model in every run; in the default run **nothing is pushed inside
  the hook** and exactly one deferred push happens in WaitBlitter for an
  engine call (none for a software one); PUSHFIRST pushes in the hook with
  no deferred push, PUSHAFTER in the hook with one. Registers equal the
  reference's. PASS (406 calls three times, 192 started).
- **test_hooks.sh** (the 0.6 hooks plus the BltStart path through
  BlitPattern; the card logs each recorded rectangle, CPUSHL line, CPUSHA,
  status read and word-window start, the harness each Supervisor() call and
  call of Picasso96's routine). The 0.7 op stream is unchanged, with
  WaitBlitter calls between ops (another random stream; 20 % of them with
  SH_RUN cleared), runs of small engine blits with no wait (2, 3, 9, 12 in a
  row), then 80 ops with CTL_PUSHFIRST and 80 with CTL_PUSHAFTER. Checked:
  - (a) default: no push between a rectangle and its start; none inside an
    engine hook unless that hook then calls Picasso96's routine;
  - (b) WaitBlitter: exactly one Supervisor() push when something is
    pending, none otherwise, and it leaves nothing pending; its CPUSHL
    lines are exactly (as a multiset) the rows' lines of every rectangle
    recorded since the last push, or one CPUSHA when the batch passes
    PEND_MAX rectangles or PushMax lines (an independent Python model of the
    rule). With the old check that every byte the engine model writes lies
    in a recorded rectangle, this is "every destination line is pushed";
  - (c) the push before WaitBlitter's first status read; with SH_RUN clear,
    the push and no status read;
  - (d) no call of Picasso96's routine while anything is pending;
  - (e) PUSHFIRST: the rectangle's push (PushDC's rule) right after it,
    before the start; PUSHAFTER: right after the first start; neither leaves
    anything for WaitBlitter;
  - and that the ops actually produced each case.
  Result: PASS; 157 deferred batches (7 of several rectangles on CPUSHL, 96
  CPUSHA over PushMax, 3 over PEND_MAX, 68 with a stride not a multiple of
  16), 73 pushes in fallbacks, 64 waits push-then-read, 20 with SH_RUN
  clear; 33 PUSHFIRST and 31 PUSHAFTER pushes. Pixels and engine/Picasso96
  decisions as 0.7.
- **Each new check fails on a broken card** (a scratch copy of the source,
  one edit each; the working source untouched):

  | broken variant | test_hooks.sh says | test_card.sh |
  |---|---|---|
  | BlitTemplate fallback: BltIdle, no flush | (d) Picasso96's routine with 1 rectangles not pushed | PASS (cannot see it) |
  | BlitPattern 0.5 path: BltIdle, no flush | (d) ... not pushed | PASS |
  | BltSync polls, then pushes | (c) WaitBlitter read the status before the push | PASS |
  | WaitBlitter pushes only when SH_RUN is set | (b) WaitBlitter left the push pending (SH_RUN-clear waits) | PASS |
  | default pushes before the start (as PUSHFIRST) | (a) a push between a rectangle and its start | FAIL (pushed in the hook) |
  | PendAfter always pushes | (a) a push in an engine hook that does not fall back | FAIL |
  | PendPush skips the first entry | (b) pushed L 65536, model L 63 | FAIL |
  | PendAdd does not sum the lines | (b) batch of 2: pushed L 236, model A lines | PASS |
  | CTL_PUSHAFTER ignored | (e) PUSHAFTER: no push right after the start | FAIL |
  | CTL_PUSHFIRST ignored | (e) PUSHFIRST: None right after the rectangle | FAIL |

- **test_rtgbench.sh**: a 0.8 fake block (32 counters) adds the fifth
  counter line and the PUSHFIRST / PUSHAFTER passes; 0.6 (`-DFAKEV3`), 0.5,
  0.4 blocks still give their old output. PASS (16 runs, 4809 lines).

**Only the board can show:** that it is faster (the Supervisor() and
CPUSH costs are not modelled), that Picasso96 and the programs really call
WaitBlitter before reading (section 4: watch for stale pixels in window
dragging with contents, scrolling Shells, programs that read the screen),
the real CPUSHL/CPUSHA/Supervisor() behaviour in supervisor mode, and the
68020/030 path (no 68030 here).

## 6. What Paul should run

Copy `amiga_sw/rtg/minimig.card` (0.8) to `LIBS:Picasso96/` (keep 0.7 as
`minimig.card.07`) and `amiga_sw/RtgBench/RtgBench` to `C:`, reboot.

1. `RtgBench ACCEL >RAM:rb08.log` at 640x480x8 (the default mode). The
   summary has `engine` (deferred), `pushfirst` (0.7's push) and
   `pushafter` columns. engine vs pushfirst is the 0.8 gain; pushafter vs
   pushfirst the overlap alone; engine vs pushafter the batching. The fifth
   counter line of each test: deferred pushes vs blits in them (the batch
   size), and in the pushfirst pass both 0.
2. **P96Speed at 640x480x8** (the like-for-like against the Picasso IV
   reference) with 0.8, then with 0.7 (copy `minimig.card.07` back, reboot).
   RectFill, ScrollRaster and BltBitMap are the rows the push touches.
3. While on 0.8, use the desktop for a while (drag windows with contents,
   scroll a full Shell, a program that reads the screen) and look for wrong
   pixels; any means the contract in section 4 is weaker than assumed, and
   `CTL_PUSHAFTER` would be the default to take.

## 7. Not done

- No push from the VBL interrupt (it runs in supervisor mode and could bound
  a stale line's life to one frame for programs that skip WaitBlitter):
  only if section 4's risk shows up.
- `PEND_MAX` = 8 and the CPUSHA collapse are guesses; with batches of ~1
  they do not matter. The RtgBench `CPUSHL` pass (PushMax unlimited) now
  collapses to CPUSHA past 8 rectangles a batch.
