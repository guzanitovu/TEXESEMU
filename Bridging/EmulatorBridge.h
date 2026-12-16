//
//  EmulatorBridge.h
//  FirebirdNative
//
//  Clean C API for Swift interop with the Firebird core.
//

#ifndef EmulatorBridge_h
#define EmulatorBridge_h

#include <stdbool.h>
#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// LCD size (classic CX is 320x240 RGB565)
#define FB_LCD_WIDTH  320
#define FB_LCD_HEIGHT 240

// Keypad matrix
#define FB_KEYPAD_ROWS 8
#define FB_KEYPAD_COLS 11

// Status / callbacks from core to UI
typedef void (*FBFrameCallback)(const uint16_t *pixels, int width, int height, void *context);
typedef void (*FBStatusCallback)(const char *message, void *context);
typedef void (*FBSpeedCallback)(double speed, void *context);
typedef void (*FBBusyCallback)(bool busy, void *context);
typedef void (*FBDebugCallback)(const char *text, void *context);

typedef struct {
    FBFrameCallback  onFrame;
    FBStatusCallback onStatus;
    FBSpeedCallback  onSpeed;
    FBBusyCallback   onBusy;
    FBDebugCallback  onDebug;
    void            *context;
} FBCallbacks;

// Lifecycle
bool fb_init(const FBCallbacks *callbacks);
void fb_shutdown(void);

// Start / stop / control
bool fb_start(const char *boot1_path, const char *flash_path, const char *snapshot_path);
void fb_stop(void);
void fb_reset(void);
bool fb_is_running(void);
void fb_set_paused(bool paused);
bool fb_is_paused(void);

// Model / product (affects ASIC, LCD, features)
// Common values: 0x0E0 (Clickpad), 0x0C0 (CAS+), 0x0F0 (CX), 0x100 (CX CAS),
//                0x1C0 (CX II), 0x1D0 (CX II CAS), 0x1E0 (CX II-T)
void fb_set_product(uint32_t product_id);
uint32_t fb_get_product(void);

// Snapshots
bool fb_suspend(const char *path);
bool fb_resume(const char *path);

// Input
void fb_key_down(int row, int col);
void fb_key_up(int row, int col);
void fb_touchpad(float x, float y, bool contact, bool down); // normalized 0..1 (y = 0 top)

// ---- Transferencia de archivos (USB link emulado) ----
// progress: 0..100 = avance, 100 = terminado OK, <0 = error. La cola del nucleo
// atiende una operacion a la vez; los callbacks llegan desde el hilo del emulador.
typedef void (*FBProgressCallback)(int progress, void *user);
// Una llamada por entrada; al final is_end = true (o is_error = true si fallo).
typedef void (*FBDirCallback)(const char *name, uint32_t size, bool is_dir,
                              bool is_end, bool is_error, void *user);

bool fb_usb_connected(void);                                   // calculadora lista para recibir
void fb_put_file(const char *local, const char *remote, FBProgressCallback cb, void *user);   // Mac -> calc
void fb_get_file(const char *remote, const char *local, FBProgressCallback cb, void *user);   // calc -> Mac
void fb_list_dir(const char *remote, FBDirCallback cb, void *user);
void fb_delete_path(const char *remote, bool is_dir, FBProgressCallback cb, void *user);
void fb_make_dir(const char *remote, FBProgressCallback cb, void *user);

void fb_set_touchpad_speed(float speed); // velocidad del cursor (1.0 = original)

// Turbo / speed
void fb_set_turbo(bool enabled);
bool fb_get_turbo(void);

// Force a frame update (call from main thread if needed)
void fb_request_frame(void);

// Serial / debug (optional)
void fb_send_serial_char(char c);

#ifdef __cplusplus
}
#endif

#endif /* EmulatorBridge_h */
