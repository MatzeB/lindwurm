//! jemalloc for every binary and test of the crate: the passes allocate many small, short-lived
//! sets and vectors, which it serves faster than the system allocator. Only with the `jemalloc`
//! feature: a program that embeds the crate and brings its own allocator leaves it off.
//!
//! With the `heap_stats` feature the allocator also counts, for the heap report of
//! `LLPARSE_TIMING` (doc/mir_layout.md).

use std::alloc::{GlobalAlloc, Layout};
use tikv_jemallocator::Jemalloc;

// Ask for transparent huge pages to reduce page faults and TLB misses on large
// functions. jemalloc reads _RJEM_MALLOC_CONF afterwards, so callers can override it.
#[unsafe(export_name = "_rjem_malloc_conf")]
pub static MALLOC_CONF: Option<&'static std::ffi::c_char> =
    // SAFETY: the C string has static storage and includes a terminating zero.
    Some(unsafe { &*c"thp:always,metadata_thp:always".as_ptr() });

#[cfg(not(feature = "heap_stats"))]
#[global_allocator]
static GLOBAL: Moving = Moving;

/// jemalloc, except that a reallocation between small sizes allocates, copies and frees. A
/// growing vector or table changes its size class each time, so that jemalloc has to move the
/// block too, but it goes there on a slow path that costs several times as much as an allocation
/// and a free, which its thread cache serves.
struct Moving;

/// The largest size moved here. jemalloc may extend a larger block in place, and copying one
/// costs more than its slow path does.
const LARGEST_MOVED: usize = 16 << 10;

// SAFETY: `alloc`, `alloc_zeroed` and `dealloc` are jemalloc's, and so is `realloc` for large
// sizes. For small ones it does what `GlobalAlloc::realloc` specifies, and does by default:
// - The caller promises that `size` is not zero and that, rounded up to `layout.align()`, it does
//   not overflow `isize`, so the layout of the new block is valid.
// - Both blocks are live and the new one was just allocated, so they do not overlap, and the
//   bytes copied, the smaller of the two sizes, are within both.
// - The old block came from this allocator with `layout`, which is from jemalloc in every case,
//   and is freed once, after the copy. If there is no new block it stays valid and null is
//   returned.
unsafe impl GlobalAlloc for Moving {
    #[inline]
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        unsafe { Jemalloc.alloc(layout) }
    }
    #[inline]
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        unsafe { Jemalloc.alloc_zeroed(layout) }
    }
    #[inline]
    unsafe fn dealloc(&self, block: *mut u8, layout: Layout) {
        unsafe { Jemalloc.dealloc(block, layout) }
    }
    #[inline]
    unsafe fn realloc(&self, block: *mut u8, layout: Layout, size: usize) -> *mut u8 {
        if size > LARGEST_MOVED || layout.size() > LARGEST_MOVED {
            return unsafe { Jemalloc.realloc(block, layout, size) };
        }
        unsafe {
            let moved = Jemalloc.alloc(Layout::from_size_align_unchecked(size, layout.align()));
            if !moved.is_null() {
                std::ptr::copy_nonoverlapping(block, moved, layout.size().min(size));
                Jemalloc.dealloc(block, layout);
            }
            moved
        }
    }
}

#[cfg(feature = "heap_stats")]
#[global_allocator]
static GLOBAL: heap_stats::Counting = heap_stats::Counting;

/// What is allocated, counted in requested bytes (jemalloc rounds them up to its size classes).
/// Only for measuring: every allocation updates shared counters.
#[cfg(feature = "heap_stats")]
pub(crate) mod heap_stats {
    use super::Moving;
    use std::alloc::{GlobalAlloc, Layout};
    use std::cell::Cell;
    use std::collections::HashMap;
    use std::fmt::Write;
    use std::sync::atomic::{AtomicUsize, Ordering::Relaxed};
    use std::sync::{Mutex, OnceLock};

    static LIVE_BYTES: AtomicUsize = AtomicUsize::new(0);
    /// The largest `LIVE_BYTES` since the innermost [`measure`] in progress began.
    static PEAK_BYTES: AtomicUsize = AtomicUsize::new(0);
    static LIVE_BLOCKS: AtomicUsize = AtomicUsize::new(0);
    /// Allocations made, a reallocation counted as one.
    static ALLOCATIONS: AtomicUsize = AtomicUsize::new(0);

    /// Sizes up to this have a class per 8 bytes, larger ones a class per power of two.
    const EXACT: usize = 4096;
    const CLASSES: usize = EXACT / 8 + 1 + usize::BITS as usize;
    static LIVE_BY_CLASS: [AtomicUsize; CLASSES] = [const { AtomicUsize::new(0) }; CLASSES];

    fn class_of(size: usize) -> usize {
        if size <= EXACT {
            size.div_ceil(8)
        } else {
            EXACT / 8 + 1 + size.ilog2() as usize
        }
    }

    /// The largest size of an exact class, the smallest of a class of a power of two.
    fn class_size(class: usize) -> usize {
        if class <= EXACT / 8 {
            class * 8
        } else {
            1 << (class - EXACT / 8 - 1)
        }
    }

    /// The allocator of the crate with this feature: the one without it, counted.
    pub struct Counting;

    fn added(size: usize) {
        let live = LIVE_BYTES.fetch_add(size, Relaxed) + size;
        PEAK_BYTES.fetch_max(live, Relaxed);
        LIVE_BLOCKS.fetch_add(1, Relaxed);
        ALLOCATIONS.fetch_add(1, Relaxed);
        LIVE_BY_CLASS[class_of(size)].fetch_add(1, Relaxed);
        sample(size);
    }

    fn removed(size: usize) {
        LIVE_BYTES.fetch_sub(size, Relaxed);
        LIVE_BLOCKS.fetch_sub(1, Relaxed);
        LIVE_BY_CLASS[class_of(size)].fetch_sub(1, Relaxed);
    }

    // SAFETY: every call goes to `Moving` unchanged; the counters do not touch the memory. A
    // reallocation counts as one allocation however `Moving` serves it.
    unsafe impl GlobalAlloc for Counting {
        unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
            let block = unsafe { Moving.alloc(layout) };
            if !block.is_null() {
                added(layout.size());
            }
            block
        }
        unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
            let block = unsafe { Moving.alloc_zeroed(layout) };
            if !block.is_null() {
                added(layout.size());
            }
            block
        }
        unsafe fn dealloc(&self, block: *mut u8, layout: Layout) {
            removed(layout.size());
            unsafe { Moving.dealloc(block, layout) }
        }
        unsafe fn realloc(&self, block: *mut u8, layout: Layout, size: usize) -> *mut u8 {
            let moved = unsafe { Moving.realloc(block, layout, size) };
            if !moved.is_null() {
                removed(layout.size());
                added(size);
            }
            moved
        }
    }

    /// The class whose allocations are sampled now, `usize::MAX` for none. The allocator cannot
    /// read the environment itself: that allocates.
    static SAMPLED_CLASS: AtomicUsize = AtomicUsize::new(usize::MAX);
    static SEEN: AtomicUsize = AtomicUsize::new(0);
    /// One allocation of the sampled class in this many, a prime so that a repeating sequence of
    /// allocations is not always met at the same place.
    const SAMPLE_EVERY: usize = 1009;
    static SAMPLES: Mutex<Option<HashMap<String, usize>>> = Mutex::new(None);

    thread_local! {
        /// Set while a sample is taken, whose own allocations are not sampled.
        static SAMPLING: Cell<bool> = const { Cell::new(false) };
    }

    fn sample(size: usize) {
        if SAMPLED_CLASS.load(Relaxed) != class_of(size)
            || SAMPLING.get()
            || std::thread::panicking()
            || !SEEN.fetch_add(1, Relaxed).is_multiple_of(SAMPLE_EVERY)
        {
            return;
        }
        SAMPLING.set(true);
        let trace = std::backtrace::Backtrace::force_capture().to_string();
        // The innermost calls in the crate's sources. A frame is two lines, `  12: function` and
        // `at path:line:column`, the second only with debug information.
        let mut function = "";
        let mut frames = Vec::new();
        for line in trace.lines() {
            let Some(place) = line.trim_start().strip_prefix("at ") else {
                function = line.split_once(": ").map_or(line, |(_, name)| name);
                continue;
            };
            let place = place
                .strip_prefix(env!("CARGO_MANIFEST_DIR"))
                .or_else(|| place.strip_prefix('.'))
                .and_then(|place| place.strip_prefix('/'));
            if let Some(place) = place
                && place.starts_with("src/")
                && !place.starts_with("src/allocator.rs")
            {
                // Generic arguments are long and say little.
                let name = function.split('<').next().unwrap_or(function);
                frames.push(format!("{place} {name}"));
                if frames.len() == 6 {
                    break;
                }
            }
        }
        let mut samples = SAMPLES.lock().unwrap();
        *samples
            .get_or_insert_default()
            .entry(frames.join("\n        "))
            .or_default() += 1;
        drop(samples);
        SAMPLING.set(false);
    }

    /// The class of the size `LLPARSE_HEAP_SAMPLE` gives, `usize::MAX` without one.
    fn class_to_sample() -> usize {
        static CLASS: OnceLock<usize> = OnceLock::new();
        *CLASS.get_or_init(|| {
            std::env::var("LLPARSE_HEAP_SAMPLE").map_or(usize::MAX, |size| {
                let size = size.parse();
                class_of(size.expect("LLPARSE_HEAP_SAMPLE is a size in bytes"))
            })
        })
    }

    /// The stage `LLPARSE_HEAP_STAGE` names.
    fn stage_of_interest() -> Option<&'static str> {
        static STAGE: OnceLock<Option<String>> = OnceLock::new();
        STAGE
            .get_or_init(|| std::env::var("LLPARSE_HEAP_STAGE").ok())
            .as_deref()
    }

    /// The runs of one stage.
    struct Stage {
        name: String,
        allocations: usize,
        /// Live bytes and blocks at the end less those at the start, summed over the runs.
        bytes: isize,
        blocks: isize,
        /// The most live bytes at any time of a run, those from before it included.
        peak: usize,
    }
    /// The stages in the order they first ended.
    static STAGES: Mutex<Vec<Stage>> = Mutex::new(Vec::new());
    /// The live bytes and the blocks of each class after the run of the stage of
    /// `LLPARSE_HEAP_STAGE` that left the most bytes.
    static CLASSES_AFTER: Mutex<Option<(usize, Vec<usize>)>> = Mutex::new(None);

    /// Run `body`, adding what it allocates to the stage `name`. A stage within another counts
    /// for both, as its time does.
    pub fn measure<T>(name: &str, body: impl FnOnce() -> T) -> T {
        let of_interest = stage_of_interest() == Some(name);
        if of_interest {
            SAMPLED_CLASS.store(class_to_sample(), Relaxed);
        }
        let allocations = ALLOCATIONS.load(Relaxed);
        let blocks = LIVE_BLOCKS.load(Relaxed);
        let bytes = LIVE_BYTES.load(Relaxed);
        let outer_peak = PEAK_BYTES.swap(bytes, Relaxed);
        let result = body();
        let peak = PEAK_BYTES.fetch_max(outer_peak, Relaxed);
        let live = LIVE_BYTES.load(Relaxed);
        let run = Stage {
            name: String::new(),
            allocations: ALLOCATIONS.load(Relaxed) - allocations,
            bytes: live.wrapping_sub(bytes) as isize,
            blocks: LIVE_BLOCKS.load(Relaxed).wrapping_sub(blocks) as isize,
            peak,
        };
        if of_interest {
            SAMPLED_CLASS.store(usize::MAX, Relaxed);
            let mut after = CLASSES_AFTER.lock().unwrap();
            if after.as_ref().is_none_or(|(most, _)| live > *most) {
                let classes = LIVE_BY_CLASS.iter().map(|blocks| blocks.load(Relaxed));
                *after = Some((live, classes.collect()));
            }
        }
        let mut stages = STAGES.lock().unwrap();
        match stages.iter_mut().find(|stage| stage.name == name) {
            Some(stage) => {
                stage.allocations += run.allocations;
                stage.bytes += run.bytes;
                stage.blocks += run.blocks;
                stage.peak = stage.peak.max(run.peak);
            }
            None => stages.push(Stage {
                name: name.to_string(),
                ..run
            }),
        }
        result
    }

    /// Megabytes of 10^6 bytes, as the peak footprint is given.
    fn mb(bytes: f64) -> f64 {
        bytes / 1e6
    }

    /// The heap part of the timing report, and the stages cleared.
    pub fn report() -> String {
        let mut out = String::from(
            "heap, by stage:\n allocations     net blocks         net MB    peak MB  stage\n",
        );
        for stage in std::mem::take(&mut *STAGES.lock().unwrap()) {
            let (net, peak) = (mb(stage.bytes as f64), mb(stage.peak as f64));
            writeln!(
                out,
                "{:12} {:+14} {net:+14.3} {peak:10.3}  {}",
                stage.allocations, stage.blocks, stage.name
            )
            .unwrap();
        }
        writeln!(
            out,
            "heap: peak {:.3} MB, live at the end {:.3} MB in {} blocks, {} allocations",
            mb(PEAK_BYTES.load(Relaxed) as f64),
            mb(LIVE_BYTES.load(Relaxed) as f64),
            LIVE_BLOCKS.load(Relaxed),
            ALLOCATIONS.load(Relaxed)
        )
        .unwrap();
        if let Some((live, classes)) = CLASSES_AFTER.lock().unwrap().take() {
            let stage = stage_of_interest().unwrap_or_default();
            writeln!(
                out,
                "live blocks by size after {stage}, {:.3} MB in all:",
                mb(live as f64)
            )
            .unwrap();
            let mut classes: Vec<(usize, usize)> = classes.into_iter().enumerate().collect();
            classes.sort_by_key(|&(class, blocks)| std::cmp::Reverse(class_size(class) * blocks));
            for (class, blocks) in classes.into_iter().filter(|&(_, n)| n > 0).take(30) {
                let size = class_size(class);
                let bound = if class > EXACT / 8 { ">=" } else { "<=" };
                let bytes = mb((size * blocks) as f64);
                writeln!(out, "{blocks:12} x {bound} {size:<9} {bytes:10.3} MB").unwrap();
            }
        }
        if let Some(samples) = SAMPLES.lock().unwrap().take() {
            let mut samples: Vec<(String, usize)> = samples.into_iter().collect();
            samples.sort_by(|a, b| b.1.cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
            writeln!(
                out,
                "allocations of the sampled size, one in {SAMPLE_EVERY}:"
            )
            .unwrap();
            for (frames, count) in samples.into_iter().take(30) {
                writeln!(out, "{count:6}  {frames}").unwrap();
            }
        }
        out
    }
}
