enum { PIC_W = 1824, PIC_H = 313 };                  // super hires dots of a line, lines of a frame
extern "C" void pic_open(const char *name, int from, int to);    // write the frames from .. to; the next line 0 begins frame 1
void pic_close();
