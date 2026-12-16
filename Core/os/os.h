#ifndef OS_H
#define OS_H

#include <stdlib.h>
#include <stdint.h>
#include <stdio.h>

#ifdef __cplusplus
extern "C" {
#endif

#define OS_HAS_PAGEFAULT_HANDLER 0

static inline FILE *fopen_utf8(const char *filename, const char *mode)
{
    return fopen(filename, mode);
}

/* Apple Silicon enforces W^X, so executable memory has to be mapped with
 * MAP_JIT and toggled between writable and executable while code is emitted.
 * pthread_jit_write_protect_np() is available since macOS 11.0. */
#if defined(__APPLE__) && defined(__aarch64__)
#define OS_JIT_WRITE_PROTECT 1
void os_jit_write_protect(int writable);
#else
static inline void os_jit_write_protect(int writable)
{
    (void) writable;
}
#endif

void *os_reserve(size_t size);
void *os_alloc_executable(size_t size);
void os_free(void *ptr, size_t size);

void *os_map_cow(const char *filename, size_t size);
void os_unmap_cow(void *addr, size_t size);

void addr_cache_init(void);
void addr_cache_deinit(void);

#ifdef __cplusplus
}
#endif

#endif
