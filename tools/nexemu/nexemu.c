/* nexemu - tiny headless ZX Spectrum Next model for testing locobasic.nex
 *
 * Only what this project uses: Z80 + NEXTREG, MMU slots, Layer 2 640x256x4
 * (palette, Y scroll, clip, write-paging for 0-16K), line/ULA interrupts,
 * 8x5 keyboard, AY register writes. No ROMs, no ULA screen, no DivMMC.
 *
 * usage: nexemu file.nex [options]
 *   -f N            run N frames (default 200)
 *   -t F:text       type text starting at frame F (\n = ENTER, \e = BREAK,
 *                   \N = press/release the NMI button, held across keys)
 *   -s F:file.ppm   save a screenshot after frame F
 *   -T              print the last PCs and registers at exit
 */
#include "z80.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define PAGES 224
#define LINE_T 1824
#define FRAME_LINES 312

typedef struct {
    z80 cpu;
    uint8_t ram[PAGES * 8192];
    uint8_t nr[256];
    uint8_t nrsel, p123b, border;
    uint8_t keys[8];          /* active low, bit per key, per half row */
    uint8_t buttons;          /* NR $10 bits 1-0: DRIVE, M1 (NMI) held */
    int line, tline;
    int intpend;
    uint8_t ayreg, ay[16];
    uint16_t l2pal[256];      /* 9-bit */
    uint16_t ulapal[256];
    uint8_t pal_first_done, pal_first;
    int clip_idx;
    uint8_t clip[4];
    uint16_t pchist[256];
    uint8_t pcslot[256];
    int pch;
    uint64_t frame;
} M;

static uint8_t mrd(void *c, uint16_t a) {
    M *m = c;
    uint8_t pg = m->nr[0x50 + (a >> 13)];
    if (pg >= PAGES) return 0xff;
    return m->ram[pg * 8192 + (a & 0x1fff)];
}
static int watch = -1;
static void mwr(void *c, uint16_t a, uint8_t v) {
    M *m = c;
    if (a == watch || a == watch + 1) fprintf(stderr, "W %04x=%02x pc=%04x[%d] f=%llu\n", a, v, m->cpu.pc, m->nr[0x50 + (m->cpu.pc >> 13)], (unsigned long long)m->frame);
    if ((m->p123b & 1) && a < 0x4000 && (m->p123b & 0xc0) == 0) {
        int bank = (m->p123b & 8) ? m->nr[0x13] : m->nr[0x12];
        m->ram[bank * 16384 + a] = v;
        return;
    }
    uint8_t pg = m->nr[0x50 + (a >> 13)];
    if (pg >= PAGES) return;
    m->ram[pg * 8192 + (a & 0x1fff)] = v;
}
static void nrw(void *c, uint8_t r, uint8_t v) {
    M *m = c;
    switch (r) {
    case 0x18: m->clip[m->clip_idx & 3] = v; m->clip_idx = (m->clip_idx + 1) & 3; break;
    case 0x1c: if (v & 1) m->clip_idx = 0; break;
    case 0x41: {
        int pal = (m->nr[0x43] >> 4) & 7;
        if (pal == 1) m->l2pal[m->nr[0x40]] = (v << 1) | ((v & 2) ? 1 : 0) | (v & 1);
        if (pal == 0) m->ulapal[m->nr[0x40]] = (v << 1) | ((v & 2) ? 1 : 0) | (v & 1);
        if (!(m->nr[0x43] & 0x80)) m->nr[0x40]++;
        break; }
    case 0x44: {
        int pal = (m->nr[0x43] >> 4) & 7;
        if (!m->pal_first_done) { m->pal_first = v; m->pal_first_done = 1; }
        else {
            if (pal == 1) m->l2pal[m->nr[0x40]] = (m->pal_first << 1) | (v & 1);
            if (pal == 0) m->ulapal[m->nr[0x40]] = (m->pal_first << 1) | (v & 1);
            m->pal_first_done = 0;
            if (!(m->nr[0x43] & 0x80)) m->nr[0x40]++;
        }
        break; }
    case 0x40: m->pal_first_done = 0; break;
    }
    if (r != 0x18) m->nr[r] = v;
    if (r == 0x40) m->nr[0x40] = v;
}
static uint8_t nrr(M *m, uint8_t r) {
    switch (r) {
    case 0x1e: return m->line >> 8;
    case 0x1f: return m->line & 0xff;
    case 0x05: return m->nr[0x05] & ~4;   /* 50Hz */
    case 0xb0: case 0xb1: return 0;
    case 0x10: return m->buttons;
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
    if ((p & 0xc002) == 0xc000) { m->ayreg = v; return; }
    if ((p & 0xc002) == 0x8000) { m->ay[m->ayreg & 15] = v; return; }
    if ((p & 1) == 0) { m->border = v & 7; return; }
}

static int rgb(uint16_t c9, int *r, int *g, int *b) {
    *r = ((c9 >> 6) & 7) * 255 / 7;
    *g = ((c9 >> 3) & 7) * 255 / 7;
    *b = (c9 & 7) * 255 / 7;
    return 0;
}
static void shot(M *m, const char *fn) {
    FILE *f = fopen(fn, "wb");
    if (!f) { perror(fn); return; }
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
        fwrite(row, 1, sizeof row, f);
        fwrite(row, 1, sizeof row, f);
    }
    fclose(f);
}

/* ---- keyboard script ---- */
typedef struct { int row, bit; } K;
static int zxkey(char ch, K *k, int *n) {
    static const char *rows[8] = { "\001zxcv", "asdfg", "qwert", "12345", "09876", "poiuy", "\nlkjh", " \002mnb" };
    const char *sym = "\"p:z;o,n.m=l+k-j*b/v(8)9<r>t?c!1$4#3&6'7_0@2^h";
    *n = 0;
    char c = ch;
    if (c == 27) { k[0] = (K){0, 0}; k[1] = (K){7, 0}; *n = 2; return 1; }   /* CAPS SHIFT + SPACE (BREAK) */
    if (c >= 'A' && c <= 'Z') { k[(*n)++] = (K){0, 0}; c += 32; }
    for (int i = 0; sym[i]; i += 2) if (sym[i] == c) { k[(*n)++] = (K){7, 1}; c = sym[i + 1]; break; }
    for (int r = 0; r < 8; r++) for (int b = 0; b < 5; b++) if (rows[r][b] == c) { k[(*n)++] = (K){r, b}; return 1; }
    return 0;
}
typedef struct { int frame; char *text; } Typing;

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: nexemu file.nex [-f frames] [-t F:text] [-s F:file] [-T]\n"); return 1; }
    static M m;
    memset(&m, 0, sizeof m);
    int frames = 200, trace = 0, tstart = 0, prof = 0;
    static uint32_t phist[256][65536 >> 2];
    static long linehist[512];
    int diprof = 0, di_pc = 0, di_line = 0; uint64_t di_start = 0;
    long itrace = 0, icount = 0, ints_ok = 0, ints_lost = 0, pchits = 0; int pccount = -1;
    Typing typ[16]; int ntyp = 0;
    struct { int frame; char *file; } shots[32]; int nshots = 0;
    for (int i = 2; i < argc; i++) {
        if (!strcmp(argv[i], "-f")) frames = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-T")) trace = 1;
        else if (!strcmp(argv[i], "-S")) tstart = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-P")) prof = 1;
        else if (!strcmp(argv[i], "-D")) diprof = 1;
        else if (!strcmp(argv[i], "-C")) pccount = strtol(argv[++i], 0, 16);
        else if (!strcmp(argv[i], "-W")) watch = strtol(argv[++i], 0, 16);
        else if (!strcmp(argv[i], "-I")) itrace = atol(argv[++i]);
        else if (!strcmp(argv[i], "-t")) { char *s = argv[++i]; char *c = strchr(s, ':'); typ[ntyp].frame = atoi(s); typ[ntyp].text = strdup(c + 1);
            /* unescape \n */
            char *o = typ[ntyp].text, *p = typ[ntyp].text; while (*p) { if (p[0] == '\\' && p[1] == 'n') { *o++ = '\n'; p += 2; } else if (p[0] == '\\' && p[1] == 'e') { *o++ = 27; p += 2; } else if (p[0] == '\\' && p[1] == 'N') { *o++ = 14; p += 2; } else *o++ = *p++; } *o = 0; ntyp++; }
        else if (!strcmp(argv[i], "-s")) { char *s = argv[++i]; char *c = strchr(s, ':'); shots[nshots].frame = atoi(s); shots[nshots].file = c + 1; nshots++; }
    }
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

    int ti = 0; size_t tpos = 0; int tstate = 0, tcount = 0;
    int si = 0;
    while (m.frame < (uint64_t)frames) {
        m.pchist[m.pch & 255] = z->pc; m.pcslot[m.pch & 255] = m.nr[0x50 + (z->pc >> 13)]; m.pch++;
        if (prof && (int)m.frame >= tstart) phist[m.nr[0x50 + (z->pc >> 13)]][z->pc >> 2]++;
        if (icount < itrace && (int)m.frame >= tstart) { fprintf(stderr, "%04x[%d] A=%02x F=%02x BC=%02x%02x DE=%02x%02x HL=%02x%02x SP=%04x IX=%04x\n", z->pc, m.nr[0x50 + (z->pc >> 13)], z->a, z->f, z->b, z->c, z->d, z->e, z->h, z->l, z->sp, z->ix); icount++; }
        if (z->pc == pccount) pchits++;
        if (diprof && (int)m.frame >= tstart) {
            uint64_t now = (m.frame * FRAME_LINES + m.line) * LINE_T + m.tline + 1;
            if (z->iff1 == 0 && di_start == 0) { di_start = now; di_pc = z->pc; di_line = m.line; }
            else if (z->iff1 && di_start) { long d = (long)(now - di_start); if (d > 4000) fprintf(stderr, "DI %ld T from pc %04x line %d\n", d, di_pc, di_line); di_start = 0; }
        }
        int t = z80_step(z);
        if (m.intpend > 0) {
            int ti2 = z80_int(z);
            if (ti2) { m.intpend = 0; t += ti2; ints_ok++; }
            else { m.intpend -= t; if (m.intpend <= 0) ints_lost++; }
        }
        m.tline += t;
        while (m.tline >= LINE_T) {
            m.tline -= LINE_T;
            m.line++;
            if (m.line >= FRAME_LINES) {
                m.line = 0;
                m.frame++;
                /* keyboard script, per frame */
                for (int r = 0; r < 8; r++) m.keys[r] = 0x1f;
                if (ti < ntyp && (int)m.frame >= typ[ti].frame) {
                    char *s = typ[ti].text;
                    if (s[tpos] == 14) {      /* NMI button toggle, no key */
                        m.buttons ^= 1; tpos++; if (!s[tpos]) { ti++; tpos = 0; }
                    } else if (tstate == 0) { /* press */
                        K k[3]; int n;
                        if (zxkey(s[tpos], k, &n)) for (int j = 0; j < n; j++) m.keys[k[j].row] &= ~(1 << k[j].bit);
                        if (++tcount >= 3) { tcount = 0; tstate = 1; }
                    } else {
                        if (++tcount >= (s[tpos] == '\n' ? 25 : 3)) { tcount = 0; tstate = 0; tpos++; if (!s[tpos]) { ti++; tpos = 0; } }
                    }
                }
                while (si < nshots && (int)m.frame >= shots[si].frame) { shot(&m, shots[si].file); si++; }
            }
            int lt = ((m.nr[0x22] & 1) << 8) | m.nr[0x23];
            if ((m.nr[0x22] & 2) && m.line == lt) { m.intpend = 256; linehist[lt & 511]++; }
            if (!(m.nr[0x22] & 4) && m.line == 0) m.intpend = 256;
        }
    }
    while (si < nshots) { shot(&m, shots[si].file); si++; }
    fprintf(stderr, "frames=%llu PC=%04x SP=%04x AF=%02x%02x BC=%02x%02x DE=%02x%02x HL=%02x%02x IX=%04x IY=%04x IFF=%d IM=%d MMU=",
            (unsigned long long)m.frame, z->pc, z->sp, z->a, z->f, z->b, z->c, z->d, z->e, z->h, z->l, z->ix, z->iy, z->iff1, z->im);
    for (int i = 0; i < 8; i++) fprintf(stderr, "%d%c", m.nr[0x50 + i], i < 7 ? ',' : '\n');
    fprintf(stderr, "interrupts: %ld taken, %ld lost\n", ints_ok, ints_lost);
    fprintf(stderr, "NR06=%02x\n", m.nr[0x06]);
    for (int i = 0; i < 512; i++) if (linehist[i]) fprintf(stderr, "line %d: %ld\n", i, linehist[i]);
    if (pccount >= 0) fprintf(stderr, "PC %04x reached %ld times\n", pccount, pchits);
    if (prof) {   /* top 40 4-byte buckets */
        for (int k = 0; k < 40; k++) {
            uint32_t best = 0; int bp = 0, ba = 0;
            for (int pg = 0; pg < 256; pg++) for (int a = 0; a < 16384; a++) if (phist[pg][a] > best) { best = phist[pg][a]; bp = pg; ba = a; }
            if (!best) break;
            fprintf(stderr, "%04x[%d] %u\n", ba << 2, bp, best); phist[bp][ba] = 0;
        }
    }
    if (trace) {
        for (int i = 64; i > 0; i--) { int j = (m.pch - i) & 255; fprintf(stderr, "%04x[%d] ", m.pchist[j], m.pcslot[j]); if (i % 8 == 1) fprintf(stderr, "\n"); }
    }
    return 0;
}
