/* What this driver uses of the SANA-II interface, written from its autodoc; Commodore's own header is not free. */
#ifndef OA_SANA_H
#define OA_SANA_H

#include <exec/io.h>
#include <utility/tagitem.h>

struct IOSana2Req {
	struct IORequest ios2_Req;
	ULONG ios2_WireError, ios2_PacketType;
	UBYTE ios2_SrcAddr[16], ios2_DstAddr[16];
	ULONG ios2_DataLength;
	APTR ios2_Data, ios2_StatData, ios2_BufferManagement;
};

#define S2_CopyToBuff           (TAG_USER + 0xB0001)
#define S2_CopyFromBuff         (TAG_USER + 0xB0002)
#define S2_GETSTATIONADDRESS    (CMD_NONSTD + 1)
#define S2_CONFIGINTERFACE      (CMD_NONSTD + 2)
#define S2_ONEVENT              (CMD_NONSTD + 14)
#define S2_ONLINE               (CMD_NONSTD + 16)
#define S2_OFFLINE              (CMD_NONSTD + 17)
#define S2EVENT_ONLINE          (1ul << 3)

#endif
