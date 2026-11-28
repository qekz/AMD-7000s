//! Which dynamic descriptor slots are taken, one bit each, and the search for
//! a run of free ones ([`crate::descriptor::host::HostHeap::dynamic`]).
//!
//! The slots were a `Vec<bool>` searched one slot at a time, under the lock
//! every recording thread takes for each table it makes afresh. Once the
//! world had taken most of the ~1,000,000 slots, the free ones lay in pieces
//! and a search walked most of the ring before it found a run or was
//! refused: 163 to 319 ms a frame of searching in the frames that refused
//! 415 to 842 tables (run diag-profile of 2026-11-26, Ryzen 7 9800X3D), all
//! of it under that one lock, so the eight recording threads stood in line
//! and the title waited at its present for them: the picture stood still for
//! frames and the title's temporal filter smeared what came after.
//!
//! Here 64 slots are one word: a word with every slot taken is passed over in
//! one compare, and the free and taken stretches inside a word are measured
//! with `trailing_zeros`. The answer is the same as the old search's: the
//! first run of `n` free slots inside the range, from its low end
//! ([`SlotRing::find_run_linear`] is that search, kept for the tests and for
//! `VICTORY_SLOT_SCAN=linear`).

/// `len` slots, a set bit for a taken one. Bits past `len` in the last word
/// stay clear and are never looked at (every search is bounded by `len`).
pub(crate) struct SlotRing {
    words: Vec<u64>,
    len: usize,
}

impl SlotRing {
    /// `len` slots, all free.
    pub(crate) fn new(len: usize) -> Self {
        Self { words: vec![0; len.div_ceil(64)], len }
    }

    /// Whether slot `at` is taken; `None` past the end.
    pub(crate) fn get(&self, at: usize) -> Option<bool> {
        (at < self.len).then(|| self.words[at / 64] >> (at % 64) & 1 != 0)
    }

    /// The bits of word `w` that lie inside `lo..hi`.
    fn inside(w: usize, lo: usize, hi: usize) -> u64 {
        let first = w * 64;
        let from = lo.saturating_sub(first).min(64);
        let to = hi.saturating_sub(first).min(64);
        if from >= to {
            return 0;
        }
        let high = if to == 64 { u64::MAX } else { (1u64 << to) - 1 };
        high & !((1u64 << from) - 1)
    }

    /// The first slot of the first run of `n` free slots lying wholly inside
    /// `lo..hi` (clamped to the ring), searched from `lo` up.
    pub(crate) fn find_run(&self, lo: usize, hi: usize, n: usize) -> Option<usize> {
        let hi = hi.min(self.len);
        if n == 0 || lo >= hi || hi - lo < n {
            return None;
        }
        let mut run = 0usize;
        let mut start = 0usize;
        for w in lo / 64..=(hi - 1) / 64 {
            let mask = Self::inside(w, lo, hi);
            // Taken, as far as this search goes: what the ring holds taken,
            // and whatever lies outside the range.
            let taken = self.words[w] | !mask;
            if taken == u64::MAX {
                run = 0;
                continue;
            }
            if taken == 0 {
                if run == 0 {
                    start = w * 64;
                }
                run += 64;
                if run >= n {
                    return Some(start);
                }
                continue;
            }
            let mut bit = 0u32;
            while bit < 64 {
                let rest = taken >> bit;
                if rest & 1 != 0 {
                    // A stretch of taken slots: the run ends.
                    run = 0;
                    bit += (!rest).trailing_zeros().min(64 - bit);
                    continue;
                }
                let free = rest.trailing_zeros().min(64 - bit);
                if run == 0 {
                    start = w * 64 + bit as usize;
                }
                run += free as usize;
                if run >= n {
                    return Some(start);
                }
                bit += free;
            }
        }
        None
    }

    /// [`SlotRing::find_run`] one slot at a time, as the search was.
    pub(crate) fn find_run_linear(&self, lo: usize, hi: usize, n: usize) -> Option<usize> {
        let hi = hi.min(self.len);
        if n == 0 {
            return None;
        }
        let mut run = 0;
        for at in lo..hi {
            run = if self.get(at) == Some(true) { 0 } else { run + 1 };
            if run == n {
                return Some(at + 1 - n);
            }
        }
        None
    }

    /// Marks `first..first + n` taken.
    pub(crate) fn take(&mut self, first: usize, n: usize) {
        self.set(first, (first + n).min(self.len), true);
    }

    /// Marks `first..end` free; how many of them were taken.
    pub(crate) fn give(&mut self, first: usize, end: usize) -> usize {
        let end = end.min(self.len);
        if first >= end {
            return 0;
        }
        let mut given = 0;
        for w in first / 64..=(end - 1) / 64 {
            given += (self.words[w] & Self::inside(w, first, end)).count_ones() as usize;
        }
        self.set(first, end, false);
        given
    }

    fn set(&mut self, first: usize, end: usize, taken: bool) {
        if first >= end {
            return;
        }
        for w in first / 64..=(end - 1) / 64 {
            let mask = Self::inside(w, first, end);
            if taken {
                self.words[w] |= mask;
            } else {
                self.words[w] &= !mask;
            }
        }
    }
}

/// `VICTORY_SLOT_SCAN=linear`: the search goes one slot at a time, as before
/// (the same answers, slower). Unset or anything else: by words.
pub(crate) fn linear() -> bool {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    *ON.get_or_init(|| std::env::var("VICTORY_SLOT_SCAN").is_ok_and(|v| v.trim() == "linear"))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A small generator of our own (no dependency): xorshift64*.
    struct Rng(u64);
    impl Rng {
        fn next(&mut self) -> u64 {
            self.0 ^= self.0 >> 12;
            self.0 ^= self.0 << 25;
            self.0 ^= self.0 >> 27;
            self.0.wrapping_mul(0x2545_f491_4f6c_dd1d)
        }
        fn below(&mut self, n: usize) -> usize {
            (self.next() % n.max(1) as u64) as usize
        }
    }

    #[test]
    fn both_searches_agree_on_random_rings() {
        let mut rng = Rng(0x9e37_79b9_7f4a_7c15);
        for round in 0..3000 {
            let len = 1 + rng.below(700);
            let mut ring = SlotRing::new(len);
            // Taken stretches of random lengths, sparse to dense.
            let density = rng.below(10);
            let mut at = 0;
            while at < len {
                let stretch = 1 + rng.below(90);
                if rng.below(10) < density {
                    ring.take(at, stretch);
                }
                at += stretch;
            }
            for _ in 0..20 {
                let lo = rng.below(len + 5);
                let hi = rng.below(len + 70);
                let n = rng.below(150);
                assert_eq!(
                    ring.find_run(lo, hi, n),
                    ring.find_run_linear(lo, hi, n),
                    "round {round}: len {len}, lo {lo}, hi {hi}, n {n}"
                );
            }
        }
    }

    #[test]
    fn take_and_give_count_and_clear_what_they_touch() {
        let mut ring = SlotRing::new(200);
        ring.take(60, 10);
        ring.take(127, 3);
        assert_eq!((ring.get(59), ring.get(60), ring.get(69), ring.get(70)), (Some(false), Some(true), Some(true), Some(false)));
        assert_eq!((ring.get(126), ring.get(127), ring.get(129), ring.get(130)), (Some(false), Some(true), Some(true), Some(false)));
        assert_eq!(ring.get(200), None);
        // Given back twice: the second time nothing was taken.
        assert_eq!(ring.give(55, 135), 13);
        assert_eq!(ring.give(55, 135), 0);
        assert_eq!(ring.find_run(0, 200, 200), Some(0));
        // Past the end: clamped.
        ring.take(190, 50);
        assert_eq!(ring.give(0, 1000), 10);
    }

    #[test]
    fn runs_stay_inside_the_range_and_the_ring() {
        let mut ring = SlotRing::new(130);
        assert_eq!(ring.find_run(0, 130, 130), Some(0));
        assert_eq!(ring.find_run(0, 130, 131), None);
        assert_eq!(ring.find_run(10, 20, 10), Some(10));
        assert_eq!(ring.find_run(10, 20, 11), None);
        assert_eq!(ring.find_run(120, 500, 10), Some(120));
        assert_eq!(ring.find_run(120, 500, 11), None);
        ring.take(64, 1);
        assert_eq!(ring.find_run(0, 130, 65), Some(65));
        assert_eq!(ring.find_run(0, 130, 66), None);
        assert_eq!(ring.find_run(0, 130, 64), Some(0));
    }
}
