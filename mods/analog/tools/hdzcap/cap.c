// SPDX-License-Identifier: AGPL-3.0-or-later
/*
 * hdzcap: record the radio's 8-bit I/Q of one antenna at bw=5 (30.72 MS/s), for the HDZero
 * receive work (docs/hdzero-rx.md, gate 1). The radio must already run the mod's receive hook:
 * the analog mod is installed and the goggles are in ANALOG mode. The picture is paused the way
 * the channel list pauses it (list.lock), so the camera never decodes what this reads.
 *
 *   hdzcap <mhz> <seconds> <out.cs8> [antenna 0-3]
 *
 * Writes int8 I,Q per sample at 30.72 MS/s (2 bytes a sample), and <out.cs8>.gaps with one line
 * per gap: "<sample> <samples lost>". Exit 0 with a summary on stdout, non-zero on refusal.
 */
#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <time.h>
#include <unistd.h>

#include "radio.h"
#include "iq_pack.h"
#include "tg_contract.h"

#define PAUSE_WAIT_MS 5000

static long long now_ms(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (long long)t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

/* The service pauses while list.lock is held and says so in analog.status (view/service.h). */
static int pause_picture(const char *dir)
{
    char path[512];
    snprintf(path, sizeof path, "%s/list.lock", dir);
    const int fd = open(path, O_RDWR | O_CREAT, 0644);
    if (fd < 0) return -1;
    if (flock(fd, LOCK_EX) != 0) { close(fd); return -1; }
    snprintf(path, sizeof path, "%s/analog.status", dir);
    for (long long t0 = now_ms(); now_ms() - t0 < PAUSE_WAIT_MS;) {
        FILE *f = fopen(path, "r");
        if (f) {
            char line[256];
            int paused = 0;
            while (fgets(line, sizeof line, f)) if (strstr(line, "state=paused")) paused = 1;
            fclose(f);
            if (paused) return fd;
        }
        usleep(50 * 1000);
    }
    flock(fd, LOCK_UN);
    close(fd);
    return -1;
}

int main(int argc, char **argv)
{
    if (argc < 4) {
        fprintf(stderr, "usage: hdzcap <mhz> <seconds> <out.cs8> [antenna 0-3]\n");
        return 2;
    }
    const int mhz = atoi(argv[1]);
    const double seconds = atof(argv[2]);
    const int antenna = argc > 4 ? atoi(argv[4]) : 0;
    if (mhz < 5470 || mhz > 5969 || seconds <= 0 || antenna < 0 || antenna > 3) {
        fprintf(stderr, "hdzcap: channel, time or antenna out of range\n");
        return 2;
    }

    const int lock = pause_picture(TG_PATH_ANALOG_DIR);
    if (lock < 0) {
        fprintf(stderr, "hdzcap: the picture did not pause (is the analog mod in ANALOG mode?)\n");
        return 1;
    }

    FILE *out = fopen(argv[3], "wb");
    if (!out) { fprintf(stderr, "hdzcap: %s: %s\n", argv[3], strerror(errno)); return 1; }
    char gpath[512];
    snprintf(gpath, sizeof gpath, "%s.gaps", argv[3]);
    FILE *gaps = fopen(gpath, "w");

    int rc = 1;
    if (radio_open() != 0) {
        fprintf(stderr, "hdzcap: no radio, or no hook in it\n");
    } else if (radio_tune(mhz) != 0) {
        fprintf(stderr, "hdzcap: the radio refused %d MHz\n", mhz);
    } else if (radio_start(1 << antenna, IQP_F_CACHED | IQP_F_HOLD | IQP_F_BW(5) | IQP_F_IQ8) != 0) {
        fprintf(stderr, "hdzcap: the stream did not start\n");
    } else {
        const long long t0 = now_ms();
        unsigned long long samples = 0, lost = 0, frames = 0;
        double worst_ms = 0;
        while ((now_ms() - t0) < (long long)(seconds * 1000)) {
            radio_frame_t *f = radio_next(200);
            if (!f) break;
            if (f->u.h.n == 0) continue;
            if (f->u.h.lost) {
                lost += f->u.h.lost;
                if (gaps) fprintf(gaps, "%llu %u\n", samples, f->u.h.lost);
            }
            fwrite(f->u.bytes + sizeof f->u.h, 2, f->u.h.n, out);
            samples += f->u.h.n;
            frames++;
        }
        const double secs = (now_ms() - t0) / 1000.0;
        radio_stop();
        radio_close();
        fprintf(stderr, "hdzcap: %.2f s, %llu frames, %llu samples (%.2f MS/s), %llu lost, %.2f MB\n",
                secs, frames, samples, samples / secs / 1e6, lost, samples * 2.0 / 1e6);
        rc = samples > 0 ? 0 : 1;
    }

    if (gaps) fclose(gaps);
    fclose(out);
    flock(lock, LOCK_UN);
    close(lock);
    return rc;
}
