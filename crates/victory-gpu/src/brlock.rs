//! A lock read far more often than written, by many threads at once: each
//! reader counts itself in a word of its own (one of [`SLOTS`], on a cache
//! line of its own), so readers do not take the same line from each other
//! the way a shared reader count does. A writer shuts the door, waits until
//! every word is 0 and has the value alone.
//!
//! For the view table ([`crate::descriptor`]): in run 2026-11-27 15:12
//! (profile 150-330 s) the eight translating threads spent 5.6 % of their
//! time in `view_at` and met each other in `RwLock::read_contended`.
//!
//! Not reentrant: a thread that holds a read guard and asks for another
//! while a writer waits stands still for good, as with `std::sync::RwLock`.
use std::cell::UnsafeCell;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicUsize, Ordering};

/// Reader words; threads share them round-robin beyond that.
const SLOTS: usize = 64;

#[repr(align(128))]
struct Padded<T>(T);

pub(crate) struct BrLock<T> {
    door: Padded<AtomicBool>,
    readers: [Padded<AtomicU32>; SLOTS],
    writers: std::sync::Mutex<()>,
    value: UnsafeCell<T>,
}

// SAFETY: readers share `&T` (T: Sync), a writer has it alone (T: Send).
unsafe impl<T: Send + Sync> Sync for BrLock<T> {}
// SAFETY: as any owner of a `T`.
unsafe impl<T: Send> Send for BrLock<T> {}

fn slot() -> usize {
    static NEXT: AtomicUsize = AtomicUsize::new(0);
    thread_local! {
        static SLOT: usize = NEXT.fetch_add(1, Ordering::Relaxed) % SLOTS;
    }
    SLOT.with(|s| *s)
}

impl<T> BrLock<T> {
    pub(crate) const fn new(value: T) -> Self {
        BrLock {
            door: Padded(AtomicBool::new(false)),
            readers: [const { Padded(AtomicU32::new(0)) }; SLOTS],
            writers: std::sync::Mutex::new(()),
            value: UnsafeCell::new(value),
        }
    }

    pub(crate) fn read(&self) -> ReadGuard<'_, T> {
        let slot = slot();
        let word = &self.readers[slot].0;
        let mut spins = 0u32;
        loop {
            word.fetch_add(1, Ordering::SeqCst);
            if !self.door.0.load(Ordering::SeqCst) {
                return ReadGuard { lock: self, slot };
            }
            // A writer is in or on its way: out again until it is done.
            word.fetch_sub(1, Ordering::Release);
            while self.door.0.load(Ordering::Acquire) {
                spins += 1;
                if spins < 64 {
                    std::hint::spin_loop();
                } else {
                    std::thread::yield_now();
                }
            }
        }
    }

    pub(crate) fn write(&self) -> WriteGuard<'_, T> {
        let writers = self.writers.lock().unwrap_or_else(|e| e.into_inner());
        self.door.0.store(true, Ordering::SeqCst);
        for reader in &self.readers {
            let mut spins = 0u32;
            while reader.0.load(Ordering::SeqCst) != 0 {
                spins += 1;
                if spins < 64 {
                    std::hint::spin_loop();
                } else {
                    std::thread::yield_now();
                }
            }
        }
        WriteGuard { lock: self, _writers: writers }
    }
}

pub(crate) struct ReadGuard<'a, T> {
    lock: &'a BrLock<T>,
    slot: usize,
}

impl<T> std::ops::Deref for ReadGuard<'_, T> {
    type Target = T;
    fn deref(&self) -> &T {
        // SAFETY: counted in, with the door open: no writer has it.
        unsafe { &*self.lock.value.get() }
    }
}

impl<T> Drop for ReadGuard<'_, T> {
    fn drop(&mut self) {
        self.lock.readers[self.slot].0.fetch_sub(1, Ordering::Release);
    }
}

pub(crate) struct WriteGuard<'a, T> {
    lock: &'a BrLock<T>,
    _writers: std::sync::MutexGuard<'a, ()>,
}

impl<T> std::ops::Deref for WriteGuard<'_, T> {
    type Target = T;
    fn deref(&self) -> &T {
        // SAFETY: the door is shut and every reader out.
        unsafe { &*self.lock.value.get() }
    }
}

impl<T> std::ops::DerefMut for WriteGuard<'_, T> {
    fn deref_mut(&mut self) -> &mut T {
        // SAFETY: the door is shut and every reader out.
        unsafe { &mut *self.lock.value.get() }
    }
}

impl<T> Drop for WriteGuard<'_, T> {
    fn drop(&mut self) {
        // (Before the writers' mutex goes, with the fields after this.)
        self.lock.door.0.store(false, Ordering::Release);
    }
}

#[cfg(test)]
mod tests {
    use super::BrLock;

    /// Writers keep two halves equal; readers on many threads never see
    /// them differ, and every write is there at the end.
    #[test]
    fn readers_never_see_half_a_write() {
        static LOCK: BrLock<(u64, u64)> = BrLock::new((0, 0));
        const WRITES: u64 = 20_000;
        std::thread::scope(|s| {
            for _ in 0..12 {
                s.spawn(|| {
                    for _ in 0..200_000 {
                        let g = LOCK.read();
                        assert_eq!(g.0, g.1, "half a write seen");
                    }
                });
            }
            for _ in 0..2 {
                s.spawn(|| {
                    for _ in 0..WRITES {
                        let mut g = LOCK.write();
                        g.0 += 1;
                        std::hint::spin_loop();
                        g.1 += 1;
                    }
                });
            }
        });
        let g = LOCK.read();
        assert_eq!(*g, (2 * WRITES, 2 * WRITES));
    }
}

#[cfg(test)]
mod bench {
    use super::BrLock;

    /// Reads per second on 8 threads, against `std::sync::RwLock`, with a
    /// write now and then (`cargo test --release -p victory-gpu --lib
    /// brlock::bench -- --ignored --nocapture`).
    #[test]
    #[ignore]
    fn against_the_standard_lock() {
        static OURS: BrLock<[u64; 8]> = BrLock::new([1; 8]);
        static STD: std::sync::RwLock<[u64; 8]> = std::sync::RwLock::new([1; 8]);
        const READS: u64 = 2_000_000;
        let time = |read: &(dyn Fn() -> u64 + Sync), write: &(dyn Fn() + Sync)| {
            let started = std::time::Instant::now();
            std::thread::scope(|s| {
                for _ in 0..8 {
                    s.spawn(|| {
                        let mut sum = 0;
                        for _ in 0..READS {
                            sum += read();
                        }
                        std::hint::black_box(sum);
                    });
                }
                s.spawn(|| {
                    for _ in 0..200 {
                        write();
                        std::thread::sleep(std::time::Duration::from_micros(500));
                    }
                });
            });
            started.elapsed()
        };
        let ours = time(&|| OURS.read()[3], &|| OURS.write()[3] += 1);
        let std = time(&|| STD.read().unwrap()[3], &|| STD.write().unwrap()[3] += 1);
        println!("8 x {READS} reads: brlock {ours:?}, std RwLock {std:?}");
    }
}
