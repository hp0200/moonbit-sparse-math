#define _CRT_SECURE_NO_WARNINGS
#include <stdint.h>
#include <stddef.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#include <psapi.h>
#else
#include <stdlib.h>
#endif

/*
 * A0 profiling support for the Native release benchmark runner.
 *
 * All MoonBit heap allocations (regular objects and arrays/strings) go
 * through the C runtime's malloc.  This stub installs a counting allocator
 * that tracks call count, requested bytes, live bytes and the peak live
 * delta since the last reset.  The process peak working set / pagefile
 * counters come from GetProcessMemoryInfo and are process-wide lifetime
 * peaks (reported as a separate metric from the per-case heap delta).
 *
 * The runner is single-threaded during benchmark sections; volatile global
 * counters keep the hook tiny and allocation-free.
 */

static volatile int64_t g_alloc_calls = 0;
static volatile int64_t g_alloc_bytes = 0;
static volatile int64_t g_free_calls = 0;
static volatile int64_t g_live_bytes = 0;
static volatile int64_t g_base_live_bytes = 0;
static volatile int64_t g_peak_live_bytes = 0;

#ifdef _WIN32
static HANDLE g_heap = NULL;

static HANDLE a0_heap(void) {
  if (g_heap == NULL) {
    g_heap = GetProcessHeap();
  }
  return g_heap;
}

void *malloc(size_t size) {
  if (size == 0) {
    size = 1;
  }
  size_t total = size + 16;
  unsigned char *base = (unsigned char *)HeapAlloc(a0_heap(), 0, total);
  if (base == NULL) {
    return NULL;
  }
  *((size_t *)base) = size;
  g_alloc_calls += 1;
  g_alloc_bytes += (int64_t)size;
  g_live_bytes += (int64_t)size;
  if (g_live_bytes > g_peak_live_bytes) {
    g_peak_live_bytes = g_live_bytes;
  }
  return (void *)(base + 16);
}

void free(void *ptr) {
  if (ptr == NULL) {
    return;
  }
  unsigned char *base = ((unsigned char *)ptr) - 16;
  size_t size = *((size_t *)base);
  g_free_calls += 1;
  g_live_bytes -= (int64_t)size;
  HeapFree(a0_heap(), 0, base);
}

void *calloc(size_t count, size_t size) {
  size_t total = count * size;
  void *ptr = malloc(total);
  if (ptr != NULL) {
    memset(ptr, 0, total);
  }
  return ptr;
}

void *realloc(void *ptr, size_t size) {
  if (ptr == NULL) {
    return malloc(size);
  }
  if (size == 0) {
    free(ptr);
    return NULL;
  }
  unsigned char *base = ((unsigned char *)ptr) - 16;
  size_t old_size = *((size_t *)base);
  void *next = malloc(size);
  if (next == NULL) {
    return NULL;
  }
  size_t copy_size = old_size < size ? old_size : size;
  memcpy(next, ptr, copy_size);
  free(ptr);
  return next;
}
#else
void *malloc(size_t size) {
  if (size == 0) size = 1;
  void *ptr = malloc(size);
  return ptr;
}
#endif

void mbt_a0_alloc_reset(void) {
  g_alloc_calls = 0;
  g_alloc_bytes = 0;
  g_free_calls = 0;
  g_base_live_bytes = g_live_bytes;
  g_peak_live_bytes = g_live_bytes;
}

int64_t mbt_a0_alloc_count(void) { return g_alloc_calls; }
int64_t mbt_a0_alloc_bytes(void) { return g_alloc_bytes; }
int64_t mbt_a0_free_count(void) { return g_free_calls; }
int64_t mbt_a0_heap_peak_delta_bytes(void) {
  int64_t delta = g_peak_live_bytes - g_base_live_bytes;
  return delta < 0 ? 0 : delta;
}
int64_t mbt_a0_heap_end_delta_bytes(void) {
  return g_live_bytes - g_base_live_bytes;
}

#ifdef _WIN32
static int a0_process_memory(PROCESS_MEMORY_COUNTERS_EX *out) {
  if (out == NULL) return 0;
  memset(out, 0, sizeof(*out));
  out->cb = (DWORD)sizeof(*out);
  return GetProcessMemoryInfo(GetCurrentProcess(),
                              (PROCESS_MEMORY_COUNTERS *)out,
                              (DWORD)sizeof(*out)) ? 1 : 0;
}

int64_t mbt_a0_process_peak_working_set_bytes(void) {
  PROCESS_MEMORY_COUNTERS_EX pmc;
  if (!a0_process_memory(&pmc)) return -1;
  return (int64_t)pmc.PeakWorkingSetSize;
}

int64_t mbt_a0_process_working_set_bytes(void) {
  PROCESS_MEMORY_COUNTERS_EX pmc;
  if (!a0_process_memory(&pmc)) return -1;
  return (int64_t)pmc.WorkingSetSize;
}

int64_t mbt_a0_process_peak_pagefile_bytes(void) {
  PROCESS_MEMORY_COUNTERS_EX pmc;
  if (!a0_process_memory(&pmc)) return -1;
  return (int64_t)pmc.PeakPagefileUsage;
}
#else
int64_t mbt_a0_process_peak_working_set_bytes(void) { return -1; }
int64_t mbt_a0_process_working_set_bytes(void) { return -1; }
int64_t mbt_a0_process_peak_pagefile_bytes(void) { return -1; }
#endif
