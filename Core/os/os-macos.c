#include <sys/mman.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <mach/clock.h>
#include <mach/mach.h>

#include "os.h"
#include "../debug.h"
#include "../mmu.h"

#ifdef OS_JIT_WRITE_PROTECT
#include <pthread.h>
#endif

void *os_reserve(size_t size)
{
    void *ptr = mmap((void *)0, size, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANON, -1, 0);
    if (ptr == MAP_FAILED)
        return NULL;

    msync(ptr, size, MS_SYNC | MS_INVALIDATE);
    return ptr;
}

void os_free(void *ptr, size_t size)
{
    if (ptr)
        munmap(ptr, size);
}

void *os_alloc_executable(size_t size)
{
    // Hardened macOS apps on Apple Silicon need MAP_JIT + allow-jit entitlement
    // and pthread_jit_write_protect_np() toggling via os_jit_write_protect().
    void *ptr = mmap((void *)0, size, PROT_READ | PROT_WRITE | PROT_EXEC,
                     MAP_PRIVATE | MAP_ANON | MAP_JIT, -1, 0);
    if (ptr == MAP_FAILED)
        return NULL;

    msync(ptr, size, MS_SYNC | MS_INVALIDATE);
    return ptr;
}

#ifdef OS_JIT_WRITE_PROTECT
/* MAP_JIT memory is executable and write-protected while the JIT is running.
 * It may only be written to while the calling thread has write protection
 * disabled, and may only be executed while it is enabled. */
void os_jit_write_protect(int writable)
{
    pthread_jit_write_protect_np(writable ? 0 : 1);
}
#endif

void *os_map_cow(const char *filename, size_t size)
{
    FILE *f = fopen_utf8(filename, "rb");
    if (!f)
        return NULL;

    int fd = fileno(f);
    void *ret = mmap(NULL, size, PROT_READ | PROT_WRITE, MAP_PRIVATE, fd, 0);

    fclose(f);
    return ret == MAP_FAILED ? NULL : ret;
}

void os_unmap_cow(void *addr, size_t size)
{
    munmap(addr, size);
}

void addr_cache_init(void)
{
    if (addr_cache)
        return;

    addr_cache = mmap((void *)0, AC_NUM_ENTRIES * sizeof(ac_entry),
                      PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0);
    if (addr_cache == MAP_FAILED) {
        addr_cache = NULL;
        fprintf(stderr, "Failed to mmap addr_cache.\n");
        exit(1);
    }

    setbuf(stdout, NULL);

#if !defined(AC_FLAGS)
    for (unsigned int i = 0; i < AC_NUM_ENTRIES; ++i) {
        AC_SET_ENTRY_INVALID(addr_cache[i], (i >> 1) << 10)
    }
#else
    memset(addr_cache, 0xFF, AC_NUM_ENTRIES * sizeof(ac_entry));
#endif
}

void addr_cache_deinit(void)
{
    if (addr_cache)
        munmap(addr_cache, AC_NUM_ENTRIES * sizeof(ac_entry));

    addr_cache = NULL;
}
