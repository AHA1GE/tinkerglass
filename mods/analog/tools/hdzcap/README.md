# hdzcap: the radio's I/Q, for the HDZero work

A research tool, not part of the mod. Records what the analog mod's receive hook sends: **one
antenna's 8-bit I/Q** at `bw=5` (20 MHz), 30.72 MS/s, for the first gate in
[docs/hdzero-rx.md](../../../../docs/hdzero-rx.md).

It exists because the picture path throws the waveform away: it sends a phase byte a sample at
15.36 MS/s, and HDZero needs the complex samples at the band rate. `IQP_FMT_IQ8X1` (`IQP_F_IQ8`)
is the transport this tool reads.

## Before you start

1. Root ADB (`./tg adb`), the analog mod installed, and the goggles in **ANALOG** mode with
   **Bandwidth 20 MHz** — the hook is only loaded while analog is on.
2. A transmitter is *not* needed to test the plumbing; a clean channel is enough to see the noise
   floor and the rate.

`hdzcap` pauses the picture itself, the way the channel list does: it takes `list.lock` and waits
for `state=paused` in `analog.status`, then keeps the radio until it exits. The picture comes back
by itself afterwards.

## Build

```sh
mods/analog/tools/hdzcap/build.sh          # -> out/hdzcap   (needs the NDK)
```

## Record

```sh
adb push mods/analog/tools/hdzcap/out/hdzcap /data/local/tmp/
adb shell /data/local/tmp/hdzcap 5658 1.0 /data/local/tmp/r1.cs8 0
adb pull /data/local/tmp/r1.cs8 /data/local/tmp/r1.cs8.gaps .
```

Output, in `r1.cs8`:

- int8 I, Q per sample, **2 bytes a sample**, 30.72 MS/s, centred on the tuned frequency.
- `<out>.gaps`: one line per gap, `<sample> <samples lost>`; an empty file means gapless.
- stderr: seconds, frames, samples, the measured MS/s, samples lost, MB.

1 s is about 61 MB; keep recordings in `/data/local/tmp` and pull them off.

## What it answers

Gate 1 in the design note: whether a 23.4 MHz HDZero signal survives the radio's 20 MHz mode at
8 bits. Decode the recording offline with kepyur's front end — it wants 40 MS/s, so resample
30.72 → 27 MS/s first (a 256/225 polyphase), then run its band detection and replay.

Nothing here is validated on hardware yet: the code has been written against the existing hook and
`radio.c`, and the first run on the goggles is still to be done.
