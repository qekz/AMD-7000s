# AMD-7000s

A fork of [VIctory](https://github.com/Marvisak/VIctory), a compatibility layer
that runs an Xbox Series title natively on Windows from files the user supplies,
by way of [avatarmanz/VIctory-7900XTX](https://github.com/avatarmanz/VIctory-7900XTX).
It is tuned for an **AMD Ryzen 7 9800X3D + Radeon RX 7900 XTX with 32 GB of RAM**,
and the goal here is a **steady frame rate with as few hitches as possible**
rather than the highest average.

**This repository contains no game files, code or assets.** You need your own
copy of the game. It is not affiliated with or endorsed by the game's developer
or publisher.

## Where it stands (2026-11-28)

Measured on one PC: Ryzen 7 9800X3D (8 cores, 16 threads), Radeon RX 7900 XTX
24 GB, 32 GB RAM, Windows 11 Pro, Series X profile, 2560×1440 borderless window,
ray tracing off, hand-played sessions of 15-25 minutes mostly outdoors. Frame
times are medians of the frame line (one a second); the hitch figures come from
every presented frame (`frame pacing` line in the log).

Median frame time by scene load (draws per frame):

| Draws per frame | Upstream base (4K output) | After merging upstream main | **This fork (1080p drawn, 1440p output)** |
|---|---|---|---|
| under 5,000 | 33.3 ms (30 fps cap) | 33.3 ms | **33.3 ms** |
| 5,000-7,500 | 41.9 ms | 46.5 ms | **34.9 ms** |
| 7,500-10,000 | 44.5 ms | 58.6 ms | **39.4 ms** |
| over 10,000 | 47.9 ms | 63.3 ms | **~35 ms** |

Hitches, from every presented frame:

| | Before the RAM and streaming work | **Now** |
|---|---|---|
| Frames over 250 ms | about 1 a minute | **about 0.4 a minute** |
| 0.1 % low | 190 ms | **147 ms** |
| 1 % low | 89 ms | **87 ms** |
| Frames over 100 ms | 0.64 % | **0.53 %** |

What is still open:

- **RAM.** The title and the layer commit 40-44 GB; on a 32 GB PC Windows pages
  all the time (4,000-14,000 pages a second read back from disk), and the
  remaining long frames line up with that paging. 64 GB of RAM is the reliable
  fix for now; the layer's own share is being cut down (see below).
- **Busy outdoor scenes.** About a fifth of the frames outdoors take over 50 ms.
- **A rare crash in the title's own code** (`title+0x4e9b54a`): its frame
  allocator follows a list node whose pointer has a corrupted high dword, about
  once in four sessions. The node lay in the title's 32-bit graphics heap that
  renderer patch 1 hands to the card in place; the cause is not found yet. The
  launcher recognises this crash and turns nothing off because of it.
- Ray tracing works but costs a lot; it stays off by default.

## What is different here

On top of avatarmanz/VIctory-7900XTX and upstream main (renderer patches 1, 2,
5, 6 and 7, the pop-in fix, FSR 4.1.2, the RX 9070 XT/HUD work):

**CPU: translating the title's command lists**
- All logical processors translate list calls (`VICTORY_THIN_THREADS`, 16 on a
  9800X3D instead of 8).
- Locks read far more often than written use per-thread reader words
  (`brlock.rs`) for the view table and the buffer copies, not one shared count.
- Descriptor slots are a tagged word with a lock bit, not a mutex each.
- Descriptor copies into a table are gathered into one `CopyDescriptors` call per
  table (`VICTORY_COPY_BATCH=0` turns it off).
- A texture's host copy is asked for once per list, not up to three times per
  draw; textures that cannot have a depth twin skip the lookup; the host-written
  set, the indirect-range map and the texture upload claim no longer write shared
  cache lines on every draw (`VICTORY_REMEMBER_COPIES=0` turns the per-thread copy
  memo off).
- The submitting thread reuses its work lists between submissions
  (`VICTORY_BATCH_KEEP`, from Op-lite / trustno1).
- mimalloc is the allocator of release builds, built with fat LTO (from Op-lite).

**RAM**
- **Descriptor views of placed memory are normalised** before they are stored:
  the padding words of the resource description, the view's union words its
  dimension does not use, and the words past the address no longer make a new
  view each time (`VICTORY_PLACED_PLAIN=0` turns it off). Before, the title's
  stack garbage in those words filled the view table with 9.9 million entries,
  5.3 GB that were never given back; now it stays near 8,000.
- A cap on table entries of views without a resource (`VICTORY_OWNERLESS_VIEWS`,
  the launcher sets 1,048,576), a safety net if the table grows again.
- Windows of title memory outside buffers are opened in place where the memory
  allows it (`VICTORY_INPLACE=1`), and loose window copies are capped at 1.5 GB
  when RAM runs low (`VICTORY_WINDOW_BUDGET_MB`).
- New upload, shared and unordered-access buffers are not waited for
  (`VICTORY_BUFFER_NO_WAIT`, from eikkapine/victory-amd): 154,000 waits (102 s in
  20 minutes, the longest 0.5 s) down to about 1,000.

**Streaming hitches**
- The title's batch page-mapping copies are kept in our books and mapped only
  when touched (`VICTORY_SOFT_VIEWS=copies`, from Op-lite by way of
  LibsMQG/hle-d3d12-amd): about 15,000 map and unmap calls spared every 5 s.
- Guarded blocks are given back in runs, one `VirtualProtect` per run
  (`VICTORY_UNGUARD_RUNS`, from VIctory-RDNA by way of LibsMQG/hle-d3d12-amd).
- Big title buffers above 4 GiB in one stretch of a section are used in place
  (`VICTORY_PORT_BUFFERS=1`), heap records are compared in place with AVX2
  (`VICTORY_SYNC_IN_PLACE=1`).
- Two frame waits that wake together take two ticks, not one (from
  JordanFableFur by way of LibsMQG/hle-d3d12-amd).

**Picture and settings**
- Full texture resolution: upstream's 1024-pixel cap for 16 GB cards is lifted
  on a 24 GB card (`VICTORY_TEXTURE_MAX=0`).
- The launcher draws at 1920×1080 and outputs 2560×1440 by default
  (`VICTORY_OUTPUT`, `VICTORY_RENDER_SCALE=0.75`): before, the title drew at
  2560×1440, upscaled to 4K and the window scaled it back down.
- The upstream flicker fix for indirect draws (`VICTORY_PORT_CONSTANTS_ORDER`)
  is off in the launcher: on, it took this PC from 24 to 14 fps (`-Flackerfix`
  turns it on).

**Diagnostics**
- Every presented frame is timed; every 5 s the log has the longest frame, the
  frames over 50 and 100 ms, and the 1 % and 0.1 % lows since the start, with the
  size of the view table.
- The F3 panel can no longer take the game down: if it fails it hides itself.

## How to run it

You need Windows 10/11 x64, a CPU with AVX2, a Direct3D 12 GPU with shader model
6.6 and mesh shaders, Rust (the toolchain is pinned), the MSVC build tools, and
your own dump of the title.

```powershell
git clone https://github.com/qekz/AMD-7000s
cd AMD-7000s
copy victory.example.toml victory.toml      # then set your paths, outside this folder
cargo build --locked --release -p victory
```

In `victory.toml`, `game_dir` is the folder of your copy of the game
(the one with its `.exe`); the cache, data and log folders can be anywhere
with room (the shader and pipeline caches grow to tens of GB).

Before the first run, and after every new build or graphics driver:

```powershell
scripts\prepare.ps1      # every shader translated (minutes), every known pipeline built (up to an hour the first time)
```

It translates with the same switches the launcher plays with (renderer patch 5
changes the translation), so run it rather than `victory shaders` alone. It can
be stopped and goes on where it was.

Then play: double-click `Play-AMD-7000s.cmd`, or

```powershell
scripts\play-tuned.ps1
```

The launcher fits itself to the PC: one list translator per logical processor,
full textures only with 20 GB of VRAM or more (smaller cards keep upstream's
1024-pixel cap), in-place memory sized by the RAM. Its messages follow the
system language (German or English); the notes inside the script are in German.
Its options:

| Option | What it does |
|---|---|
| `-Resolution 1080-1440` | Default: drawn at 1920×1080, output 2560×1440 |
| `-Resolution 1440` | Drawn and output at 2560×1440 |
| `-Resolution 4k` | 4K output drawn at 2560×1440, as the Series X does |
| `-Fps 20` | Every frame held at 50 ms (the title's audio stuttered in the intro with it) |
| `-ListThreads <n>` | Threads that translate list calls (default: logical processors) |
| `-RayTracing` | The title's ray-traced indirect light |
| `-FlickerFix` | The upstream indirect-draw flicker fix (much slower here) |
| `-Conservative` | Without the relaxed waits (`LATE_WAIT_LISTS`, `FILL_TITLE`) if the picture or the game misbehaves |
| `-Console series-s` | The Series S profile |
| `-Fsr4K quality\|balanced\|performance` | AMD FSR 4.1.2 to 4K (needs `amd_fidelityfx_upscaler_dx12.dll`) |
| `-Measured` | A build you keep as `target\release\victory-gemessen.exe` (also taken after a crash of the new switches, if it exists) |
| `-More @{VICTORY_PANEL='1'}` | Any other switch |

If a start with the newest switches crashes, the launcher drops them one at a
time on the next starts (it writes a marker file next to the build and says
which). A marker `target\release\profil-naechster-start.txt` makes the next
start record a CPU profile (`scripts\profile-report.ps1` reads it), and
`target\release\diag-naechster-start.txt` makes it use the diagnostics build
once (a memory breakdown every 5 s; build it with
`cargo build --locked --profile diag -p victory --features diagnostics`).
`scripts\frame-stats.ps1` summarises the newest log. Logs go to
`<cache_dir>\..\logs`, the last ten are kept, each with a `.mem.txt` of the
memory every 10 s.

What changed when: [CHANGELOG.md](CHANGELOG.md).

On a 32 GB PC, a fixed page file on a second drive helps
(`scripts\set-pagefile.ps1`, as administrator).

Commands, debugging switches and upstream's own descriptions:
[docs/README-avatarmanz.md](docs/README-avatarmanz.md) and
[docs/README-fxceless.md](docs/README-fxceless.md). Every `VICTORY_...` switch
is described in a comment where it is read.

## Credits

This is a tree of other people's work with more on top. The history is kept,
and what was taken from elsewhere names its source in the code.

- **[VIctory](https://github.com/Marvisak/VIctory)** by Marvisak and its
  contributors: the loader, the runtime services, the Direct3D 12 back end and
  the shader recompiler.
- **[avatarmanz/VIctory-7900XTX](https://github.com/avatarmanz/VIctory-7900XTX)**:
  the fork this one is built on, with its renderer patches, and everyone it
  credits in [docs/README-avatarmanz.md](docs/README-avatarmanz.md)
  (fxceless, DexNom, Belobug, ZJOU, myokex, Geckomacabre, cxy0072019-sketch, ...).
- **[LibsMQG/hle-d3d12-amd](https://github.com/LibsMQG/hle-d3d12-amd)**:
  soft views, guard runs, in-place buffers above 4 GiB, the frame-wait fix,
  the AVX2 take and the pending flag, and their measurements.
- **[Op-lite/OP-lite](https://github.com/Op-lite/OP-lite)** and the work of
  trustno1 it carries: the view-padding fix idea, the ownerless-view cap, batch
  reuse, mimalloc with fat LTO.
- **[eikkapine/victory-amd](https://github.com/eikkapine/victory-amd)**: not
  waiting for new buffers' residency.
- **LibsMQG/hle-d3d12-7900xtx**: pool discard, the prelude pool and the
  write-combined skip (by way of Op-lite, fxceless and PastiiJay/klbf-lab).
- **[mimalloc](https://github.com/microsoft/mimalloc)** (MIT).
- This fork's changes were made with [Claude Code](https://claude.com/claude-code).

## License

GPL-3.0-or-later, as VIctory. See [LICENSE](LICENSE); the one file that is not
covered is named in [docs/asset-policy.md](docs/asset-policy.md).
