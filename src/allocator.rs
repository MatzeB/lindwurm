//! jemalloc for every binary and test of the crate: the passes allocate many small, short-lived
//! sets and vectors, which it serves faster than the system allocator. Only with the `jemalloc`
//! feature: a program that embeds the crate and brings its own allocator leaves it off.

#[global_allocator]
static GLOBAL: tikv_jemallocator::Jemalloc = tikv_jemallocator::Jemalloc;
