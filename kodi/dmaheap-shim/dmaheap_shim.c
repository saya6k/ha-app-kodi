// LD_PRELOAD shim: rpi-ffmpeg allocates V4L2 request buffers from
// /dev/dma_heap/vidbuf_cached, else linux,cma (64 MB on HAOS, too small for
// HEVC). Raspberry Pi OS points vidbuf_cached at the system heap on Pi 5 (the
// HEVC decoder is behind an IOMMU) with a udev rule; HAOS has none and the
// container cannot add the link, so redirect that one path here.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdarg.h>
#include <string.h>

static const char from[] = "/dev/dma_heap/vidbuf_cached";
static const char to[] = "/dev/dma_heap/system";

static const char *redirect(const char *path)
{
    return (path && strcmp(path, from) == 0) ? to : path;
}

#define MODE_ARG(flags, mode)                                     \
    do {                                                          \
        if ((flags) & (O_CREAT | O_TMPFILE)) {                    \
            va_list ap;                                           \
            va_start(ap, flags);                                  \
            mode = va_arg(ap, int);                               \
            va_end(ap);                                           \
        }                                                         \
    } while (0)

int open(const char *path, int flags, ...)
{
    static int (*real)(const char *, int, ...);
    int mode = 0;
    MODE_ARG(flags, mode);
    if (!real)
        real = dlsym(RTLD_NEXT, "open");
    return real(redirect(path), flags, mode);
}

int open64(const char *path, int flags, ...)
{
    static int (*real)(const char *, int, ...);
    int mode = 0;
    MODE_ARG(flags, mode);
    if (!real)
        real = dlsym(RTLD_NEXT, "open64");
    return real(redirect(path), flags, mode);
}

int openat(int dirfd, const char *path, int flags, ...)
{
    static int (*real)(int, const char *, int, ...);
    int mode = 0;
    MODE_ARG(flags, mode);
    if (!real)
        real = dlsym(RTLD_NEXT, "openat");
    return real(dirfd, redirect(path), flags, mode);
}
