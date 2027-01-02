///|
#cfg(target="native")
extern "C" fn a0_native_reset() -> Unit = "mbt_a0_alloc_reset"

///|
#cfg(target="native")
extern "C" fn a0_native_alloc_count() -> Int64 = "mbt_a0_alloc_count"

///|
#cfg(target="native")
extern "C" fn a0_native_alloc_bytes() -> Int64 = "mbt_a0_alloc_bytes"

///|
#cfg(target="native")
extern "C" fn a0_native_heap_peak_delta() -> Int64 = "mbt_a0_heap_peak_delta_bytes"

///|
#cfg(target="native")
extern "C" fn a0_native_heap_end_delta() -> Int64 = "mbt_a0_heap_end_delta_bytes"

///|
#cfg(target="native")
extern "C" fn a0_native_process_peak_ws() -> Int64 = "mbt_a0_process_peak_working_set_bytes"

///|
#cfg(target="native")
extern "C" fn a0_native_process_ws() -> Int64 = "mbt_a0_process_working_set_bytes"

///|
#cfg(target="native")
extern "C" fn a0_native_process_peak_pagefile() -> Int64 = "mbt_a0_process_peak_pagefile_bytes"

///|
#cfg(target="native")
fn a0_metrics() -> @harness.A0Metrics {
  @harness.A0Metrics::{
    available: true,
    reset: () => a0_native_reset(),
    alloc_count: () => a0_native_alloc_count(),
    alloc_bytes: () => a0_native_alloc_bytes(),
    heap_peak_delta: () => a0_native_heap_peak_delta(),
    heap_end_delta: () => a0_native_heap_end_delta(),
    process_peak_working_set: () => a0_native_process_peak_ws(),
    process_working_set: () => a0_native_process_ws(),
    process_peak_pagefile: () => a0_native_process_peak_pagefile(),
  }
}

///|
#cfg(target="wasm")
fn a0_metrics() -> @harness.A0Metrics {
  @harness.A0Metrics::{
    available: false,
    reset: () => (),
    alloc_count: () => 0L,
    alloc_bytes: () => 0L,
    heap_peak_delta: () => 0L,
    heap_end_delta: () => 0L,
    process_peak_working_set: () => -1L,
    process_working_set: () => -1L,
    process_peak_pagefile: () => -1L,
  }
}

///|
fn main {
  @harness.a0_run_main(@env.args(), a0_metrics())
}
