# Changelog

Measured on a Ryzen 7 9800X3D, Radeon RX 7900 XTX 24 GB, 32 GB RAM, Series X
profile, ray tracing off, hand-played sessions (frame times: medians of the
frame line; hitches: every presented frame).

## 2026-11-28

- From **LibsMQG/hle-d3d12-amd**: soft views of the title's page-mapping copies
  (`VICTORY_SOFT_VIEWS=copies`), guard runs (`VICTORY_UNGUARD_RUNS`), in-place
  title buffers above 4 GiB (`VICTORY_PORT_BUFFERS=1`), the frame-wait tick claim,
  the AVX2 take and pending flag, no ask-ahead while the submission's asking
  stands, the slots of a list given back at once. Heap records compared in place
  (`VICTORY_SYNC_IN_PLACE=1`) on in the launcher.
- From **Op-lite**: unordered-access views normalised as shader-resource views
  are, a cap on ownerless view entries (`VICTORY_OWNERLESS_VIEWS`), the submitting
  thread's work lists reused (`VICTORY_BATCH_KEEP`), mimalloc as the allocator,
  fat LTO.
- `VICTORY_HOST_EARLY` made opt-in: made before the title ran, `D3D12CreateDevice`
  hung here.
- Result (16 minutes, no crash): frames over 250 ms from about 1 a minute to
  about 0.4, the 0.1 % low from 190 to 147 ms.
- Launcher fits itself to the PC (VRAM, RAM), English messages outside German
  Windows, English option names; `scripts\prepare.ps1`, `Play-AMD-7000s.cmd`.

## 2026-11-27, evening

- **Placed descriptor views normalised** (`VICTORY_PLACED_PLAIN`): the title's
  stack garbage in padding and unused words had filled the view table with
  9.9 million entries (5.3 GB) after 25 minutes; now about 8,000. Outdoors, frames
  over 100 ms fell from 4.65 % to 0.71 %.
- Windows of private title memory opened in place (`VICTORY_INPLACE=1`); loose
  window copies capped at 1.5 GB when RAM is low (`VICTORY_WINDOW_BUDGET_MB`).
- Every presented frame timed: the `frame pacing` line with the 1 % and 0.1 %
  lows; the size of the view table.
- The F3 panel can no longer end the run (a CPU counter going back made it panic
  on the submitting thread).
- Launcher: drawn at 1080p, output 1440p (`VICTORY_OUTPUT`, `VICTORY_RENDER_SCALE`);
  the known rare crash in the title's code is recognised and turns nothing off.

## 2026-11-27, afternoon

- Upstream avatarmanz/VIctory-7900XTX main merged (renderer patch 7, pop-in fix,
  FSR 4.1.2, RX 9070 XT/HUD); its flicker fix (`VICTORY_PORT_CONSTANTS_ORDER`) off
  in the launcher (24 -> 14 fps here); its 1024-pixel texture cap lifted on 24 GB.
- List translation on all logical processors (`VICTORY_THIN_THREADS`).
- Per-thread reader locks for the view table and buffer copies; lock-bit
  descriptor slots; gathered descriptor copies (`VICTORY_COPY_BATCH`); a texture's
  host copy asked for once per list (`VICTORY_REMEMBER_COPIES`).
- New buffers not waited for (`VICTORY_BUFFER_NO_WAIT`, from eikkapine/victory-amd):
  154,000 waits in 20 minutes down to about 1,000.
- Heavy scenes (over 10,000 draws): 78 -> 63 -> ~35 ms over the day.

## 2026-11-27, morning

- Pool discard, the prelude pool and the write-combined skip
  (`VICTORY_POOL_DISCARD`, `VICTORY_PRELUDE_POOL`, `VICTORY_SKIP_WC_BACK`): frames
  over 80 ms in 5-second windows from 5 to 0, copy-back 11.7 -> 5.1 ms.
