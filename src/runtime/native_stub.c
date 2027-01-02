#include <stdint.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

/*
 * Native support for the A1 runtime memory layer and the A2 hero kernels.
 *
 * A1: alignment helpers for AlignedBlock.
 * A2: a persistent native worker pool that dispatches balanced chunks to real
 * OS threads and calls MoonBit kernel callbacks.  All numerical algorithms
 * remain in MoonBit (.mbt); this file only provides ABI, threading and
 * scheduling glue.
 *
 * MoonBit FixedArray[T] crosses the C ABI as T* (a pointer to the first
 * element, with the MoonBit object header immediately before it).  A
 * MoonBit Array[T] argument crosses as a borrowed pointer to a small wrapper
 * `{ T *data; int32_t len; }`; `data` is the backing FixedArray pointer.  The
 * wrappers below extract `data` and forward it to kernel callbacks whose
 * parameters are FixedArray[T] (raw pointers), so array data is shared with
 * worker threads without copying and callbacks only borrow the buffers.
 */

int32_t mbt_runtime_alignment_offset_f64(double *ptr, int32_t alignment_bytes) {
  if (ptr == NULL || alignment_bytes <= 0) {
    return 0;
  }
  uintptr_t align = (uintptr_t)alignment_bytes;
  uintptr_t addr = (uintptr_t)ptr;
  uintptr_t rem = addr % align;
  if (rem == 0) {
    return 0;
  }
  uintptr_t pad = align - rem;
  return (int32_t)(pad / sizeof(double));
}

int32_t mbt_runtime_is_aligned_f64(double *ptr, int32_t offset, int32_t alignment_bytes) {
  if (ptr == NULL || alignment_bytes <= 0 || offset < 0) {
    return 0;
  }
  uintptr_t addr = (uintptr_t)(ptr + offset);
  return (addr % (uintptr_t)alignment_bytes) == 0 ? 1 : 0;
}

/* ---------- native thread pool ---------- */

#ifdef _WIN32
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0601
#endif
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
typedef CRITICAL_SECTION mbt_mutex_t;
typedef CONDITION_VARIABLE mbt_cond_t;
typedef HANDLE mbt_thread_t;
#define MBT_THREAD_RET DWORD WINAPI
#define MBT_THREAD_RET_TYPE DWORD
#define MBT_THREAD_ARG LPVOID
#else
#include <pthread.h>
typedef pthread_mutex_t mbt_mutex_t;
typedef pthread_cond_t mbt_cond_t;
typedef pthread_t mbt_thread_t;
#define MBT_THREAD_RET void *
#define MBT_THREAD_RET_TYPE void *
#define MBT_THREAD_ARG void *
#endif

#define MBT_POOL_MAX_WORKERS 64

struct mbt_array_i32 {
  int32_t *data;
  int32_t len;
};

struct mbt_array_u64 {
  uint64_t *data;
  int32_t len;
};

struct mbt_array_f64 {
  double *data;
  int32_t len;
};

typedef void (*mbt_pool_invoke_fn)(void *job, int32_t chunk, int32_t worker,
                                   int32_t start, int32_t end);

struct mbt_pool_state {
  int initialized;
  mbt_mutex_t mutex;
  mbt_cond_t work_cond;
  mbt_cond_t done_cond;
  int32_t max_threads;
  int32_t created_workers;
  int32_t shutdown;
  int32_t generation;
  int32_t job_workers;
  int32_t pending_workers;
  int32_t job_generation;
  int32_t n_chunks;
  const int32_t *chunk_starts;
  mbt_pool_invoke_fn invoke;
  void *job;
  int32_t next_chunk;
  int32_t last_chunks;
  int32_t last_effective_threads;
  int32_t last_worker_chunks[MBT_POOL_MAX_WORKERS];
  int64_t total_parallel_calls;
  int64_t total_serial_calls;
  int64_t total_chunks_executed;
};

static struct mbt_pool_state g_pool;
static mbt_thread_t g_worker_threads[MBT_POOL_MAX_WORKERS];

static void pool_lock(void) {
#ifdef _WIN32
  EnterCriticalSection(&g_pool.mutex);
#else
  pthread_mutex_lock(&g_pool.mutex);
#endif
}

static void pool_unlock(void) {
#ifdef _WIN32
  LeaveCriticalSection(&g_pool.mutex);
#else
  pthread_mutex_unlock(&g_pool.mutex);
#endif
}

static void pool_cond_wait(mbt_cond_t *cond) {
#ifdef _WIN32
  SleepConditionVariableCS(cond, &g_pool.mutex, INFINITE);
#else
  pthread_cond_wait(cond, &g_pool.mutex);
#endif
}

static void pool_cond_signal(mbt_cond_t *cond) {
#ifdef _WIN32
  WakeConditionVariable(cond);
#else
  pthread_cond_signal(cond);
#endif
}

static void pool_cond_broadcast(mbt_cond_t *cond) {
#ifdef _WIN32
  WakeAllConditionVariable(cond);
#else
  pthread_cond_broadcast(cond);
#endif
}

static int32_t pool_fetch_chunk(void) {
#ifdef _WIN32
  return (int32_t)InterlockedIncrement((volatile LONG *)&g_pool.next_chunk) - 1;
#else
  return __sync_fetch_and_add(&g_pool.next_chunk, 1);
#endif
}

static MBT_THREAD_RET pool_worker_main(MBT_THREAD_ARG arg) {
  int32_t worker_id = (int32_t)(intptr_t)arg;
  int32_t local_generation = 0;
  for (;;) {
    pool_lock();
    while (!g_pool.shutdown && g_pool.generation == local_generation) {
      pool_cond_wait(&g_pool.work_cond);
    }
    if (g_pool.shutdown) {
      pool_unlock();
      break;
    }
    int32_t generation = g_pool.generation;
    local_generation = generation;
    int32_t participates = worker_id < g_pool.job_workers;
    if (!participates) {
      pool_unlock();
      continue;
    }
    mbt_pool_invoke_fn invoke = g_pool.invoke;
    void *job = g_pool.job;
    int32_t n_chunks = g_pool.n_chunks;
    const int32_t *starts = g_pool.chunk_starts;
    pool_unlock();

    int32_t count = 0;
    for (;;) {
      int32_t chunk = pool_fetch_chunk();
      if (chunk < 0 || chunk >= n_chunks) {
        break;
      }
      invoke(job, chunk, worker_id + 1, starts[chunk], starts[chunk + 1]);
      count++;
    }

    pool_lock();
    g_pool.last_worker_chunks[worker_id + 1] = count;
    g_pool.total_chunks_executed += count;
    g_pool.pending_workers--;
    if (g_pool.pending_workers == 0) {
      pool_cond_signal(&g_pool.done_cond);
    }
    pool_unlock();
  }
  return (MBT_THREAD_RET_TYPE)0;
}

static void pool_ensure_init(void) {
  if (g_pool.initialized) {
    return;
  }
#ifdef _WIN32
  InitializeCriticalSection(&g_pool.mutex);
  InitializeConditionVariable(&g_pool.work_cond);
  InitializeConditionVariable(&g_pool.done_cond);
#else
  pthread_mutex_init(&g_pool.mutex, NULL);
  pthread_cond_init(&g_pool.work_cond, NULL);
  pthread_cond_init(&g_pool.done_cond, NULL);
#endif
  g_pool.max_threads = 0;
  g_pool.created_workers = 0;
  g_pool.shutdown = 0;
  g_pool.generation = 0;
  g_pool.job_workers = 0;
  g_pool.pending_workers = 0;
  g_pool.n_chunks = 0;
  g_pool.chunk_starts = NULL;
  g_pool.invoke = NULL;
  g_pool.job = NULL;
  g_pool.next_chunk = 0;
  g_pool.initialized = 1;
}

int32_t mbt_pool_set_max_threads(int32_t max_threads) {
  pool_ensure_init();
  if (max_threads < 1) {
    max_threads = 1;
  }
  if (max_threads > MBT_POOL_MAX_WORKERS) {
    max_threads = MBT_POOL_MAX_WORKERS;
  }
  pool_lock();
  g_pool.max_threads = max_threads;
  pool_unlock();
  return max_threads;
}

int32_t mbt_pool_get_max_threads(void) {
  pool_ensure_init();
  pool_lock();
  int32_t value = g_pool.max_threads;
  pool_unlock();
  return value;
}

int32_t mbt_pool_threads_created(void) {
  pool_ensure_init();
  pool_lock();
  int32_t value = g_pool.created_workers + 1;
  pool_unlock();
  return value;
}

static int32_t pool_ensure_workers_locked(int32_t requested_total) {
  int32_t want_workers = requested_total - 1;
  if (want_workers > MBT_POOL_MAX_WORKERS - 1) {
    want_workers = MBT_POOL_MAX_WORKERS - 1;
  }
  while (g_pool.created_workers < want_workers) {
    int32_t id = g_pool.created_workers;
    mbt_thread_t thread;
#ifdef _WIN32
    thread = CreateThread(NULL, 0, pool_worker_main, (LPVOID)(intptr_t)id, 0,
                          NULL);
    if (thread == NULL) {
      break;
    }
#else
    if (pthread_create(&thread, NULL, pool_worker_main, (void *)(intptr_t)id) !=
        0) {
      break;
    }
#endif
    g_worker_threads[id] = thread;
    g_pool.created_workers++;
  }
  return g_pool.created_workers;
}

static int32_t pool_run(int32_t requested_threads, int32_t n_chunks,
                        const int32_t *chunk_starts,
                        mbt_pool_invoke_fn invoke, void *job) {
  if (n_chunks <= 0) {
    return 0;
  }
  pool_ensure_init();
  pool_lock();
  if (requested_threads < 1) {
    requested_threads = 1;
  }
  int32_t configured = g_pool.max_threads;
  if (configured < 1) {
    configured = 1;
  }
  if (requested_threads > configured) {
    requested_threads = configured;
  }
  if (requested_threads > n_chunks) {
    requested_threads = n_chunks;
  }
  if (requested_threads <= 1) {
    g_pool.total_serial_calls++;
    g_pool.last_chunks = n_chunks;
    g_pool.last_effective_threads = 1;
    for (int32_t i = 0; i < MBT_POOL_MAX_WORKERS; i++) {
      g_pool.last_worker_chunks[i] = 0;
    }
    pool_unlock();
    for (int32_t chunk = 0; chunk < n_chunks; chunk++) {
      invoke(job, chunk, 0, chunk_starts[chunk], chunk_starts[chunk + 1]);
    }
    pool_lock();
    g_pool.last_worker_chunks[0] = n_chunks;
    g_pool.total_chunks_executed += n_chunks;
    pool_unlock();
    return 1;
  }

  int32_t available_workers = pool_ensure_workers_locked(requested_threads);
  int32_t effective = requested_threads;
  if (effective > available_workers + 1) {
    effective = available_workers + 1;
  }
  if (effective <= 1) {
    g_pool.total_serial_calls++;
    g_pool.last_chunks = n_chunks;
    g_pool.last_effective_threads = 1;
    for (int32_t i = 0; i < MBT_POOL_MAX_WORKERS; i++) {
      g_pool.last_worker_chunks[i] = 0;
    }
    pool_unlock();
    for (int32_t chunk = 0; chunk < n_chunks; chunk++) {
      invoke(job, chunk, 0, chunk_starts[chunk], chunk_starts[chunk + 1]);
    }
    pool_lock();
    g_pool.last_worker_chunks[0] = n_chunks;
    g_pool.total_chunks_executed += n_chunks;
    pool_unlock();
    return 1;
  }

  g_pool.job_workers = effective - 1;
  g_pool.pending_workers = effective - 1;
  g_pool.n_chunks = n_chunks;
  g_pool.chunk_starts = chunk_starts;
  g_pool.invoke = invoke;
  g_pool.job = job;
  g_pool.next_chunk = 0;
  g_pool.last_chunks = n_chunks;
  g_pool.last_effective_threads = effective;
  for (int32_t i = 0; i < MBT_POOL_MAX_WORKERS; i++) {
    g_pool.last_worker_chunks[i] = 0;
  }
  g_pool.total_parallel_calls++;
  g_pool.generation++;
  pool_cond_broadcast(&g_pool.work_cond);
  pool_unlock();

  int32_t main_chunks = 0;
  for (;;) {
    int32_t chunk = pool_fetch_chunk();
    if (chunk < 0 || chunk >= n_chunks) {
      break;
    }
    invoke(job, chunk, 0, chunk_starts[chunk], chunk_starts[chunk + 1]);
    main_chunks++;
  }

  pool_lock();
  while (g_pool.pending_workers > 0) {
    pool_cond_wait(&g_pool.done_cond);
  }
  g_pool.last_worker_chunks[0] = main_chunks;
  g_pool.total_chunks_executed += main_chunks;
  pool_unlock();
  return effective;
}

int32_t mbt_pool_last_chunks(void) {
  pool_ensure_init();
  return g_pool.last_chunks;
}

int32_t mbt_pool_last_effective_threads(void) {
  pool_ensure_init();
  return g_pool.last_effective_threads;
}

int32_t mbt_pool_last_worker_chunks(int32_t worker) {
  pool_ensure_init();
  if (worker < 0 || worker >= MBT_POOL_MAX_WORKERS) {
    return 0;
  }
  return g_pool.last_worker_chunks[worker];
}

int64_t mbt_pool_total_parallel_calls(void) {
  pool_ensure_init();
  return g_pool.total_parallel_calls;
}

int64_t mbt_pool_total_serial_calls(void) {
  pool_ensure_init();
  return g_pool.total_serial_calls;
}

int64_t mbt_pool_total_chunks_executed(void) {
  pool_ensure_init();
  return g_pool.total_chunks_executed;
}

/* ---------- pooled kernel dispatch wrappers ---------- */

/* CSR SpMV: callback(chunk, worker, start_row, end_row, row_ptr, col_indices,
 * values, x, y, status). */
typedef void (*spmv_csr_cb)(int32_t, int32_t, int32_t, int32_t, int32_t *,
                            int32_t *, double *, double *, double *, int32_t *);

struct spmv_csr_job {
  spmv_csr_cb cb;
  int32_t *row_ptr;
  int32_t *col_indices;
  double *values;
  double *x;
  double *y;
  int32_t *status;
};

static void invoke_spmv_csr(void *raw, int32_t chunk, int32_t worker,
                            int32_t start, int32_t end) {
  struct spmv_csr_job *job = (struct spmv_csr_job *)raw;
  job->cb(chunk, worker, start, end, job->row_ptr, job->col_indices,
          job->values, job->x, job->y, job->status);
}

int32_t mbt_pool_run_spmv_csr(int32_t workers, int32_t n_chunks,
                              struct mbt_array_i32 *chunk_starts,
                              struct mbt_array_i32 *row_ptr,
                              struct mbt_array_i32 *col_indices,
                              struct mbt_array_f64 *values,
                              struct mbt_array_f64 *x,
                              struct mbt_array_f64 *y,
                              struct mbt_array_i32 *status,
                              spmv_csr_cb cb) {
  struct spmv_csr_job job;
  job.cb = cb;
  job.row_ptr = row_ptr->data;
  job.col_indices = col_indices->data;
  job.values = values->data;
  job.x = x->data;
  job.y = y->data;
  job.status = status->data;
  return pool_run(workers, n_chunks, chunk_starts->data, invoke_spmv_csr,
                  &job);
}

/* SELL-C-sigma SpMV: callback(chunk, worker, start_block, end_block, values,
 * values_offset, sigma, col_indices, slice_lengths, slice_offsets,
 * row_lengths, row_permutation, x, y, status). */
typedef void (*spmv_sell_cb)(int32_t, int32_t, int32_t, int32_t, double *,
                             int32_t, int32_t, int32_t *, int32_t *, int32_t *,
                             int32_t *, int32_t *, double *, double *,
                             int32_t *);

struct spmv_sell_job {
  spmv_sell_cb cb;
  double *values;
  int32_t values_offset;
  int32_t sigma;
  int32_t *col_indices;
  int32_t *slice_lengths;
  int32_t *slice_offsets;
  int32_t *row_lengths;
  int32_t *row_permutation;
  double *x;
  double *y;
  int32_t *status;
};

static void invoke_spmv_sell(void *raw, int32_t chunk, int32_t worker,
                             int32_t start, int32_t end) {
  struct spmv_sell_job *job = (struct spmv_sell_job *)raw;
  job->cb(chunk, worker, start, end, job->values, job->values_offset,
          job->sigma, job->col_indices, job->slice_lengths,
          job->slice_offsets, job->row_lengths, job->row_permutation, job->x,
          job->y, job->status);
}

int32_t mbt_pool_run_spmv_sell(int32_t workers, int32_t n_chunks,
                               struct mbt_array_i32 *chunk_starts,
                               double *values, int32_t values_offset,
                               int32_t sigma,
                               int32_t *col_indices,
                               int32_t *slice_lengths,
                               int32_t *slice_offsets,
                               int32_t *row_lengths,
                               int32_t *row_permutation,
                               struct mbt_array_f64 *x,
                               struct mbt_array_f64 *y,
                               struct mbt_array_i32 *status,
                               spmv_sell_cb cb) {
  struct spmv_sell_job job;
  job.cb = cb;
  job.values = values;
  job.values_offset = values_offset;
  job.sigma = sigma;
  job.col_indices = col_indices;
  job.slice_lengths = slice_lengths;
  job.slice_offsets = slice_offsets;
  job.row_lengths = row_lengths;
  job.row_permutation = row_permutation;
  job.x = x->data;
  job.y = y->data;
  job.status = status->data;
  return pool_run(workers, n_chunks, chunk_starts->data, invoke_spmv_sell,
                  &job);
}

/* BSR SpMV: callback(chunk, worker, start_block_row, end_block_row,
 * block_row_ptr, block_col_indices, values, values_offset, block_size, cols,
 * x, y, status). */
typedef void (*spmv_bsr_cb)(int32_t, int32_t, int32_t, int32_t, int32_t *,
                            int32_t *, double *, int32_t, int32_t, int32_t,
                            int32_t, double *, double *, int32_t *);

struct spmv_bsr_job {
  spmv_bsr_cb cb;
  int32_t *block_row_ptr;
  int32_t *block_col_indices;
  double *values;
  int32_t values_offset;
  int32_t block_size;
  int32_t cols;
  int32_t rows;
  double *x;
  double *y;
  int32_t *status;
};

static void invoke_spmv_bsr(void *raw, int32_t chunk, int32_t worker,
                            int32_t start, int32_t end) {
  struct spmv_bsr_job *job = (struct spmv_bsr_job *)raw;
  job->cb(chunk, worker, start, end, job->block_row_ptr,
          job->block_col_indices, job->values, job->values_offset,
          job->block_size, job->cols, job->rows, job->x, job->y,
          job->status);
}

int32_t mbt_pool_run_spmv_bsr(int32_t workers, int32_t n_chunks,
                              struct mbt_array_i32 *chunk_starts,
                              int32_t *block_row_ptr,
                              int32_t *block_col_indices,
                              double *values, int32_t values_offset,
                              int32_t block_size, int32_t cols, int32_t rows,
                              struct mbt_array_f64 *x,
                              struct mbt_array_f64 *y,
                              struct mbt_array_i32 *status,
                              spmv_bsr_cb cb) {
  struct spmv_bsr_job job;
  job.cb = cb;
  job.block_row_ptr = block_row_ptr;
  job.block_col_indices = block_col_indices;
  job.values = values;
  job.values_offset = values_offset;
  job.block_size = block_size;
  job.cols = cols;
  job.rows = rows;
  job.x = x->data;
  job.y = y->data;
  job.status = status->data;
  return pool_run(workers, n_chunks, chunk_starts->data, invoke_spmv_bsr,
                  &job);
}

/* Vector chunk dispatch: callback(chunk, worker, start, end, x, y, out,
 * alpha, status). */
typedef void (*vector_chunk_cb)(int32_t, int32_t, int32_t, int32_t, double *,
                                double *, double *, double, int32_t *);

struct vector_chunk_job {
  vector_chunk_cb cb;
  double *x;
  double *y;
  double *out;
  double alpha;
  int32_t *status;
};

static void invoke_vector_chunk(void *raw, int32_t chunk, int32_t worker,
                                int32_t start, int32_t end) {
  struct vector_chunk_job *job = (struct vector_chunk_job *)raw;
  job->cb(chunk, worker, start, end, job->x, job->y, job->out, job->alpha,
          job->status);
}

int32_t mbt_pool_run_vector(int32_t workers, int32_t n_chunks,
                            struct mbt_array_i32 *chunk_starts, double alpha,
                            struct mbt_array_f64 *x,
                            struct mbt_array_f64 *y,
                            struct mbt_array_f64 *out,
                            struct mbt_array_i32 *status,
                            vector_chunk_cb cb) {
  struct vector_chunk_job job;
  job.cb = cb;
  job.x = x->data;
  job.y = y->data;
  job.out = out->data;
  job.alpha = alpha;
  job.status = status->data;
  return pool_run(workers, n_chunks, chunk_starts->data, invoke_vector_chunk,
                  &job);
}

/* SpGEMM numeric rows: callback(chunk, worker, start_row, end_row,
 * a_row_ptr, a_col_indices, a_values, a_cols,
 * b_row_ptr, b_col_indices, b_values, b_cols,
 * pattern_row_ptr, pattern_col_indices,
 * acc_flat, touched_flat, scratch_values, status). */
typedef void (*spgemm_rows_cb)(int32_t, int32_t, int32_t, int32_t, int32_t *,
                               int32_t *, double *, int32_t, int32_t *,
                               int32_t *, double *, int32_t, int32_t *,
                               int32_t *, double *, uint64_t *, double *,
                               int32_t *);

struct spgemm_rows_job {
  spgemm_rows_cb cb;
  int32_t *a_row_ptr;
  int32_t *a_col_indices;
  double *a_values;
  int32_t a_cols;
  int32_t *b_row_ptr;
  int32_t *b_col_indices;
  double *b_values;
  int32_t b_cols;
  int32_t *pattern_row_ptr;
  int32_t *pattern_col_indices;
  double *acc_flat;
  uint64_t *touched_flat;
  double *scratch_values;
  int32_t *status;
};

static void invoke_spgemm_rows(void *raw, int32_t chunk, int32_t worker,
                               int32_t start, int32_t end) {
  struct spgemm_rows_job *job = (struct spgemm_rows_job *)raw;
  job->cb(chunk, worker, start, end, job->a_row_ptr, job->a_col_indices,
          job->a_values, job->a_cols, job->b_row_ptr, job->b_col_indices,
          job->b_values, job->b_cols, job->pattern_row_ptr,
          job->pattern_col_indices, job->acc_flat, job->touched_flat,
          job->scratch_values, job->status);
}

int32_t mbt_pool_run_spgemm_rows(
    int32_t workers, int32_t n_chunks, struct mbt_array_i32 *chunk_starts,
    struct mbt_array_i32 *a_row_ptr, struct mbt_array_i32 *a_col_indices,
    struct mbt_array_f64 *a_values, int32_t a_cols,
    struct mbt_array_i32 *b_row_ptr, struct mbt_array_i32 *b_col_indices,
    struct mbt_array_f64 *b_values, int32_t b_cols,
    struct mbt_array_i32 *pattern_row_ptr,
    struct mbt_array_i32 *pattern_col_indices,
    struct mbt_array_f64 *acc_flat, struct mbt_array_u64 *touched_flat,
    struct mbt_array_f64 *scratch_values, struct mbt_array_i32 *status,
    spgemm_rows_cb cb) {
  struct spgemm_rows_job job;
  job.cb = cb;
  job.a_row_ptr = a_row_ptr->data;
  job.a_col_indices = a_col_indices->data;
  job.a_values = a_values->data;
  job.a_cols = a_cols;
  job.b_row_ptr = b_row_ptr->data;
  job.b_col_indices = b_col_indices->data;
  job.b_values = b_values->data;
  job.b_cols = b_cols;
  job.pattern_row_ptr = pattern_row_ptr->data;
  job.pattern_col_indices = pattern_col_indices->data;
  job.acc_flat = acc_flat->data;
  job.touched_flat = touched_flat->data;
  job.scratch_values = scratch_values->data;
  job.status = status->data;
  return pool_run(workers, n_chunks, chunk_starts->data, invoke_spgemm_rows,
                  &job);
}
/* ---------- A4 raw pointer zero-copy helpers ---------- */

uint64_t mbt_runtime_raw_alloc(int64_t byte_length, int32_t alignment_bytes) {
  if (byte_length < 0) {
    return 0;
  }
  if (alignment_bytes < 8) {
    alignment_bytes = 8;
  }
  if ((alignment_bytes & (alignment_bytes - 1)) != 0) {
    return 0;
  }
  size_t bytes = (size_t)(byte_length > 0 ? byte_length : 1);
  size_t align = (size_t)alignment_bytes;
  if (bytes > SIZE_MAX - align - sizeof(void *)) {
    return 0;
  }
  void *base = malloc(bytes + align + sizeof(void *));
  if (base == NULL) {
    return 0;
  }
  uintptr_t raw = (uintptr_t)base + sizeof(void *);
  uintptr_t aligned = (raw + align - 1) & ~(align - 1);
  ((void **)aligned)[-1] = base;
  memset((void *)aligned, 0, bytes);
  return (uint64_t)aligned;
}

void mbt_runtime_raw_free(uint64_t address) {
  if (address == 0) {
    return;
  }
  void *base = ((void **)(uintptr_t)address)[-1];
  free(base);
}

int32_t mbt_runtime_raw_is_aligned(uint64_t address, int32_t alignment_bytes) {
  if (address == 0 || alignment_bytes <= 0) {
    return 0;
  }
  return (((uintptr_t)address) % (uintptr_t)alignment_bytes) == 0 ? 1 : 0;
}

double mbt_runtime_raw_load_f64(uint64_t address, int32_t index) {
  double value = 0.0;
  if (address == 0 || index < 0) {
    return 0.0;
  }
  memcpy(&value, (const void *)(uintptr_t)(address + (uint64_t)index * 8u),
         sizeof(value));
  return value;
}

void mbt_runtime_raw_store_f64(uint64_t address, int32_t index, double value) {
  if (address == 0 || index < 0) {
    return;
  }
  memcpy((void *)(uintptr_t)(address + (uint64_t)index * 8u), &value,
         sizeof(value));
}

int32_t mbt_runtime_raw_load_i32(uint64_t address, int32_t index) {
  int32_t value = 0;
  if (address == 0 || index < 0) {
    return 0;
  }
  memcpy(&value, (const void *)(uintptr_t)(address + (uint64_t)index * 4u),
         sizeof(value));
  return value;
}

void mbt_runtime_raw_store_i32(uint64_t address, int32_t index, int32_t value) {
  if (address == 0 || index < 0) {
    return;
  }
  memcpy((void *)(uintptr_t)(address + (uint64_t)index * 4u), &value,
         sizeof(value));
}
