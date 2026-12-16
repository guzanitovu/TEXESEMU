/* Stub – GIF recording disabled in TexasEmu native build */
#include "gif.h"

bool gif_start_recording(const char *filename, unsigned int frameskip) {
    (void)filename; (void)frameskip;
    return false;
}
void gif_new_frame() {}
bool gif_stop_recording() { return false; }
