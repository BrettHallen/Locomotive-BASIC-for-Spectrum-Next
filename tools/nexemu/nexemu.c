/* nexemu - tiny headless ZX Spectrum Next model for testing locobasic.nex
 *
 * Created with Claude Opus 5.5
 * Guided by Brett Hallen, Dec 2026
 *
 * Only what this project uses: Z80 + NEXTREG, MMU slots, Layer 2 640x256x4
 * (palette, Y scroll, clip, write-paging for 0-16K), line/ULA interrupts,
 * 8x5 keyboard, AY register writes, copper (WAIT on lines, MOVE), hardware
 * sprites (4-bit patterns, anchors only: no relative sprites, rotation or
 * mirroring). No ROMs, no ULA screen; DivMMC only as the esxDOS file calls
 * (-H).
 *
 * usage: nexemu file.nex [options]
 *   -f N            run N frames (default 200)
 *   -t F:text       type text starting at frame F (\n = ENTER, \e = BREAK,
 *                   \N = press/release the NMI button, \G = GRAPH,
 *                   \I = INV VIDEO, held across the keys that follow)
 *   -k D,G          for following -t: hold keys D frames, one every G frames
 *   -s F:file.ppm   save a screenshot after frame F (file.ram: memory dump)
 *   -Z              stop with exit status 2 if the program crashes
 *   -R              with -Z: code running in CPC RAM is not a crash
 *   -m 1            a 1MB Next: pages 96-223 are not there (read $FF);
 *                   the default is 2MB, pages 0-223
 *   -A file         log AY writes: 'frame register value' ('frame sel v' for
 *                   chip selects)
 *   -q A,V[,F]      quit F frames (default 10) after physical RAM byte A
 *                   (page*8192+offset) first holds V; screenshots still due
 *                   are taken at the end; -s +R:file is R frames after it
 *   -T              print the last PCs and registers at exit
 *   -H dir          SD card: esxDOS calls (RST $08 with ROM 3 in slots 0/1 and
 *                   DivMMC automap on) work on files in host folder dir
 *   -c folder       with -H: the current folder at start (default /), as
 *                   NextZXOS leaves it in the .NEX's folder
 *   -d "YYYY-MM-DD hh:mm:ss"  with -H: a real-time clock (M_GETDATE) showing
 *                   that time at frame 0 and running at 50 frames a second;
 *                   without it M_GETDATE says there is no clock
 *
 * The CPU speed follows NEXTREG $07 (fewer T-states per line below 28MHz).
 * Debugging and timing options are listed in docs/firmware-port.md.
 *
 * Interrupts follow the core source: a line interrupt fires at pixel clock
 * 255 of the line before, as a 36 T-state pulse the acknowledge does not
 * clear, and sets NEXTREG $C8 bit 1.
 */
#include "z80.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <dirent.h>
#include <ctype.h>
#include <sys/stat.h>
#include <unistd.h>
#include <fnmatch.h>
#include <time.h>

#define PAGES 224
static int LINE_T = 1824;   /* T-states per line at the current CPU speed */
static int LINE_T28;        /* ... at 28MHz (LINE_T at start-up, after -L / -48) */
static int cpu_speed = 3;   /* NEXTREG $07: 0 = 3.5MHz, 1 = 7, 2 = 14, 3 = 28MHz */
static int timing_48 = 0;
static int pulse_t = 36;    /* -p: INT pulse length in T-states */   /* T-states per line; -L to change (fewer = slower CPU) */
/* ZX 128K display timing at 50Hz (zxula_timing.vhd): 456 pixel clocks
   (1824 T at 28MHz) per line, 311 lines. -48 selects 48K timing: 448 and 312. */
static int FRAME_LINES = 311;

typedef struct {
    z80 cpu;
    uint8_t ram[PAGES * 8192];
    uint8_t nr[256];
    uint8_t nrsel, p123b, border;
    uint8_t keys[8];          /* active low, bit per key, per half row */
    uint8_t buttons;          /* NR $10 bits 1-0: DRIVE, M1 (NMI) held */
    uint8_t ext1;             /* NR $B1 extended keys: bit 4 INV VIDEO, bit 2 GRAPH */
    int line, tline;
    int intpend, intacc, lifired;      /* INT pulse T-states left; taken during this pulse */
    uint8_t intstatus;        /* NR $C8: bit 1 line, bit 0 ULA interrupt seen */
    uint16_t cop[1024];       /* copper list (NR $60-$63), run at the start of each line */
    int cop_addr, cop_pc; uint8_t cop_stored;
    uint8_t ayreg, ay[16];
    uint16_t l2pal[256];      /* 9-bit */
    uint16_t ulapal[256];
    uint16_t sprpal[256];     /* sprites' first palette */
    uint8_t sattr[128][5];    /* sprite attributes */
    uint8_t spat[16384];      /* pattern RAM */
    int sidx, ssub, spos;     /* port $303B: attribute slot, byte in it; pattern address */
    uint8_t sclip[4]; int sclip_idx;
    uint8_t pal_first_done, pal_first;
    int clip_idx;
    uint8_t clip[4];
    uint16_t pchist[4096];
    uint8_t pcslot[4096];
    int pch;
    uint64_t frame;
} M;

static int npages = PAGES;   /* -m 1: a 1MB Next, pages 0-95 (others read $FF) */
static uint8_t mrd(void *c, uint16_t a) {
    M *m = c;
    uint8_t pg = m->nr[0x50 + (a >> 13)];
    if (pg >= npages) return 0xff;
    return m->ram[pg * 8192 + (a & 0x1fff)];
}
static int watch = -1;
static int crashed = 0;      /* -Z stopped the run: exit status 2 */
static int ram_pc_ok = 0;   /* -R: running code in CPC RAM is allowed (CALL tests) */
static int stopzero = 0, mmu_bad = 0, tracen = 64, eitrace = 0, bpaddr = -1;   /* -Z: stop when PC reaches 0 after boot */
static long pwatch = -1;
static FILE *aylog;   /* -A: AY register writes */
static long qaddr = -1; static int qval = 0, qextra = 10, qframe = -1;   /* -q */   /* -X: physical RAM address (page*8192+offset) to watch */
static void mwr(void *c, uint16_t a, uint8_t v) {
    M *m = c;
    if (watch >= 0 && (a == watch || a == watch + 1)) fprintf(stderr, "W %04x=%02x pc=%04x[%d] f=%llu\n", a, v, m->cpu.pc, m->nr[0x50 + (m->cpu.pc >> 13)], (unsigned long long)m->frame);
    if ((m->p123b & 1) && a < 0x4000 && (m->p123b & 0xc0) == 0) {
        int bank = (m->p123b & 8) ? m->nr[0x13] : m->nr[0x12];
        m->ram[bank * 16384 + a] = v;
        return;
    }
    uint8_t pg = m->nr[0x50 + (a >> 13)];
    if (pg >= npages) return;
    if (pwatch >= 0 && pg * 8192 + (a & 0x1fff) == pwatch)
        fprintf(stderr, "P %d:%04x=%02x at %04x pc=%04x[%d] sp=%04x f=%llu line=%d drv[1f..2b]=%02x%02x %02x %02x %02x %02x %02x %02x %02x%02x stk=%02x%02x %02x%02x %02x%02x %02x%02x %02x%02x %02x%02x %02x%02x %02x%02x\n", pg, a & 0x1fff, v, a, m->cpu.pc, m->nr[0x50 + (m->cpu.pc >> 13)], m->cpu.sp, (unsigned long long)m->frame, m->line, m->ram[52*8192+0x20], m->ram[52*8192+0x1f], m->ram[52*8192+0x21], m->ram[52*8192+0x22], m->ram[52*8192+0x23], m->ram[52*8192+0x24], m->ram[52*8192+0x25], m->ram[52*8192+0x27], m->ram[52*8192+0x29], m->ram[52*8192+0x28], mrd(m, m->cpu.sp+1), mrd(m, m->cpu.sp), mrd(m, m->cpu.sp+3), mrd(m, m->cpu.sp+2), mrd(m, m->cpu.sp+5), mrd(m, m->cpu.sp+4), mrd(m, m->cpu.sp+7), mrd(m, m->cpu.sp+6), mrd(m, m->cpu.sp+9), mrd(m, m->cpu.sp+8), mrd(m, m->cpu.sp+11), mrd(m, m->cpu.sp+10), mrd(m, m->cpu.sp+13), mrd(m, m->cpu.sp+12), mrd(m, m->cpu.sp+15), mrd(m, m->cpu.sp+14));
    m->ram[pg * 8192 + (a & 0x1fff)] = v;
}
static void nrw(void *c, uint8_t r, uint8_t v) {
    M *m = c;
    /* esxDOS calls map bank 5 (pages 10/11) into slots 2/3 and bank 0 into 6/7 */
    int esxmap = ((r == 0x52 || r == 0x53) && (v == 10 || v == 11)) || ((r == 0x56 || r == 0x57) && v < 2);
    if (r >= 0x50 && r <= 0x57 && m->frame > 10 && (v < 16 || v >= 64) && v != 95 && v != 223 && !esxmap) fprintf(stderr, "MMU%d=%d pc=%04x[%d] sp=%04x f=%llu line=%d\n", r - 0x50, v, m->cpu.pc, m->nr[0x50 + (m->cpu.pc >> 13)], m->cpu.sp, (unsigned long long)m->frame, m->line), mmu_bad = 1;
    switch (r) {
    case 0x18: m->clip[m->clip_idx & 3] = v; m->clip_idx = (m->clip_idx + 1) & 3; break;
    case 0x19: m->sclip[m->sclip_idx & 3] = v; m->sclip_idx = (m->sclip_idx + 1) & 3; break;
    case 0x1c: if (v & 1) m->clip_idx = 0; if (v & 2) m->sclip_idx = 0; break;
    case 0x41: {
        int pal = (m->nr[0x43] >> 4) & 7;
        if (pal == 1) m->l2pal[m->nr[0x40]] = (v << 1) | ((v & 2) ? 1 : 0) | (v & 1);
        if (pal == 0) m->ulapal[m->nr[0x40]] = (v << 1) | ((v & 2) ? 1 : 0) | (v & 1);
        if (pal == 2) m->sprpal[m->nr[0x40]] = (v << 1) | ((v & 2) ? 1 : 0) | (v & 1);
        if (!(m->nr[0x43] & 0x80)) m->nr[0x40]++;
        break; }
    case 0x44: {
        int pal = (m->nr[0x43] >> 4) & 7;
        if (!m->pal_first_done) { m->pal_first = v; m->pal_first_done = 1; }
        else {
            if (pal == 1) m->l2pal[m->nr[0x40]] = (m->pal_first << 1) | (v & 1);
            if (pal == 0) m->ulapal[m->nr[0x40]] = (m->pal_first << 1) | (v & 1);
            if (pal == 2) m->sprpal[m->nr[0x40]] = (m->pal_first << 1) | (v & 1);
            m->pal_first_done = 0;
            if (!(m->nr[0x43] & 0x80)) m->nr[0x40]++;
        }
        break; }
    case 0x40: m->pal_first_done = 0; break;
    case 0x07: {   /* CPU speed: the video timing stays, so a line has fewer
                      T-states at a lower speed (LINE_T28 >> (3 - speed)) */
        int ns = v & 3;
        if (ns != cpu_speed) {
            int nl = LINE_T28 >> (3 - ns);
            m->tline = (int)((long)m->tline * nl / LINE_T);
            LINE_T = nl;
            cpu_speed = ns;
        }
        break; }
    case 0xc8: m->intstatus &= ~v; return;
    case 0x8e: m->nr[0x50] = m->nr[0x51] = 0xff; break;   /* ROM (3) into slots 0/1 */
    case 0x60:   /* copper 8-bit write: even address = MSB */
        if (m->cop_addr & 1) m->cop[(m->cop_addr >> 1) & 1023] = (m->cop[(m->cop_addr >> 1) & 1023] & 0xff00) | v;
        else m->cop[(m->cop_addr >> 1) & 1023] = (m->cop[(m->cop_addr >> 1) & 1023] & 0xff) | v << 8;
        m->cop_addr = (m->cop_addr + 1) & 2047; return;
    case 0x63:   /* copper 16-bit write: MSB stored, written with the LSB */
        if (!(m->cop_addr & 1)) m->cop_stored = v;
        else m->cop[(m->cop_addr >> 1) & 1023] = m->cop_stored << 8 | v;
        m->cop_addr = (m->cop_addr + 1) & 2047; return;
    case 0x61: m->cop_addr = (m->cop_addr & 0x700) | v; break;
    case 0x62: m->cop_addr = (m->cop_addr & 0xff) | (v & 7) << 8;
        if ((v & 0xc0) && (v & 0xc0) != 0x80) m->cop_pc = 0;
        break;
    }
    if (r != 0x18 && r != 0x19) m->nr[r] = v;
    if (r == 0x40) m->nr[0x40] = v;
}
static uint8_t nrr(M *m, uint8_t r) {
    switch (r) {
    case 0x1e: return m->line >> 8;
    case 0x1f: return m->line & 0xff;
    case 0x05: return m->nr[0x05] & ~4;   /* 50Hz */
    case 0x03: return timing_48 ? 0x13 : 0x23;   /* display timing 48K / 128K, machine 48K/128K */
    case 0xb0: return 0;
    case 0xb1: return m->ext1;
    case 0x10: return m->buttons;
    case 0xc8: return m->intstatus;
    case 0x07: return (m->nr[0x07] & 3) | cpu_speed << 4;   /* bits 5-4: the current speed */
    case 0x19: return m->sclip[m->sclip_idx & 3];
    default: return m->nr[r];
    }
}
static uint8_t pin(void *c, uint16_t p) {
    M *m = c;
    if (p == 0x253b) return nrr(m, m->nrsel);
    if (p == 0x123b) return m->p123b;
    if ((p & 0xff) == 0x1f) return 0;
    if ((p & 1) == 0) {
        uint8_t v = 0x1f;
        for (int i = 0; i < 8; i++) if (!(p & (0x100 << i))) v &= m->keys[i];
        return v | 0xe0;
    }
    return 0xff;
}
static void pout(void *c, uint16_t p, uint8_t v) {
    M *m = c;
    if (p == 0x243b) { m->nrsel = v; return; }
    if (p == 0x253b) { nrw(m, m->nrsel, v); return; }
    if (p == 0x123b) { if (!(v & 0x10)) m->p123b = v; return; }
    if (p == 0x303b) { m->sidx = v & 127; m->ssub = 0; m->spos = (v & 63) * 256 + (v & 128); return; }
    if ((p & 0xff) == 0x57) {                  /* attributes; the 5th only if attr 3 bit 6 */
        m->sattr[m->sidx][m->ssub++] = v;
        if (m->ssub == 4 && !(m->sattr[m->sidx][3] & 0x40)) m->sattr[m->sidx][4] = 0, m->ssub = 5;
        if (m->ssub == 5) m->ssub = 0, m->sidx = (m->sidx + 1) & 127;
        return; }
    if ((p & 0xff) == 0x5b) { m->spat[m->spos] = v; m->spos = (m->spos + 1) & 16383; return; }
    if ((p & 0xc002) == 0xc000) { if ((v & 0x9c) == 0x9c) { if (aylog) fprintf(aylog, "%llu sel %02x\n", (unsigned long long)m->frame, v); } else m->ayreg = v; return; }
    if ((p & 0xc002) == 0x8000) { m->ay[m->ayreg & 15] = v; if (aylog) fprintf(aylog, "%llu %d %d\n", (unsigned long long)m->frame, m->ayreg & 15, v); return; }
    if ((p & 1) == 0) { m->border = v & 7; return; }
}

static int rgb(uint16_t c9, int *r, int *g, int *b) {
    *r = ((c9 >> 6) & 7) * 255 / 7;
    *g = ((c9 >> 3) & 7) * 255 / 7;
    *b = (c9 & 7) * 255 / 7;
    return 0;
}
/* Sprites over screenshot row y (NR $15 bit 0 on; layer order SLU only).
   Coordinates are the 320x256 ones Layer 2 640x256 uses, a sprite pixel is
   two screenshot pixels wide. Clip window NR $19 in the over-border mode
   (NR $15 bits 5 and 1: X doubled), else 0-255 x 0-191 offset by 32. */
static void sprites_row(M *m, int y, uint8_t *row) {
    uint8_t c15 = m->nr[0x15];
    if (!(c15 & 1)) return;
    int cx1, cx2, cy1 = m->sclip[2], cy2 = m->sclip[3];
    if ((c15 & 0x22) == 0x22) cx1 = m->sclip[0] * 2, cx2 = m->sclip[1] * 2 + 1;
    else if (c15 & 2) cx1 = 0, cx2 = 319, cy1 = 0, cy2 = 255;
    else cx1 = m->sclip[0] + 32, cx2 = m->sclip[1] + 32, cy1 += 32, cy2 += 32;
    if (y < cy1 || y > cy2) return;
    for (int k = 0; k < 128; k++) {
        int n = (c15 & 0x40) ? 127 - k : k;   /* bit 6: sprite 0 on top, so drawn last */
        uint8_t *a = m->sattr[n];
        if (!(a[3] & 0x80) || !(a[4] & 0x80)) continue;   /* visible, 4-bit anchor */
        int sx = a[0] | (a[2] & 1) << 8, sy = a[1] | (a[4] & 1) << 8;
        int xs = 1 << ((a[4] >> 3) & 3), ys = 1 << ((a[4] >> 1) & 3);
        int dy = (y - sy) & 511;
        if (dy >= 16 * ys) continue;
        int pat = ((a[3] & 63) << 1 | ((a[4] >> 6) & 1)) * 128;
        for (int dx = 0; dx < 16 * xs; dx++) {
            int x = (sx + dx) & 511;
            if (x < cx1 || x > cx2 || x >= 320) continue;
            int px = dx / xs, py = dy / ys;
            uint8_t b = m->spat[(pat + py * 8 + px / 2) & 16383];
            int pix = (px & 1) ? (b & 15) : (b >> 4);
            if (pix == (m->nr[0x4b] & 15)) continue;
            int r, g, bl;
            rgb(m->sprpal[(a[2] & 0xf0) | pix], &r, &g, &bl);
            for (int h = 0; h < 2; h++) { row[(x * 2 + h) * 3] = r; row[(x * 2 + h) * 3 + 1] = g; row[(x * 2 + h) * 3 + 2] = bl; }
        }
    }
}
static void shot(M *m, const char *fn) {
    FILE *f = fopen(fn, "wb");
    if (!f) { perror(fn); return; }
    size_t fl = strlen(fn);
    if (fl > 4 && !strcmp(fn + fl - 4, ".ram")) {   /* memory dump: all pages, then the 256 NEXTREGs */
        fwrite(m->ram, 1, sizeof m->ram, f);
        fwrite(m->nr, 1, sizeof m->nr, f);
        for (int i = 0; i < 256; i++) { uint8_t c[2] = { m->l2pal[i] & 0xff, m->l2pal[i] >> 8 }; fwrite(c, 1, 2, f); }
        /* then the ULA and sprite palettes, the sprite attributes (5 bytes
           each), the pattern RAM and the sprite clip window */
        for (int i = 0; i < 256; i++) { uint8_t c[2] = { m->ulapal[i] & 0xff, m->ulapal[i] >> 8 }; fwrite(c, 1, 2, f); }
        for (int i = 0; i < 256; i++) { uint8_t c[2] = { m->sprpal[i] & 0xff, m->sprpal[i] >> 8 }; fwrite(c, 1, 2, f); }
        fwrite(m->sattr, 1, sizeof m->sattr, f);
        fwrite(m->spat, 1, sizeof m->spat, f);
        fwrite(m->sclip, 1, 4, f);
        fclose(f);
        return;
    }
    fprintf(f, "P6\n640 512\n255\n");
    int l2base = m->nr[0x12] * 2;
    for (int y = 0; y < 256; y++) {
        static uint8_t row[640 * 3];
        for (int x = 0; x < 640; x++) {
            int r, g, b;
            if (y >= m->clip[2] && y <= m->clip[3] && (x / 4) >= m->clip[0] && (x / 4) <= m->clip[1]) {
                int ly = (y + m->nr[0x17]) & 255;
                int bc = x >> 1;
                int pg = l2base + bc / 32;
                uint8_t v = m->ram[pg * 8192 + (bc % 32) * 256 + ly];
                int pix = (x & 1) ? (v & 15) : (v >> 4);
                pix |= (m->nr[0x70] & 15) << 4;
                rgb(m->l2pal[pix], &r, &g, &b);
            } else {
                uint8_t fb = m->nr[0x4a];
                uint16_t c9 = fb << 1 | ((fb & 3) ? 1 : 0);
                if (!(m->nr[0x68] & 0x80)) c9 = m->ulapal[16 + (m->border & 7)];   /* ULA border (paper entries) */
                rgb(c9, &r, &g, &b);
            }
            row[x * 3] = r; row[x * 3 + 1] = g; row[x * 3 + 2] = b;
        }
        sprites_row(m, y, row);
        fwrite(row, 1, sizeof row, f);
        fwrite(row, 1, sizeof row, f);
    }
    fclose(f);
}

/* ---- esxDOS file calls (-H): NextZXOS API as documented in
   NextZXOS_and_esxDOS_APIs.pdf. Paths are FAT-like: case-insensitive, '/'
   or '\' separators, relative to the current directory of the one drive. */
static char *esx_root;                 /* host folder */
static long long rtc_base = -1;         /* -d: the RTC's time at frame 0 (none: no RTC) */
static char esx_cwd[512] = "/";        /* current directory, '/'-separated */
static long esx_calls;
typedef struct { FILE *f; int dir, filter; char **names; int n, pos; char path[1024], wild[64]; } EsxH;
static EsxH esxh[16];

static int esx_cmp(const void *a, const void *b) { return strcasecmp(*(char **)a, *(char **)b); }
/* the 8.3 name F_READDIR returns for a host name (short-name mode) */
static void esx_short(const char *n, char *o) {
    const char *dot = strrchr(n, '.');
    int bl = dot && dot != n ? (int)(dot - n) : (int)strlen(n), el = dot && dot != n ? (int)strlen(dot + 1) : 0;
    int ok = bl >= 1 && bl <= 8 && el <= 3 && !strchr(n, ' ');
    for (int i = 0; ok && i < bl; i++) if (n[i] == '.') ok = 0;
    if (ok || !strcmp(n, ".") || !strcmp(n, "..")) { for (; *n; n++) *o++ = toupper((unsigned char)*n); *o = 0; return; }
    int k = 0;
    for (int i = 0; i < bl && k < 6; i++) if (isalnum((unsigned char)n[i])) o[k++] = toupper((unsigned char)n[i]);
    o[k++] = '~'; o[k++] = '1';
    if (el) { o[k++] = '.'; for (int i = 0; i < el && i < 3; i++) o[k++] = toupper((unsigned char)dot[1 + i]); }
    o[k] = 0;
}
/* host path for a FAT path; the last part may not exist (then it is used as
   given). Returns 0 if a directory on the way does not exist. */
static int esx_path(const char *fat, char *host, int *exists) {
    char p[1024];
    if (fat[0] == '/' || fat[0] == '\\') snprintf(p, sizeof p, "%s", fat);
    else snprintf(p, sizeof p, "%s/%s", esx_cwd, fat);
    if (strlen(p) > 2 && p[1] == ':') memmove(p, p + 2, strlen(p + 2) + 1);   /* drive letter */
    strcpy(host, esx_root);
    char *save, *part = strtok_r(p, "/\\", &save);
    *exists = 1;
    while (part) {
        char *next = strtok_r(0, "/\\", &save);
        if (!strcmp(part, ".")) { part = next; continue; }
        if (!strcmp(part, "..")) { char *s = strrchr(host, '/'); if (s && strlen(host) > strlen(esx_root)) *s = 0; part = next; continue; }
        DIR *d = opendir(host);
        char found[256] = "";
        if (d) {
            struct dirent *e;
            while ((e = readdir(d))) {
                char sn[16]; esx_short(e->d_name, sn);
                if (!strcasecmp(e->d_name, part) || !strcasecmp(sn, part)) { snprintf(found, sizeof found, "%s", e->d_name); break; }
            }
            closedir(d);
        }
        strcat(host, "/");
        if (found[0]) strcat(host, found);
        else { strcat(host, part); *exists = 0; if (next) return 0; }
        part = next;
    }
    return 1;
}
static void esx_str(M *m, uint16_t a, char *o, int max) {
    int i = 0;
    for (; i < max - 1; i++) { uint8_t c = mrd(m, a + i); if (!c || c == 0xff) break; o[i] = c; }
    o[i] = 0;
}
static int esx_free(void) { for (int i = 0; i < 16; i++) if (!esxh[i].f && !esxh[i].dir) return i; return -1; }
static void esx_stat_buf(M *m, uint16_t a, struct stat *st) {
    mwr(m, a, '*'); mwr(m, a + 1, 0x81); mwr(m, a + 2, S_ISDIR(st->st_mode) ? 0x10 : 0x20);
    for (int i = 3; i < 7; i++) mwr(m, a + i, 0);
    for (int i = 0; i < 4; i++) mwr(m, a + 7 + i, (uint8_t)(st->st_size >> (8 * i)));
}
/* One call: function fn, registers as the Z80 left them. Sets the result. */
static void esx_call(M *m, uint8_t fn) {
    z80 *z = &m->cpu;
    int err = 0, h = z->a;
    uint16_t bc = z->b << 8 | z->c, de = z->d << 8 | z->e;
    char name[512], host[1024], host2[1024];
    int ex;
    esx_calls++;
    switch (fn) {
    case 0x89: z->a = 2 << 3; break;                        /* M_GETSETDRV: C: */
    case 0x9a: {                                            /* F_OPEN */
        esx_str(m, z->ix, name, sizeof name);
        int mode = z->b, act = mode & 0x0c, slot = esx_free();
        if (slot < 0) { err = 12; break; }
        if (!esx_path(name, host, &ex)) { err = 5; break; }
        struct stat st;
        if (ex && !stat(host, &st) && S_ISDIR(st.st_mode)) { err = 16; break; }
        if (act == 0x00 && !ex) { err = 5; break; }
        if (act == 0x04 && ex) { err = 18; break; }
        const char *fm = act == 0x0c ? ((mode & 1) ? "w+b" : "wb") : !ex ? ((mode & 1) ? "w+b" : "wb") : (mode & 2) ? "r+b" : "rb";
        FILE *f = fopen(host, fm);
        if (!f) { err = 8; break; }
        esxh[slot].f = f; snprintf(esxh[slot].path, sizeof esxh[slot].path, "%s", host);
        z->a = slot + 1;
        fprintf(stderr, "ESX open %s mode %02x -> %d\n", name, mode, slot + 1);
        break; }
    case 0x9b:                                              /* F_CLOSE (file or dir) */
        if (h < 1 || h > 16 || (!esxh[h - 1].f && !esxh[h - 1].dir)) { err = 13; break; }
        if (esxh[h - 1].f) fclose(esxh[h - 1].f);
        for (int i = 0; i < esxh[h - 1].n; i++) free(esxh[h - 1].names[i]);
        free(esxh[h - 1].names);
        memset(&esxh[h - 1], 0, sizeof esxh[0]);
        z->a = 0; break;
    case 0x9c: if (h < 1 || h > 16 || !esxh[h - 1].f) err = 13; else fflush(esxh[h - 1].f); break;   /* F_SYNC */
    case 0x9d: case 0x9e: {                                 /* F_READ, F_WRITE */
        if (h < 1 || h > 16 || !esxh[h - 1].f) { err = 13; z->b = z->c = 0; break; }
        FILE *f = esxh[h - 1].f;
        static uint8_t buf[65536];
        size_t n;
        fseek(f, 0, SEEK_CUR);
        if (fn == 0x9d) { n = fread(buf, 1, bc, f); for (size_t i = 0; i < n; i++) mwr(m, z->ix + i, buf[i]); }
        else { for (size_t i = 0; i < bc; i++) buf[i] = mrd(m, z->ix + i); n = fwrite(buf, 1, bc, f); if (n < bc) err = 9; }
        z->b = n >> 8; z->c = n & 0xff; z->d = z->b; z->e = z->c;
        uint16_t hl = z->ix + n; z->h = hl >> 8; z->l = hl & 0xff;
        break; }
    case 0x9f: {                                            /* F_SEEK */
        if (h < 1 || h > 16 || !esxh[h - 1].f) { err = 13; break; }
        FILE *f = esxh[h - 1].f;
        long off = (long)bc << 16 | de, pos = ftell(f), size;
        fseek(f, 0, SEEK_END); size = ftell(f);
        int md = z->ix & 0xff;
        pos = md == 0 ? off : md == 1 ? pos + off : pos - off;
        if (pos < 0) pos = 0;
        if (pos > size) pos = size;
        fseek(f, pos, SEEK_SET);
        z->b = pos >> 24; z->c = pos >> 16; z->d = pos >> 8; z->e = pos;
        break; }
    case 0xa1: case 0xac: {                                 /* F_FSTAT, F_STAT */
        struct stat st;
        if (fn == 0xa1) {
            if (h < 1 || h > 16 || !esxh[h - 1].f) { err = 13; break; }
            fflush(esxh[h - 1].f);
            fstat(fileno(esxh[h - 1].f), &st);
            esx_stat_buf(m, z->ix, &st);
        } else {
            esx_str(m, z->ix, name, sizeof name);
            if (!esx_path(name, host, &ex) || !ex || stat(host, &st)) { err = 5; break; }
            esx_stat_buf(m, de, &st);
        }
        break; }
    case 0xa3: {                                            /* F_OPENDIR */
        esx_str(m, z->ix, name, sizeof name);
        int slot = esx_free();
        if (slot < 0) { err = 12; break; }
        if (!esx_path(name[0] ? name : ".", host, &ex) || !ex) { err = 5; break; }
        DIR *d = opendir(host);
        if (!d) { err = 17; break; }
        EsxH *e = &esxh[slot];
        memset(e, 0, sizeof *e);
        e->dir = 1; snprintf(e->path, sizeof e->path, "%s", host);
        /* B $20: wildcard in DE; B $80: C = filter: $80 no files, $40 no dirs, $20 no dots */
        if (z->b & 0x20) esx_str(m, de, e->wild, sizeof e->wild);
        e->filter = (z->b & 0x80) ? z->c : 0;
        /* NextZXOS sorts (C bit 3) in memory from its page allocator, which
           does not know the .NEX owns most of the RAM: on a real Next the
           call hung. Treat asking for it as a crash. */
        if (e->filter & 0x08) { fprintf(stderr, "ESX F_OPENDIR with sorting: hangs on a real Next\n"); exit(2); }
        if (z->b & 0x18) { fprintf(stderr, "ESX F_OPENDIR: LFN modes not emulated\n"); exit(2); }
        struct dirent *de2;
        while ((de2 = readdir(d))) {
            char sn[16]; esx_short(de2->d_name, sn);
            int isdot = !strcmp(de2->d_name, ".") || !strcmp(de2->d_name, "..");
            if (isdot) { if ((e->filter & 0x20) || strlen(host) <= strlen(esx_root) + 1) continue; }
            else if (de2->d_name[0] == '.') continue;
            if (e->wild[0] && !isdot) {
                char pat[64]; snprintf(pat, sizeof pat, "%s", e->wild);
                char nm[20]; snprintf(nm, sizeof nm, "%s%s", sn, strchr(sn, '.') ? "" : ".");
                size_t pl = strlen(pat);
                if (pl > 2 && !strcmp(pat + pl - 2, ".*")) { }   /* NAME.* also matches NAME */
                if (fnmatch(pat, nm, FNM_CASEFOLD) && fnmatch(pat, sn, FNM_CASEFOLD)) continue;
            }
            {   char hp[1024]; struct stat st2; snprintf(hp, sizeof hp, "%s/%s", host, de2->d_name);
                if (!stat(hp, &st2) && !isdot) {
                    if (S_ISDIR(st2.st_mode) && (e->filter & 0x40)) continue;
                    if (!S_ISDIR(st2.st_mode) && (e->filter & 0x80)) continue;
                } }
            e->names = realloc(e->names, (e->n + 1) * sizeof *e->names);
            e->names[e->n++] = strdup(de2->d_name);
        }
        closedir(d);
        /* unsorted, as in a FAT directory: here, reverse name order, so a
           listing that needs sorting shows it */
        qsort(e->names, e->n, sizeof *e->names, esx_cmp);
        for (int i = 0; i < e->n / 2; i++) { char *t = e->names[i]; e->names[i] = e->names[e->n - 1 - i]; e->names[e->n - 1 - i] = t; }
        z->a = slot + 1;
        break; }
    case 0xa4: {                                            /* F_READDIR, short names */
        if (h < 1 || h > 16 || !esxh[h - 1].dir) { err = 13; break; }
        EsxH *e = &esxh[h - 1];
        if (e->pos >= e->n) { z->a = 0; break; }
        const char *n = e->names[e->pos++];
        struct stat st;
        snprintf(host, sizeof host, "%s/%s", e->path, n);
        stat(host, &st);
        char sn[16]; esx_short(n, sn);
        uint16_t a = z->ix;
        mwr(m, a++, S_ISDIR(st.st_mode) ? 0x10 : 0x20);
        for (char *p = sn; *p; p++) mwr(m, a++, *p);
        mwr(m, a++, 0);
        for (int i = 0; i < 4; i++) mwr(m, a++, 0);
        for (int i = 0; i < 4; i++) mwr(m, a++, (uint8_t)(st.st_size >> (8 * i)));
        z->a = 1;
        break; }
    case 0xa8: {                                            /* F_GETCWD */
        uint16_t a = z->ix;
        for (char *p = esx_cwd; *p; p++) mwr(m, a++, *p);
        mwr(m, a, 0);
        break; }
    case 0xa9: {                                            /* F_CHDIR */
        esx_str(m, z->ix, name, sizeof name);
        struct stat st;
        if (!esx_path(name, host, &ex) || !ex || stat(host, &st) || !S_ISDIR(st.st_mode)) { err = 5; break; }
        if (strlen(host) <= strlen(esx_root)) strcpy(esx_cwd, "/");
        else snprintf(esx_cwd, sizeof esx_cwd, "%s/", host + strlen(esx_root));
        break; }
    case 0xad: {                                            /* F_UNLINK */
        esx_str(m, z->ix, name, sizeof name);
        if (!esx_path(name, host, &ex) || !ex) { err = 5; break; }
        if (unlink(host)) err = 8;
        fprintf(stderr, "ESX unlink %s\n", name);
        break; }
    case 0xb0: {                                            /* F_RENAME */
        char n2[512];
        esx_str(m, z->ix, name, sizeof name);
        esx_str(m, de, n2, sizeof n2);
        if (!esx_path(name, host, &ex) || !ex) { err = 5; break; }
        if (!esx_path(n2, host2, &ex)) { err = 5; break; }
        if (ex) { err = 18; break; }
        if (rename(host, host2)) err = 8;
        fprintf(stderr, "ESX rename %s %s\n", name, n2);
        break; }
    case 0xb1: z->b = 0; z->c = 1; z->d = 0; z->e = 0; break;   /* F_GETFREE: 32MB */
    case 0x8e: {                                            /* M_GETDATE */
        if (rtc_base < 0) { z->b = z->c = z->d = z->e = 0; z->f |= 1; return; }   /* no RTC */
        time_t t = (time_t)(rtc_base + (long long)(m->frame / 50));   /* 50 frames a second */
        struct tm tm; gmtime_r(&t, &tm);
        bc = (uint16_t)((tm.tm_year - 80) << 9 | (tm.tm_mon + 1) << 5 | tm.tm_mday);
        de = (uint16_t)(tm.tm_hour << 11 | tm.tm_min << 5 | tm.tm_sec / 2);
        z->b = bc >> 8; z->c = bc; z->d = de >> 8; z->e = de;
        z->h = tm.tm_sec; z->l = 0xff;
        break; }
    default: err = 22; fprintf(stderr, "ESX call %02x not emulated\n", fn);
    }
    if (err) { z->a = err; z->f |= 1; fprintf(stderr, "ESX call %02x: error %d\n", fn, err); } else z->f &= ~1;
}

/* ---- keyboard script ---- */
typedef struct { int row, bit; } K;
static int zxkey(char ch, K *k, int *n) {
    static const char *rows[8] = { "\001zxcv", "asdfg", "qwert", "12345", "09876", "poiuy", "\nlkjh", " \002mnb" };
    const char *sym = "\"p:z;o,n.m=l+k-j*b/v(8)9<r>t?c!1$4%5#3&6'7_0@2^h|s\\d{f}g[y]u";
    *n = 0;
    char c = ch;
    if (c == 27) { k[0] = (K){0, 0}; k[1] = (K){7, 0}; *n = 2; return 1; }   /* CAPS SHIFT + SPACE (BREAK) */
    if (c >= 'A' && c <= 'Z') { k[(*n)++] = (K){0, 0}; c += 32; }
    for (int i = 0; sym[i]; i += 2) if (sym[i] == c) { k[(*n)++] = (K){7, 1}; c = sym[i + 1]; break; }
    for (int r = 0; r < 8; r++) for (int b = 0; b < 5; b++) if (rows[r][b] == c) { k[(*n)++] = (K){r, b}; return 1; }
    return 0;
}
typedef struct { int frame; char *text; int down, gap, start; } Typing;
/* Frames between key presses: gap, plus this after ENTER (the line is run) */
#define ENTER_EXTRA 22

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: nexemu file.nex [-f frames] [-t F:text] [-s F:file] [-T]\n"); return 1; }
    static M m;
    memset(&m, 0, sizeof m);
    int frames = 200, trace = 0, tstart = 0, prof = 0;
    static uint32_t phist[256][65536 >> 2];
    static long linehist[512];
    int diprof = 0, di_pc = 0, di_line = 0; uint64_t di_start = 0;
    long itrace = 0, icount = 0, ints_ok = 0, ints_lost = 0, ints_again = 0, pchits = 0; int pccount = -1;
    Typing typ[64]; int ntyp = 0; int kdown = 3, kgap = 6;
    struct { int frame; char *file; } shots[1024], rshots[64]; int nshots = 0, nrshots = 0;
    for (int i = 2; i < argc; i++) {
        if (!strcmp(argv[i], "-f")) frames = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-T")) trace = 1;
        else if (!strcmp(argv[i], "-m")) npages = atoi(argv[++i]) == 1 ? 96 : PAGES;   /* -m 1: 1MB Next */
        else if (!strcmp(argv[i], "-H")) esx_root = argv[++i];
        else if (!strcmp(argv[i], "-d")) {   /* RTC: "YYYY-MM-DD hh:mm:ss" at frame 0 */
            struct tm tm = {0};
            if (sscanf(argv[++i], "%d-%d-%d %d:%d:%d", &tm.tm_year, &tm.tm_mon, &tm.tm_mday, &tm.tm_hour, &tm.tm_min, &tm.tm_sec) != 6) { fprintf(stderr, "-d: YYYY-MM-DD hh:mm:ss\n"); return 1; }
            tm.tm_year -= 1900; tm.tm_mon -= 1;
            rtc_base = (long long)timegm(&tm);
        }
        else if (!strcmp(argv[i], "-c")) snprintf(esx_cwd, sizeof esx_cwd, "%s", argv[++i]);
        else if (!strcmp(argv[i], "-N")) tracen = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-S")) tstart = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-P")) prof = 1;
        else if (!strcmp(argv[i], "-D")) diprof = 1;
        else if (!strcmp(argv[i], "-C")) pccount = strtol(argv[++i], 0, 16);
        else if (!strcmp(argv[i], "-Z")) stopzero = 1;
        else if (!strcmp(argv[i], "-R")) ram_pc_ok = 1;
        else if (!strcmp(argv[i], "-A")) { aylog = fopen(argv[++i], "w"); if (!aylog) { perror(argv[i]); return 1; } }
        else if (!strcmp(argv[i], "-B")) bpaddr = strtol(argv[++i], 0, 16);
        else if (!strcmp(argv[i], "-E")) eitrace = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-L")) LINE_T = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-q")) { char *s = argv[++i]; qaddr = strtol(s, &s, 0); if (*s == ',') qval = strtol(s + 1, &s, 0); if (*s == ',') qextra = atoi(s + 1); }
        else if (!strcmp(argv[i], "-X")) pwatch = strtol(argv[++i], 0, 0);
        else if (!strcmp(argv[i], "-W")) watch = strtol(argv[++i], 0, 16);
        else if (!strcmp(argv[i], "-I")) itrace = atol(argv[++i]);
        else if (!strcmp(argv[i], "-k")) { char *s = argv[++i]; kdown = atoi(s); char *c = strchr(s, ','); if (c) kgap = atoi(c + 1); }
        else if (!strcmp(argv[i], "-48")) { timing_48 = 1; FRAME_LINES = 312; LINE_T = 1792; }
        else if (!strcmp(argv[i], "-p")) pulse_t = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-t")) { char *s = argv[++i]; char *c = strchr(s, ':'); typ[ntyp].frame = atoi(s); typ[ntyp].text = strdup(c + 1); typ[ntyp].down = kdown; typ[ntyp].gap = kgap;
            /* unescape \n */
            char *o = typ[ntyp].text, *p = typ[ntyp].text; while (*p) { if (p[0] == '\\' && p[1] == 'n') { *o++ = '\n'; p += 2; } else if (p[0] == '\\' && p[1] == 'e') { *o++ = 27; p += 2; } else if (p[0] == '\\' && p[1] == 'N') { *o++ = 14; p += 2; } else if (p[0] == '\\' && p[1] == 'G') { *o++ = 15; p += 2; } else if (p[0] == '\\' && p[1] == 'I') { *o++ = 16; p += 2; } else *o++ = *p++; } *o = 0; ntyp++; }
        else if (!strcmp(argv[i], "-s") && argv[i + 1][0] == '+') { char *s = argv[++i]; rshots[nrshots].frame = atoi(s + 1); rshots[nrshots].file = strchr(s, ':') + 1; nrshots++; }
        else if (!strcmp(argv[i], "-s")) { char *s = argv[++i]; char *c = strchr(s, ':'); shots[nshots].frame = atoi(s); shots[nshots].file = c + 1; nshots++; }
    }
    LINE_T28 = LINE_T;
    m.nr[0x07] = 3;
    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror(argv[1]); return 1; }
    uint8_t hdr[512];
    if (fread(hdr, 1, 512, f) != 512 || memcmp(hdr, "Next", 4)) { fprintf(stderr, "not a NEX file\n"); return 1; }
    int order[112]; int no = 0;
    order[no++] = 5; order[no++] = 2; order[no++] = 0; order[no++] = 1; order[no++] = 3; order[no++] = 4;
    for (int b = 6; b < 112; b++) order[no++] = b;
    if (hdr[10]) { fprintf(stderr, "loading screens not supported\n"); }
    for (int i = 0; i < no; i++) {
        int b = order[i];
        if (hdr[18 + b]) {
            if (fread(&m.ram[b * 16384], 1, 16384, f) != 16384) { fprintf(stderr, "short NEX file at bank %d\n", b); return 1; }
        }
    }
    fclose(f);
    for (int i = 0; i < 8; i++) m.keys[i] = 0x1f;
    m.nr[0x50] = 0xff; m.nr[0x51] = 0xff; m.nr[0x52] = 10; m.nr[0x53] = 11; m.nr[0x54] = 4; m.nr[0x55] = 5; m.nr[0x56] = 0; m.nr[0x57] = 1;
    m.nr[0x06] = 0x18;   /* as NextZXOS may leave it: both button NMIs enabled */
    m.nr[0x12] = 8; m.nr[0x13] = 11; m.nr[0x14] = 0xe3; m.nr[0x22] = 0;
    m.clip[0] = 0; m.clip[1] = 159; m.clip[2] = 0; m.clip[3] = 255;
    z80 *z = &m.cpu;
    z->ctx = &m; z->rd = mrd; z->wr = mwr; z->in = pin; z->out = pout; z->nextreg = nrw;
    z80_reset(z);
    z->pc = hdr[14] | hdr[15] << 8;
    z->sp = hdr[12] | hdr[13] << 8;

    /* typing entries run one after another: each starts at its frame or when
       the previous one has finished, whichever is later */
    for (int i = 0, end = 0; i < ntyp; i++) {
        typ[i].start = typ[i].frame > end ? typ[i].frame : end;
        end = typ[i].start;
        for (char *p = typ[i].text; *p; p++) if (*p < 14 || *p > 16) end += typ[i].gap + (*p == '\n' ? ENTER_EXTRA : 0);
    }
    int si = 0;
    while (m.frame < (uint64_t)frames) {
        m.pchist[m.pch & 4095] = z->pc; m.pcslot[m.pch & 4095] = m.nr[0x50 + (z->pc >> 13)]; m.pch++;
        if (icount < itrace && (int)m.frame >= tstart) { fprintf(stderr, "%04x[%d] A=%02x F=%02x BC=%02x%02x DE=%02x%02x HL=%02x%02x SP=%04x IX=%04x\n", z->pc, m.nr[0x50 + (z->pc >> 13)], z->a, z->f, z->b, z->c, z->d, z->e, z->h, z->l, z->sp, z->ix); icount++; }
        if (z->pc == pccount) pchits++;
        if (diprof && (int)m.frame >= tstart) {
            uint64_t now = (m.frame * FRAME_LINES + m.line) * LINE_T + m.tline + 1;
            if (z->iff1 == 0 && di_start == 0) { di_start = now; di_pc = z->pc; di_line = m.line; }
            else if (z->iff1 && di_start) { long d = (long)(now - di_start); if (d > 4000) fprintf(stderr, "DI %ld T from pc %04x line %d\n", d, di_pc, di_line); di_start = 0; }
        }
        if (z->pc == bpaddr && (int)m.frame >= eitrace) fprintf(stderr, "BP %04x[%d] f=%llu line=%d AF=%02x%02x BC=%02x%02x DE=%02x%02x HL=%02x%02x SP=%04x (sp)=%02x%02x %02x%02x %02x%02x %02x%02x\n", z->pc, m.nr[0x50 + (z->pc >> 13)], (unsigned long long)m.frame, m.line, z->a, z->f, z->b, z->c, z->d, z->e, z->h, z->l, z->sp, mrd(&m, z->sp + 1), mrd(&m, z->sp), mrd(&m, z->sp + 3), mrd(&m, z->sp + 2), mrd(&m, z->sp + 5), mrd(&m, z->sp + 4), mrd(&m, z->sp + 7), mrd(&m, z->sp + 6));
        if (stopzero && mmu_bad) { crashed = 1; break; }
        if (z->pc == 0x0008 && m.nr[0x50] == 0xff && (m.nr[0x0a] & 0x10)) {   /* esxDOS: RST $08 ; DEFB fn */
            uint16_t ret = mrd(&m, z->sp) | mrd(&m, z->sp + 1) << 8;
            uint8_t fn = mrd(&m, ret);
            if (esx_root) esx_call(&m, fn); else { z->a = 14; z->f |= 1; }   /* no SD card: no such device */
            z->sp += 2; z->pc = ret + 1;
            continue;
        }
        if (stopzero && !ram_pc_ok && m.frame > 10 && !(z->pc >= 0x4000 && z->pc < 0x6000 && m.nr[0x52] == 10) && ((z->pc >= 0x4000 && z->pc < 0xab00) || (z->pc >= 0x40 && z->pc < 0x4000 && m.nr[0x50] == 32))) { fprintf(stderr, "PC in RAM %04x at frame %llu line %d\n", z->pc, (unsigned long long)m.frame, m.line); crashed = 1; break; }
        if (stopzero && z->pc == 0 && m.frame > 10) { fprintf(stderr, "PC=0 at frame %llu line %d\n", (unsigned long long)m.frame, m.line); crashed = 1; break; }
        int previff = z->iff1; uint16_t prevpc = z->pc; uint8_t prevpg = m.nr[0x50 + (z->pc >> 13)];
        int t = z80_step(z);
        if (prof && (int)m.frame >= tstart) phist[prevpg][prevpc >> 2] += t;   /* T-states */
        if (eitrace && (int)m.frame >= eitrace && !previff && z->iff1) fprintf(stderr, "EI at %04x[%d] f=%llu line=%d sp=%04x\n", prevpc, prevpg, (unsigned long long)m.frame, m.line, z->sp);
        if (m.intpend > 0) {
            /* INT is a fixed-length pulse that the acknowledge does not
               clear (zxnext.vhd: 32/36 CPU cycles) */
            uint16_t ipc = z->pc; uint16_t isp = z->sp;
            int ti2 = z80_int(z);
            if (ti2 && eitrace && (int)m.frame >= eitrace) fprintf(stderr, "INT at %04x[%d] sp=%04x line=%d%s\n", ipc, m.nr[0x50 + (ipc >> 13)], isp, m.line, m.intacc ? " (again)" : "");
            if (ti2) { if (!m.intacc) ints_ok++; else ints_again++; m.intacc = 1; t += ti2; }
            m.intpend -= t;
            if (m.intpend <= 0 && !m.intacc) ints_lost++;
        }
        m.tline += t;
        {   /* line interrupt: 'before the line is drawn', i.e. at pixel clock
               255 of the previous line (zxula_timing.vhd) */
            int lt = ((m.nr[0x22] & 1) << 8) | m.nr[0x23];
            int trig = lt == 0 ? FRAME_LINES - 1 : lt - 1;
            if ((m.nr[0x22] & 2) && !m.lifired && m.line == trig && m.tline >= (255 * 4 * LINE_T) / LINE_T28) {
                m.lifired = 1; m.intpend = pulse_t; m.intacc = 0; m.intstatus |= 2; linehist[lt & 511]++;
            }
        }
        while (m.tline >= LINE_T) {
            m.tline -= LINE_T;
            m.line++;
            if (m.line >= FRAME_LINES) {
                m.line = 0;
                m.frame++;
                /* keyboard script, per frame */
                /* each character is held for 'down' frames from its press
                   frame; with down > gap, presses overlap as in fast typing */
                for (int r = 0; r < 8; r++) m.keys[r] = 0x1f;
                m.buttons = 0; m.ext1 = 0;
                for (int i = 0; i < ntyp; i++) {
                    int f = typ[i].start, fr = (int)m.frame;
                    for (char *p = typ[i].text; *p && f <= fr; p++) {
                        if (*p == 14) { m.buttons ^= 1; continue; }   /* NMI button press/release */
                        if (*p == 15) { m.ext1 ^= 4; continue; }      /* GRAPH press/release */
                        if (*p == 16) { m.ext1 ^= 16; continue; }     /* INV VIDEO press/release */
                        if (fr < f + typ[i].down) {
                            K k[3]; int n;
                            if (zxkey(*p, k, &n)) for (int j = 0; j < n; j++) m.keys[k[j].row] &= ~(1 << k[j].bit);
                        }
                        f += typ[i].gap + (*p == '\n' ? ENTER_EXTRA : 0);
                    }
                }
                while (si < nshots && (int)m.frame >= shots[si].frame) { shot(&m, shots[si].file); si++; }
                if (qaddr >= 0 && qframe < 0 && m.ram[qaddr] == qval) { qframe = (int)m.frame; frames = qframe + qextra; }
                for (int r = 0; qframe >= 0 && r < nrshots; r++) if ((int)m.frame == qframe + rshots[r].frame) shot(&m, rshots[r].file);
            }
            m.lifired = 0;
            if (m.line == 0 && (m.nr[0x62] & 0xc0) == 0xc0) m.cop_pc = 0;   /* mode 11: restart each frame */
            while (m.nr[0x62] & 0xc0) {   /* copper: WAITs on the line only (hpos is taken as 0) */
                uint16_t ins = m.cop[m.cop_pc & 1023];
                if (ins == 0xffff) break;
                if (ins & 0x8000) { if ((ins & 0x1ff) != m.line) break; m.cop_pc++; }
                else { nrw(&m, (ins >> 8) & 0x7f, ins & 0xff); m.cop_pc++; }
                if (m.cop_pc >= 1024) break;
            }
            if (!(m.nr[0x22] & 4) && m.line == 0) { m.intpend = pulse_t; m.intacc = 0; m.intstatus |= 1; }
        }
    }
    while (si < nshots) { shot(&m, shots[si].file); si++; }
    fprintf(stderr, "frames=%llu PC=%04x SP=%04x AF=%02x%02x BC=%02x%02x DE=%02x%02x HL=%02x%02x IX=%04x IY=%04x IFF=%d IM=%d MMU=",
            (unsigned long long)m.frame, z->pc, z->sp, z->a, z->f, z->b, z->c, z->d, z->e, z->h, z->l, z->ix, z->iy, z->iff1, z->im);
    for (int i = 0; i < 8; i++) fprintf(stderr, "%d%c", m.nr[0x50 + i], i < 7 ? ',' : '\n');
    fprintf(stderr, "interrupts: %ld taken, %ld lost, %ld taken twice\n", ints_ok, ints_lost, ints_again);
    fprintf(stderr, "NR06=%02x\n", m.nr[0x06]);
    if (esx_calls) fprintf(stderr, "esxDOS calls: %ld\n", esx_calls);
    for (int i = 0; i < 512; i++) if (linehist[i]) fprintf(stderr, "line %d: %ld\n", i, linehist[i]);
    if (pccount >= 0) fprintf(stderr, "PC %04x reached %ld times\n", pccount, pchits);
    if (prof) {   /* top 400 4-byte buckets, by T-states spent */
        for (int k = 0; k < 400; k++) {
            uint32_t best = 0; int bp = 0, ba = 0;
            for (int pg = 0; pg < 256; pg++) for (int a = 0; a < 16384; a++) if (phist[pg][a] > best) { best = phist[pg][a]; bp = pg; ba = a; }
            if (!best) break;
            fprintf(stderr, "%04x[%d] %u\n", ba << 2, bp, best); phist[bp][ba] = 0;
        }
    }
    if (trace) {
        for (int i = tracen; i > 0; i--) { int j = (m.pch - i) & 4095; fprintf(stderr, "%04x[%d] ", m.pchist[j], m.pcslot[j]); if (i % 8 == 1) fprintf(stderr, "\n"); }
    }
    return crashed ? 2 : 0;
}
