// Compile prelude for building project64's portable libraries with clang on Linux.
// Upstream only builds with MSVC; these map the few MSVC-only names to POSIX equivalents.
#pragma once
#include <cstring>
#include <ctime>
#include <cstddef>
#include <cstdlib>
#include <cstdint>
#include <strings.h>
#include <algorithm>
#ifdef __cplusplus
#define _Printf_format_string_
static inline void * _aligned_malloc(size_t size, size_t alignment)
{
    void * p = nullptr;
    return posix_memalign(&p, alignment < sizeof(void *) ? sizeof(void *) : alignment, size) == 0 ? p : nullptr;
}
static inline void _aligned_free(void * p) { free(p); }
#endif
