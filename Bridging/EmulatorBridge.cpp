//
//  EmulatorBridge.cpp
//  FirebirdNative – Bridge between Firebird core and SwiftUI
//

#include "EmulatorBridge.h"

#include <atomic>
#include <mutex>
#include <string>
#include <thread>
#include <condition_variable>
#include <chrono>
#include <cstring>
#include <vector>
#include <cstdarg>
#include <cstdio>

// Core headers
extern "C" {
#include "../Core/emu.h"
#include "../Core/lcd.h"
#include "../Core/keypad.h"
#include "../Core/misc.h"
#include "../Core/usblink.h"
}

// usblink_queue.h declara funciones con enlazado C++ (usan std::string):
// debe incluirse FUERA del bloque extern "C".
#include "../Core/usblink_queue.h"

// ---------------------------------------------------------------------------
// Global state
// ---------------------------------------------------------------------------

static FBCallbacks g_callbacks = {};
static std::atomic<bool> g_running{false};
static std::atomic<bool> g_paused{false};
static std::atomic<bool> g_stop_requested{false};
static std::atomic<bool> g_turbo{false};
static std::atomic<bool> g_throttle_enabled{true};
static std::thread g_emu_thread;
static std::mutex g_mutex;
static std::condition_variable g_cv;

static std::string g_boot1;
static std::string g_flash;
static std::string g_snapshot;

// Framebuffer (RGB565)
static uint16_t g_framebuffer[FB_LCD_WIDTH * FB_LCD_HEIGHT];
static std::mutex g_frame_mutex;

// ---------------------------------------------------------------------------
// GUI callbacks required by the core (emu.h)
// ---------------------------------------------------------------------------

extern "C" {

void gui_do_stuff(bool wait) {
    // Called periodically from the emulation thread.
    // We use it to push frames and respect pause/stop.
    if (g_stop_requested) {
        exiting = true;
        return;
    }

    if (g_paused) {
        std::unique_lock<std::mutex> lock(g_mutex);
        g_cv.wait(lock, []{ return !g_paused || g_stop_requested; });
        if (g_stop_requested) {
            exiting = true;
            return;
        }
    }

    // Draw current LCD frame
    {
        std::lock_guard<std::mutex> lock(g_frame_mutex);
        // Prefer CX (16-bit) path; falls back safely
        lcd_cx_draw_frame(g_framebuffer);
    }

    if (g_callbacks.onFrame) {
        g_callbacks.onFrame(g_framebuffer, FB_LCD_WIDTH, FB_LCD_HEIGHT, g_callbacks.context);
    }

    if (wait) {
        // Small sleep to avoid spinning when idle
        std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }
}

int gui_getchar() {
    // Serial input – not implemented in first version
    return -1;
}

void gui_putchar(char c) {
    if (g_callbacks.onDebug) {
        char buf[2] = {c, 0};
        g_callbacks.onDebug(buf, g_callbacks.context);
    }
}

void gui_debug_printf(const char *fmt, ...) {
    if (!g_callbacks.onDebug) return;
    char buf[1024];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    g_callbacks.onDebug(buf, g_callbacks.context);
}

void gui_debug_vprintf(const char *fmt, va_list ap) {
    if (!g_callbacks.onDebug) return;
    char buf[1024];
    vsnprintf(buf, sizeof(buf), fmt, ap);
    g_callbacks.onDebug(buf, g_callbacks.context);
}

void gui_perror(const char *msg) {
    if (g_callbacks.onStatus) {
        g_callbacks.onStatus(msg, g_callbacks.context);
    }
}

void gui_set_busy(bool busy) {
    if (g_callbacks.onBusy) {
        g_callbacks.onBusy(busy, g_callbacks.context);
    }
}

void gui_status_printf(const char *fmt, ...) {
    if (!g_callbacks.onStatus) return;
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    g_callbacks.onStatus(buf, g_callbacks.context);
}

void gui_show_speed(double speed) {
    if (g_callbacks.onSpeed) {
        g_callbacks.onSpeed(speed, g_callbacks.context);
    }
}

void gui_usblink_changed(bool state) {
    // Optional: notify UI
    (void)state;
}

void gui_debugger_entered_or_left(bool entered) {
    (void)entered;
}

void gui_debugger_request_input(debug_input_cb callback) {
    (void)callback;
    // Not implemented yet
}

void throttle_timer_on() {
    g_throttle_enabled = true;
}

void throttle_timer_off() {
    g_throttle_enabled = false;
}

void throttle_timer_wait(unsigned int usec) {
    if (g_throttle_enabled && !g_stop_requested && usec > 0) {
        std::this_thread::sleep_for(std::chrono::microseconds(usec));
    }
}

} // extern "C"

// ---------------------------------------------------------------------------
// Internal emulation thread
// ---------------------------------------------------------------------------

static void emulation_thread_func() {
    const char *snap = g_snapshot.empty() ? nullptr : g_snapshot.c_str();
    bool ok = emu_start(0, 0, snap);
    if (!ok) {
        if (g_callbacks.onStatus) {
            const char *msg = snap
                ? "Failed to resume snapshot (or invalid Boot1/Flash paths)"
                : "Failed to start emulation (check Boot1/Flash paths)";
            g_callbacks.onStatus(msg, g_callbacks.context);
        }
        g_running = false;
        g_snapshot.clear();
        return;
    }

    g_running = true;
    if (g_callbacks.onStatus) {
        g_callbacks.onStatus(snap ? "Snapshot resumed" : "Emulation started", g_callbacks.context);
    }

    // Main loop – blocks until exiting is set
    // When resuming, pass false so we don't force a full reset
    emu_loop(snap == nullptr);

    emu_cleanup();
    g_running = false;
    g_snapshot.clear();

    if (g_callbacks.onStatus) {
        g_callbacks.onStatus("Emulation stopped", g_callbacks.context);
    }
}

// ---------------------------------------------------------------------------
// Public C API
// ---------------------------------------------------------------------------

bool fb_init(const FBCallbacks *callbacks) {
    if (callbacks) {
        g_callbacks = *callbacks;
    } else {
        memset(&g_callbacks, 0, sizeof(g_callbacks));
    }
    return true;
}

void fb_shutdown(void) {
    fb_stop();
    memset(&g_callbacks, 0, sizeof(g_callbacks));
}

bool fb_start(const char *boot1_path, const char *flash_path, const char *snapshot_path) {
    if (g_running) return false;

    g_stop_requested = false;
    g_paused = false;
    exiting = false;

    if (boot1_path) {
        path_boot1 = boot1_path;
        g_boot1 = boot1_path;
    }
    if (flash_path) {
        path_flash = flash_path;
        g_flash = flash_path;
    }

    if (snapshot_path && snapshot_path[0]) {
        g_snapshot = snapshot_path;
    } else {
        g_snapshot.clear();
    }

    try {
        g_emu_thread = std::thread(emulation_thread_func);
    } catch (...) {
        g_snapshot.clear();
        return false;
    }
    return true;
}

void fb_set_product(uint32_t product_id) {
    product = product_id;
}

uint32_t fb_get_product(void) {
    return product;
}

void fb_stop(void) {
    if (!g_running && !g_emu_thread.joinable()) return;

    g_stop_requested = true;
    g_paused = false;
    g_cv.notify_all();
    exiting = true; // core global

    if (g_emu_thread.joinable()) {
        g_emu_thread.join();
    }
    g_running = false;
}

void fb_reset(void) {
    if (!g_running) return;
    cpu_events |= EVENT_RESET;
}

bool fb_is_running(void) {
    return g_running;
}

void fb_set_paused(bool paused) {
    g_paused = paused;
    if (!paused) g_cv.notify_all();
}

bool fb_is_paused(void) {
    return g_paused;
}

bool fb_suspend(const char *path) {
    if (!g_running || !path) return false;
    // Temporarily pause so the snapshot is consistent
    bool was_paused = g_paused;
    g_paused = true;
    bool ok = emu_suspend(path);
    g_paused = was_paused;
    if (!was_paused) g_cv.notify_all();
    return ok;
}

bool fb_resume(const char *path) {
    if (!path || !path[0]) return false;

    // Stop any running session first
    if (g_running || g_emu_thread.joinable()) {
        fb_stop();
    }

    // Start again using the snapshot. Boot1/Flash paths will be
    // restored from the snapshot header by the core.
    g_snapshot = path;
    g_stop_requested = false;
    g_paused = false;
    exiting = false;

    try {
        g_emu_thread = std::thread(emulation_thread_func);
    } catch (...) {
        g_snapshot.clear();
        return false;
    }
    return true;
}

void fb_key_down(int row, int col) {
    if (row >= 0 && row < FB_KEYPAD_ROWS && col >= 0 && col < FB_KEYPAD_COLS) {
        keypad_set_key(row, col, true);
    }
}

void fb_key_up(int row, int col) {
    if (row >= 0 && row < FB_KEYPAD_ROWS && col >= 0 && col < FB_KEYPAD_COLS) {
        keypad_set_key(row, col, false);
    }
}

void fb_touchpad(float x, float y, bool contact, bool down) {
    // x, y llegan normalizados 0..1 (y = 0 arriba, 1 abajo).
    // touchpad_set_state() ya escala a TOUCHPAD_X_MAX/TOUCHPAD_Y_MAX por dentro,
    // asi que NO se debe multiplicar aqui (antes se escalaba dos veces y la
    // posicion quedaba siempre pegada al borde).
    touchpad_set_state(x, y, contact, down);
}

// ---------------------------------------------------------------------------
// File transfer (wrappers around usblink_queue)
// ---------------------------------------------------------------------------

struct FBDirCtx {
    FBDirCallback cb;
    void *user;
};

static void fb_dir_trampoline(struct usblink_file *f, bool is_error, void *ud) {
    FBDirCtx *ctx = static_cast<FBDirCtx *>(ud);
    if (!ctx) return;
    if (f) {
        if (ctx->cb) ctx->cb(f->filename, f->size, f->is_dir, false, false, ctx->user);
        return;
    }
    // f == NULL -> fin de la enumeracion o error
    if (ctx->cb) ctx->cb(nullptr, 0, false, true, is_error, ctx->user);
    delete ctx;
}

bool fb_usb_connected(void) {
    return usblink_connected;
}

void fb_put_file(const char *local, const char *remote, FBProgressCallback cb, void *user) {
    usblink_queue_put_file(local ? local : "", remote ? remote : "", (usblink_progress_cb)cb, user);
}

void fb_get_file(const char *remote, const char *local, FBProgressCallback cb, void *user) {
    usblink_queue_download(remote ? remote : "", local ? local : "", (usblink_progress_cb)cb, user);
}

void fb_list_dir(const char *remote, FBDirCallback cb, void *user) {
    FBDirCtx *ctx = new FBDirCtx{cb, user};
    usblink_queue_dirlist(remote ? remote : "/", fb_dir_trampoline, ctx);
}

void fb_delete_path(const char *remote, bool is_dir, FBProgressCallback cb, void *user) {
    usblink_queue_delete(remote ? remote : "", is_dir, (usblink_progress_cb)cb, user);
}

void fb_make_dir(const char *remote, FBProgressCallback cb, void *user) {
    usblink_queue_new_dir(remote ? remote : "", (usblink_progress_cb)cb, user);
}

void fb_set_touchpad_speed(float speed) {
    touchpad_set_speed(speed);
}

void fb_set_turbo(bool enabled) {
    g_turbo = enabled;
    turbo_mode = enabled;
}

bool fb_get_turbo(void) {
    return g_turbo;
}

void fb_request_frame(void) {
    std::lock_guard<std::mutex> lock(g_frame_mutex);
    lcd_cx_draw_frame(g_framebuffer);
    if (g_callbacks.onFrame) {
        g_callbacks.onFrame(g_framebuffer, FB_LCD_WIDTH, FB_LCD_HEIGHT, g_callbacks.context);
    }
}

void fb_send_serial_char(char c) {
    (void)c;
    // TODO: feed into core serial
}
