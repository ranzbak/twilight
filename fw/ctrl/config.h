#ifndef CONFIG_H
#define CONFIG_H

#include <stdint.h>

#include "fat.h"

#define CONFIG_VERSION 4
#define CONFIG_VERSION_EXTROM 2
#define CONFIG_VERSION_ROMPATH 3
#define CONFIG_VERSION_DRIVESOUNDS 3

typedef struct
{
    char name[8];
    char long_name[16];
} kickstartTYPE;

typedef struct
{
    unsigned char lores;
    unsigned char hires;
} filterTYPE;

typedef struct
{
    unsigned char speed;
    unsigned char drives;
} floppyTYPE;

typedef struct
{
  unsigned char enabled;	// 0: Disabled, 1: Hard file, 2: MMC (entire card), 3-6: Partition 1-4 of MMC card
  unsigned char present;
  char name[8];
  char long_name[16];
} hardfileTYPE;

typedef struct
{
  unsigned char volume;
} audioTYPE;

typedef struct
{
  unsigned char hpos;	// signed HD pixels, positive right (-128..120, steps of 8)
  unsigned char vpos;	// signed Amiga lines (64 us), positive down (-VPOS_MAX..VPOS_MAX, steps of VPOS_STEP)
} videoPosTYPE;

// Video Pos VPOS range and menu step.  Firmware before VPOS worked (it did
// nothing in the HDMI core) stepped this byte by 8, unsigned; such a value
// within the range now moves the picture that many lines in the direction
// pressed (8 down, 248 = -8 up), anything further out loads as 0.
#define VPOS_MAX  64
#define VPOS_STEP 2

// HDMI Scaling (rtl/openaars/adv7511, findings/hdmi/native-scaler-plan.md):
// the Video page's "Scaling", bits 5:4 of config.scanlines.  Sharp and Area
// scale the picture in linear light, the box half / one HD pixel wide (the
// chipset's 15 kHz picture by exactly 2.5x PAL / 3x NTSC vertically).  Sharp
// is 0: fresh configs (memset 0) and config files from older firmware --
// which never wrote these bits, kept them through their menu and sent only
// bits 1:0 -- get it.  The struct stays 212 bytes, CONFIG_VERSION 4.  2 (the
// old "line rate", gone with the native-pixel scaler, Paul's Q4) and 3 load
// as Sharp.
#define SCALING_SHIFT 4
#define SCALING_MASK  (3 << SCALING_SHIFT)
#define SCALING_SHARP 0
#define SCALING_AREA  1
#define CONFIG_SCALING(scanlines) (((scanlines) & SCALING_MASK) >> SCALING_SHIFT)
// HDMI Aspect and Edges (native-scaler-plan.md S5, the chipset's 15 kHz
// picture): the Video page's "Aspect" (bit 6 of config.scanlines: 0 4:3,
// the true pixel aspect; 1 Fill, the old wider picture) and "Edges" (bit 7:
// 0 CRT, the 352 lowres pixels a CRT showed, the rest black; 1 Full, the
// whole line).  Older firmware never set these bits and kept them through
// its menu (it masked bits 1:0, 3:2, 5:4), so its config files load as 4:3,
// CRT.  ConfigVideo sends them as bits 2 (Fill) and 3 (Edges Full) of the
// video command's first byte.
#define CONFIG_FILL       0x40
#define CONFIG_EDGES_FULL 0x80

// The OSD menu's size and position on the 720p text layer (the Video page's
// "OSD size" and "OSD position", ui.c; findings/osd-redesign Phase 5), in
// config.autofire bits 5:3, as the struct has no byte left (sizeof stays
// 212, CONFIG_VERSION 4).  Those bits were never written: every firmware
// before sends autofire & 3 or & 7 to the core and reads only bits 2:0, and
// its writers either keep the upper bits or clear them (the classic menu's
// Ctrl-Alt-keypad 0 and CD32 pad, on a core without the text layer, where
// they mean nothing), so config files from older firmware load as Large,
// Centre and older firmware ignores them.  Large = scale 2 (1024 x 640
// pixels), Small = scale 1 (512 x 320), the same 64 x 20 cells; Centre, Top,
// Bottom (3 loads as Centre).
#define CONFIG_OSD_SMALL      0x08
#define CONFIG_OSD_POS_SHIFT  4
#define CONFIG_OSD_POS_MASK   (3 << CONFIG_OSD_POS_SHIFT)
#define CONFIG_OSD_CENTRE     0
#define CONFIG_OSD_TOP        1
#define CONFIG_OSD_BOTTOM     2
#define CONFIG_OSD_POS(autofire) \
    ((((autofire) & CONFIG_OSD_POS_MASK) >> CONFIG_OSD_POS_SHIFT) > CONFIG_OSD_BOTTOM ? CONFIG_OSD_CENTRE \
     : (((autofire) & CONFIG_OSD_POS_MASK) >> CONFIG_OSD_POS_SHIFT))

// System's "SDRAM Z3 board": the 16 MB SDRAM Zorro III board is fast RAM (0)
// or the RTG card's video memory (1; rtl/minimig/minimig_autoconfig.v
// z3ram_rtg, amiga_sw/rtg/minimig.card.asm FindCard).  config.autofire bit 6,
// for the same reason as the OSD bits above: never written before, so config
// files from older firmware load as Fast RAM.  Sent as the memory config's
// second byte (ConfigMemory); applied by the core under reset.
#define CONFIG_Z3RTG          0x40
// 8 MB of chip RAM (rtl/minimig/minimig.v chip8m, plan/complete/chip8m.md):
// bit 7, never written before either, so older config files mean off.  Sent
// in the same second byte (bit 1).  The core wants AGA and 2.0 MB with it.
#define CONFIG_CHIP8M         0x80
#define CONFIG_CHIP8M_ON \
    ((config.autofire & CONFIG_CHIP8M) && (config.memory & 3) == 3 && (config.chipset & CONFIG_AGA))

typedef struct
{
  char          id[8];
  uint32_t      version;	// uint32_t: the file layout (cfgswap.h) on every ABI
  kickstartTYPE kickstart;
  // the Lores / Hires Filter, removed from the menu and the core 2026-10-26
  // (findings/osd-redesign/plan.md 3.13): the bytes stay so the file layout
  // does not move; LoadConfiguration clears them, SaveConfiguration writes 0
  filterTYPE    filter;
  unsigned char memory;
  unsigned char chipset;
  floppyTYPE    floppy;
  unsigned char disable_ar3;
  unsigned char enable_ide;
  // bits 1:0 the Video page's Scanlines (0 off, 1 dim, 2 black); bits 3:2
  // its old "(laced)" item, which no core here ever got (ConfigVideo sends
  // bits 1:0 only) and which left the menu for Scaling -- the bits stay as
  // they were; bits 5:4 the HDMI Scaling (SCALING_* above), bit 6 Aspect
  // Fill, bit 7 Edges Full (CONFIG_FILL, CONFIG_EDGES_FULL above)
  unsigned char scanlines;
	unsigned char misc; // Contains extra settings, such as scandoubler
  hardfileTYPE  hardfile[2];
  unsigned char cpu;
	unsigned char fastram;	// Contains fast mem (bit 0 & 1) and turbo chipram (bit 7) settings.
	unsigned char kick13patch;
	// bits 1:0 the autofire rate, bit 2 the CD32 pad (ConfigAutofire sends
	// bits 2:0 to the core); bits 5:3 the new OSD menu's size and position
	// (CONFIG_OSD_* below); bit 6 the SDRAM Z3 board as RTG memory
	// (CONFIG_Z3RTG); bit 7 8 MB of chip RAM (CONFIG_CHIP8M)
	unsigned char autofire;
  kickstartTYPE extrom;		// Added in V2 config
	unsigned char drivesounds;	// Added in V3 config
	// HDMI horizontal beam spot (rtl/openaars/adv7511/crt_beamh.v): the
	// Video page's "Beam width" (0 off, 1 sharp, 2 medium, 3 soft).  This
	// was pad1, which nothing ever wrote: older config files hold 0 here
	// (off), the struct stays 212 bytes and older firmware ignores it.
	unsigned char crt_beam;
	// HDMI CRT emulation (rtl/openaars/adv7511/crt_post.v): the Video page's
	// "CRT Mask" (0 off, 1 grille, 2 grille strong, 3 shadow) and "Bloom"
	// (0 off, 1 low, 2 high).  These were pad2 and pad3, which nothing ever
	// wrote: config files from older firmware hold 0 here (both off), the
	// struct stays 212 bytes (config.c checks it) and older firmware simply
	// ignores the two bytes.
	unsigned char crt_mask;
	unsigned char crt_bloom;
	// Video Pos of the RTG screen (Paul, 2026-10-27): the PAL/NTSC picture
	// and the RTG screen each keep their own position; the menu edits the
	// pair of the mode that is on (VERSION byte 14, osd2.h).  These were the
	// two alignment bytes before kickdir (offsets 130-131): config files from
	// older firmware hold 0 here (centred), the struct stays 212 bytes.
	videoPosTYPE  videopos_rtg;
	uint32_t kickdir;	// Directory of kick file.
	uint32_t extromdir;	// Directory of ext rom file.
	uint32_t hdfdir[4]; // Directory for HDF files.  Space for expansion to four devices.
  hardfileTYPE  secondaryhardfile[2]; // hardfile entries for potential secondary IDE devices.
  audioTYPE     audio;
  videoPosTYPE  videopos;
  // ADV7511 clock delay (register 0xBA bits 7:5) + 1, so 1..8 = -1.2 .. +1.6 ns
  // in 0.4 ns steps.  0 = the firmware default.  This byte was the struct's
  // tail padding, so sizeof(configTYPE) stays 212 and config files remain
  // interchangeable with older firmware (theirs hold 0 here).
  unsigned char hdmi_clkdelay;
} configTYPE;

extern fileTYPE file;	// Temporary file available for use by other modules, to avoid repeated memory usage.
						// Shouldn't be considered persistent.

extern configTYPE config; 
extern char DebugMode;

int UploadKickstart(unsigned long dir,char *name);
char UploadActionReplay();
void SetConfigurationFilename(int config);	// Set configuration filename by slot number
unsigned char LoadConfiguration(char *filename);	// Can supply NULL to use filename previously set by slot number
unsigned char SaveConfiguration(char *filename);	// Can supply NULL to use filename previously set by slot number
unsigned char ConfigurationExists(char *filename);
int ApplyConfiguration(char reloadkickstart,char applydrives);

// IDE slot (port << 1 | slave) -> its config entry: 0/1 hardfile[], 2/3
// secondaryhardfile[] (IDE port 2).  Its directory is hdfdir[slot].
hardfileTYPE *SlotConfig(int slot);
// Send both IDE ports' configuration (on, master/slave present, ATAPI) to the
// core, from config and the CD-ROM state.  Takes effect at the next reset.
void ConfigIDEPorts(void);
// Open the CD-ROM drive of the config (CD_Open), or none.
void ApplyCDROM(void);

#endif
