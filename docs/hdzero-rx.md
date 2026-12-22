# HDZero receive on the Goggles 3

Design note. **Nothing here is built, and nothing has been run on hardware.** The numbers are
either read from the two code bases named below or measured by their authors; each is attributed
where it appears. This note exists to fix the plan and the order of work, not to claim a result.

## Goal

Receive HDZero's 5.8 GHz video on the goggles' own radio and show it on the video plane, the way
[`mods/analog`](../mods/analog) shows analog video: no receiver module, no phone, no cable.

Non-goals: transmitting anything (the radio hook has no transmit command and must keep none);
replacing DJI's O4 link (leaving HDZero restores the stock radio, as leaving analog does today);
matching HDZero's own latency (see [Gates](#gates)).

## Why not the Wi-Fi module

The obvious-looking route — run [fpvDROID](https://github.com/Auburn/fpvDROID)'s decoder on the
goggles and let its Wi-Fi chip do the receiving — does not exist:

- fpvDROID receives with an **RTL8812BU** USB adapter driven as an SDR by
  [wifi-sdr](https://github.com/snokvist/wifi-sdr)/[devourer](https://github.com/OpenIPC/devourer).
  That works because Realtek's chip lets firmware deliver raw samples.
- The goggles' Wi-Fi is a **Spreadtrum `sprdwl`** part behind DJI's `dji_network` (see
  [`mods/network`](../mods/network)), with no raw-sample path and no such work to borrow.
- The goggles' USB-C is a **USB 2.0 (480 Mbps) device port and a power sink**: the Goggles 3
  manual gives the port as "USB 2.0 (480 Mbps)", maximum *input* power 9 V / 3 A, and it
  enumerates as a gadget (RNDIS, mass storage, DUML, ADB, tinkerglass's modes). The 5 Gbps link
  is internal — the SoC's xHCI hosts the Sparrow2 die (`2ca3:1020`, USB 3.0 5000 Mbps), not the
  connector. fpvDROID's README says video needs USB 3: 40 MS/s is ~160 MB/s, 20 MS/s ~80 MB/s,
  against roughly 35–40 MB/s practical on USB 2.0. The "OTG cable" DJI mentions is the one that
  lets a *phone* be the host.

So an RTL8812BU cannot be attached to the goggles. The samples therefore have to come from the
radio the goggles already have — unless the decoder and the dongle live on a separate host (a
phone, a PC, or a small Linux box with USB 3) and the goggles only display the picture, through
tinkerglass's PC Display over USB 2.0 (fine for compressed video) or Screen Cast over Wi-Fi. That
is the "goggles as a monitor" shape: no radio hook and no bandwidth-mode question, at the price of
a box on the ground and decode + re-encode latency.

## The radio path we would use

`mods/analog` already proves the architecture end to end:

```
VTX ))) Sparrow2 RXDFE ── Cortex-M7 hook ──USB bulk──► A55 (DSP) ──► video plane
```

- `mods/analog/view/load.c` restarts the O4 radio (Sparrow2) the way DJI's service does and adds
  [`hook/hook.c`](../mods/analog/hook/hook.c) to free RAM of its application core.
- The hook only receives, streams samples over a USB bulk channel the firmware leaves unused, and
  is replaced by DJI's firmware on every way out of analog
  ([safety.md](safety.md), invariant I12).
- `mods/analog/view/radio.c` is the host side: tune, start a stream, hand frames to the decoder.
- `mods/analog/view/fm_cvbs_demod.c` is the demodulator — the piece HDZero would replace.

The radio is not an analog receiver with an exposed demodulator; it is a four-receiver front end
that dumps IQ. OpenDJI describes the same part as an internal SDR with `15.36 / 30.72 / 61.44 MSPS`
IQ from `RXDFE2/3`, and a third project, [AnalG3N](https://codeberg.org/yi5/AnalG3N), reaches it
the same way for analog.

## What HDZero needs

From kepyur's decoder, which is the only open implementation of HDZero's PHY
([`native/dsp/hdz`](https://github.com/Auburn/fpvDROID/tree/main/native/dsp/hdz)):

| | |
|---|---|
| OFDM | 1024-point FFT, 889 carriers, cyclic prefix 32 — [`tables.h`](https://github.com/Auburn/fpvDROID/blob/main/native/dsp/hdz/tables.h) |
| Symbol rate | 27 MS/s wide band, 17 MS/s narrow (540p60) — [`band.h`](https://github.com/Auburn/fpvDROID/blob/main/native/dsp/hdz/band.h) |
| Occupied bandwidth | 889 carriers at 27 MS/s ≈ **23.4 MHz**, which is why its input is 40 MS/s |
| Input | int16 I/Q at 40 MS/s, resampled to the band rate |
| Video | 960×720p60, 720×536 (540p60/90), 1440×1080p30 — a custom intra-only DCT, **not** H.264, so the goggles' hardware decoder does not help |
| OSD | carried in the data link, drawn over the picture |

## What the radio gives

| | |
|---|---|
| Modes | only two: `bw=4` (10 MHz) and `bw=5` (20 MHz); `bw=3` halted L1C, the rest unknown (`hook.c`, `pk_start`) |
| Sampling | a sample is one 8-byte record — 8-bit I/Q of four antennas; `bw=5` puts one at every second ring word, so **30.72 MS/s** at 244 MB/s of ring (measured) |
| Today's streams | `RADIO_RATE` after the hook's `[1 1]` decimation of `bw=5`, one byte a sample |
| Format | phase, 4+4-bit IQ, two-antenna phase pairs, or four-antenna 8-bit IQ (`IQP_FMT_*` in [`view/iq_pack.h`](../mods/analog/view/iq_pack.h)) |
| Depth | 8 bits per component in the four-antenna format (about the 16-bit samples `>> 4`) |
| Tuning | 5470.5–5969.5 MHz after `load.c`'s band-4 expansion |
| USB | bulk interface 10; the analog path runs at ~15 MB/s, and four-antenna 8-bit bursts reached ~123 MB/s in the IQ-capture work on this same hook |

Two consequences:

1. **Tuning covers Raceband, not all of Lowband.** R1–R8, E1, F1, F2, F4 are inside the radio's
   range; Lowband L1–L3 (5362/5399/5436 MHz) are below it, and L4 (5473 MHz) sits at the edge.
2. **The signal is wider than the radio's widest mode.** 23.4 MHz of signal through a 20 MHz mode:
   the sampling rate (30.72 MS/s) is enough, the channel filter's skirts are the open question.

### One tune, four chains

The four antennas are four receive chains (`RXDFE0..3`), but not four receivers: they run in
lockstep on one receive cycle and feed **two dump lanes** (word 0 = `ANT2`, word 1 = `ANT3`), which
is what OpenDJI calls 2×2 MIMO; the `ant_mask` picks which chain drives which lane. `g_link_ctx`
holds one `bw_cfg` and one pair of scan slots, `CMD_TUNE_5G` tunes the radio, and the per-antenna
registers are gain and phase. **There is no per-chain synthesizer**, so two antennas cannot sit on
two frequencies and cover the band between them — and even with one, a retune costs the RFIC about
35 ms (two frames at 60 fps), so windows cannot be stitched in time either
([OpenDJI, RXDFE and IQ streaming](https://github.com/LAP87/OpenDJI/blob/main/findings/sdr/rxdfe-and-iq-streaming.md)).

### The one wider window: `bw_code` 6

L1C has a bandwidth table beyond the two codes the analog mod uses: 15.36 MS/s (`bw=4`),
30.72 (`bw=5`), **61.44 (`bw=6`, 40 MHz)**, 122.88 (`bw=7`). `bw=6` is exactly the window 23.4 MHz
needs. It is also untested and guarded: `CMD_SET_BW` accepts only `{4, 5}`, `bw=3` already cost a
USB timeout and a radio reset on a G3, and the hook hard-codes `tap=1` (the decimated stream) — the
raw-ADC tap that gives 61.44 MS/s at `bw=5` is not exposed. Two consequences if it were tried: no
decimation filter, so everything out of band folds in and has to be filtered in software; and
61.44 MS/s at 8 bits is 122.88 MB/s, the rate the four-antenna bursts reach only in half-second
pieces.

## Gates

Ordered by cost. Each has a pass condition; a failure ends the project at that gate.

### Gate 1 — RF and depth (one afternoon, needs a VTX)

Capture ~1 s of a real HDZero VTX on R1 at `bw=5`, one antenna, 8-bit, and decode it offline.

Pass: kepyur's front end locks (`band_shown`/`acquire`) and decodes frames with an EVM good enough
for the VTX's modulation. Fail: the 20 MHz path cuts the band edges, or 8-bit quantization costs
more than the coding gain can pay back.

This is the gate that decides the project, and it needs no new firmware beyond the capture format.

**Try the narrow band first.** 540p60 puts 889 carriers at 17 MS/s — 14.8 MHz, which fits the
20 MHz mode untouched: the model above gives it the reference EVM, where the wide band's 23.4 MHz
loses 17 dB. Narrow is also 44 % fewer pixels (720×536) and half the transport. If the VTX has the
`narrow` setting, that is the mode to capture first; wide band needs the 40 MHz window (`bw=6`)
before it is worth anything.

### Gate 2 — transport (the same harness)

A one-antenna 8-bit IQ stream at 30.72 MS/s is 2 bytes a sample, ~61 MB/s: under the ~123 MB/s the
four-antenna bursts already demonstrate, but nobody has shown it **sustained** with the picture
running. The hook already has `CMD_PACK_BENCH` to time the packer without USB.

Pass: no ring overruns for a 2 s capture. Fail: the M7 cannot pack it, and only a wider decimation
or on-radio reduction is left.

**It fits at `-Os`.** The shipped image already fills the 24 KiB ITCM region (24,256 bytes at `-O2`),
so built with `-DHOOK_IQ8` at `-O2` the link overflows by 392 bytes (NDK r27c). At `-Os` the same
image is 19,844 bytes and has room; the packer's speed at `-Os` is the thing to measure with
`CMD_PACK_BENCH` before trusting a long capture.

### Gate 3 — CPU (the expensive one)

kepyur's decoder needs about 2.4 cores of Cortex-A78 class at 1.65 GHz for 60 fps (measured on a
Quest 3S; its README has the thread loads). The goggles are four Cortex-A55 at about 1.9 GHz — at
or below that budget, shared with the radio reader, the display and DJI's UI.

Pass: 960×720p60 with drops only in fades, or 540p60 (720×536, 17 MS/s) at 60 fps. Fail: 30 fps or
worse at every mode, and the work stops being worth it. 1080p30 is out of reach either way.

### Gate 4 — licence (decide before writing code)

kepyur's decoder is **GPL-2.0**; tinkerglass is **AGPL-3.0-or-later**. Those two do not combine in
one work — and the same holds for everything built on kepyur, the PitScope detector included. Either the kepyur's author grants a compatible licence, or the decoder stays a separate
GPL-2.0 program fed over a pipe or socket. The second is also the cleaner shape: `dsp/` is
hardware- and file-free by design.

## If the gates pass

Shape: a second mod (or a mode of `analog`) with its own program, containing

- the radio read and tuning from `radio.c`, unchanged;
- a new IQ format and stream mode in the hook (one antenna, 8-bit I/Q at 30.72 MS/s);
- kepyur's `dsp/` as a separate process, fed blocks over a socket, returning RGBX;
- the video plane and pacing from `screen.c`/`pace.h`, at 60 fps rather than the camera's field rate;
- the data link's OSD, drawn as HDZero's goggles draw it.

Expected result: HDZero pictures on the goggles, four-antenna combining rather than two, recording
through the stock recorder — at **40–55 ms** glass to glass, against HDZero's own sub-25 ms, and at
a frame rate the A55s can hold rather than a guaranteed 60.

## Pre-test without hardware

Before a VTX was on the bench, a synthetic HDZero signal was pushed through a model of this path.
Source: fpvDROID's synthetic transmitter (`kp_gen --hdz`, 720p60, 30 dB SNR, 40 MS/s int16,
0.3 s). Model: a 257-tap windowed-sinc channel filter at the stated cutoff, then an 8-bit
quantiser (peak-normalised to ±127, `<<4` back to the decoder's int16). Decoded with `hdz_replay`.

| path | frames | locked | EVM |
|---|---|---|---|
| untouched, 40 MS/s int16 | 17 | yes | −25.5 dB |
| 8-bit, 27 MHz wide (13.5 MHz cutoff) | 17 | yes | −25.4 dB |
| 8-bit, 24 MHz wide (12 MHz cutoff) | 17 | yes | −15.0 dB |
| 8-bit, 22 MHz wide (11 MHz cutoff) | 17 | yes | −8.8 dB |
| 8-bit, 20 MHz wide (10 MHz cutoff) | 16 | yes | −8.0 dB |

Reading, and its limits: **depth is free** (8 bits costs 0.1 dB at this SNR) and **the filter is
everything** — a 20 MHz-wide path gives up about 17 dB of EVM. It still locks and decodes, so
gate 1 passes in the weak sense, but with the link budget of a far weaker transmitter. The model
is a near brick wall, so its transition band is pessimistic; the real RXDFE's −3 dB width and
skirts decide where between −8 and −15 dB the radio actually lands. The radio has no 40 MHz mode,
so 20 MHz is the ceiling.

### The rate costs nothing, and the narrow band is free

The same signals, sampled the way the goggles would deliver them: 8-bit, filtered, then round-tripped
40 → 30.72 → 40 MS/s (the radio's 20 MHz rate), 0.2 s each.

| signal | path | frames | EVM |
|---|---|---|---|
| 720p60 | 8-bit, 30 MHz wide, 30.72 MS/s | 11 | −25.3 dB |
| 720p60 | 8-bit, 20 MHz wide, 30.72 MS/s | 10 | −7.7 dB |
| **540p60** | **8-bit, 30 MHz wide, 30.72 MS/s** | 11 | **−25.1 dB** |
| **540p60** | **8-bit, 20 MHz wide, 30.72 MS/s** | 11 | **−25.1 dB** |

**30.72 MS/s costs nothing**: 40 → 30.72 → 40 lands on the reference's own EVM, so the sample rate
is not a gate at all — the 20 MHz filter is the only one. And **the narrow band passes that filter
untouched** (−25.1 dB either way), because 14.8 MHz fits inside it where the wide band's 23.4 MHz
loses 17 dB. Narrow is not a compromise to fall back on: on this radio it is the mode that works,
and it is 44 % cheaper to decode.

## Related projects

| project | what it is | what it gives this work |
|---|---|---|
| [kepyur](https://github.com/gilankpam/kepyur) | the only open HDZero PHY, GPL-2.0 | the decoder to port (or run beside) |
| [fpvDROID](https://github.com/Auburn/fpvDROID) | kepyur plus an Android app, and desktop tools | `hdz_replay` and `kp_gen`, which the pre-test above runs on |
| [Play RX](https://github.com/scerstt/PlayRX) | kepyur on PC/macOS, up to 8 feeds | per-adapter bandwidth (~160 MB/s) and line-by-line low-latency drawing, which the analog mod already does; nothing for the radio |
| [wifi-sdr](https://github.com/snokvist/wifi-sdr), [devourer](https://github.com/OpenIPC/devourer) | RTL8812BU firmware and userspace driver | tied to that chip; no bearing on Sparrow2 |
| [FPV-PitScope](https://github.com/Pwn3dP4nd4/FPV-PitScope) | Qt analyzer and race tool on kepyur | a **detector** that finds HDZero from spectrum alone, and a measured reference link |

Two things in FPV-PitScope matter here. It tunes HDZero at **40 MS/s because "its 27 MHz do not fit in 20"**, and
it measures **−24 dB EVM** on a 25 mW VTX at 3 m — so the −25.4 dB of the untouched pre-test is what a working
link looks like, and the 20 MHz path's −8 dB is what one costs. That corroborates the gate-1 concern from a
second implementation.

It also suggests a cheaper first milestone: HDZero **channel detection** needs no decoder. The analog mod's search
already measures every channel; a 22–31 MHz flat-block test (PitScope's `src/kp_ext/digital_scan.cpp`) tells an
HDZero VTX from analog and WiFi and names its channel. That is a fraction of the decoder's work and would be
useful on its own — for finding a pilot, or refusing to start a picture on a channel that holds one.

## Monday's run

Everything below assumes the analog mod is installed, the goggles are in **ANALOG**, and the VTX
is on Raceband. Order matters: the narrow band first, because it is the mode the model says works.

1. **Build.** `mods/analog/tools/hdzcap/build.sh` (tool) and `build-hook.sh` (the `-Os` research
   image, 19,844 bytes). Both need the NDK.
2. **Load the capture hook.** Push both to `/data/local/tmp`, then
   `analog_view load /data/local/tmp/radio_hook_iq8.bin`. The picture comes back on it.
3. **Narrow band, if the VTX has it** (540p60, the VTX's `narrow` setting):
   `hdzcap 5658 1.0 /data/local/tmp/r1_540.cs8 0`. Expect ~61 MB and ~30.72 MS/s.
4. **Wide band** (720p60): same command, one channel up or after switching the VTX's mode.
5. **Offline decode.** Pull the `.cs8` and `.gaps`, then resample 30.72 → 40 MS/s (or straight to
   27) and run `hdz_replay FILE --offset <vtx−centre> [--band 17]`. Read the first line: frames,
   `locked`, `evm`, `dropped`, `mode`.
6. **Only then `bw=6`.** It is guarded (`CMD_SET_BW` refuses it), untested, and `bw=3` already cost
   a radio reset; treat it as a separate experiment and expect to restart.
7. **Getting back.** Choosing an O4 aircraft in Select Aircraft restarts the radio with DJI's
   firmware and tables; a power cycle does it too.

What makes the day a success: step 3 producing a decode near the model's −25 dB, and step 6 either
producing a 40 MHz window or failing safely.

## Open questions

- Does the HDZero signal survive the 20 MHz mode's filter? (Gate 1.)
- Is 8-bit enough for the VTX's higher modulations, or does the front end need the 16-bit ring
  format at 122.88 MB/s?
- How much of the decode can run on the M7 or the CP core (AnalG3N offloads analog demod to the CP
  at 624 MHz), and does any of it fit?
- Is 30.72 MS/s, resampled to 27, enough — or does the decoder need a true 40 MS/s input?
