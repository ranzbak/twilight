# S01 EAGA (Extended AGA), one screen for RTG and SAGA programs: the design

A document, `plan/complete/eaga.md`, no RTL.  Paul: SAGA and RTG are combined to save space; it has to perform and be compatible with AGA, SAGA and RTG (our `minimig.card` may change with it).
From: the register files in `~/work/amiga/ApolloKnowledgeBase/core/saga-registers/`, our `rtl/rtg/*`, `rtl/ddr3/*`, `rtl/honig/honig_mem.v`, the driver source in `amiga_sw/rtg/`, `plan/honig/ideas/I01`.
Answer: which registers and modes, and what each needs that the RTG lacks; how a program that writes `$DFF1EC`/`$DFF1F4` and a P96 screen share one output and who wins; what of the RTG
goes, is shared or stays (scan-out FIFO, CRTC, blitter against `honig_mem`, sprite); any address of DDR3 and of chip RAM; 8, 15, 16, 24 and 32 bit, YUV; palette; modulo; double and
triple buffering without a tear; the HDMI side at 720p50.  Leave Agnus alone.  LUT and block RAM per part with the reason; tasks S02... with a test each, comparable with Apollo's samples.
Say what is unknown.  Pages: 4 at most.
