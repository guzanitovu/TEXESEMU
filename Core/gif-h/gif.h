#ifndef GIF_H
#define GIF_H
#ifdef __cplusplus
extern "C" {
#endif
static inline int gif_start_recording(const char *filename, unsigned int frameskip) { (void)filename; (void)frameskip; return 0; }
static inline void gif_new_frame(void) {}
static inline int gif_stop_recording(void) { return 0; }
#ifdef __cplusplus
}
#endif
#endif
