/* nexemu - tiny headless ZX Spectrum Next model for testing locobasic.nex
 *
 * Only what this project uses: Z80 + NEXTREG, MMU slots, Layer 2 640x256x4
 * (palette, Y scroll, clip, write-paging for 0-16K), line/ULA interrupts,
 * 8x5 keyboard, AY register writes. No ROMs, no ULA screen, no DivMMC.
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
 *   -q A,V[,F]      quit F frames (default 10) after physical RAM byte A
 *                   (page*8192+offset) first holds V; screenshots still due
 *                   are taken at the end; -s +R:file is R frames after it
 *   -T              print the last PCs and registers at exit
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

#define PAGES 224
static int LINE_T = 1824;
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
    uint8_t ayreg, ay[16];
    uint16_t l2pal[256];      /* 9-bit */
    uint16_t ulapal[256];
    uint8_t pal_first_done, pal_first;
    int clip_idx;
    uint8_t clip[4];
    uint16_t pchist[4096];
    uint8_t pcslot[4096];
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
static int crashed = 0;      /* -Z stopped the run: exit status 2 */
static int ram_pc_ok = 0;   /* -R: running code in CPC RAM is allowed (CALL tests) */
static int stopzero = 0, mmu_bad = 0, tracen = 64, eitrace = 0, bpaddr = -1;   /* -Z: stop when PC reaches 0 after boot */
static long pwatch = -1;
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
    if (pg >= PAGES) return;
    if (pwatch >= 0 && pg * 8192 + (a & 0x1fff) == pwatch)
        fprintf(stderr, "P %d:%04x=%02x at %04x pc=%04x[%d] sp=%04x f=%llu line=%d drv[1f..2b]=%02x%02x %02x %02x %02x %02x %02x %02x %02x%02x stk=%02x%02x %02x%02x %02x%02x %02x%02x %02x%02x %02x%02x %02x%02x %02x%02x\n", pg, a & 0x1fff, v, a, m->cpu.pc, m->nr[0x50 + (m->cpu.pc >> 13)], m->cpu.sp, (unsigned long long)m->frame, m->line, m->ram[52*8192+0x20], m->ram[52*8192+0x1f], m->ram[52*8192+0x21], m->ram[52*8192+0x22], m->ram[52*8192+0x23], m->ram[52*8192+0x24], m->ram[52*8192+0x25], m->ram[52*8192+0x27], m->ram[52*8192+0x29], m->ram[52*8192+0x28], mrd(m, m->cpu.sp+1), mrd(m, m->cpu.sp), mrd(m, m->cpu.sp+3), mrd(m, m->cpu.sp+2), mrd(m, m->cpu.sp+5), mrd(m, m->cpu.sp+4), mrd(m, m->cpu.sp+7), mrd(m, m->cpu.sp+6), mrd(m, m->cpu.sp+9), mrd(m, m->cpu.sp+8), mrd(m, m->cpu.sp+11), mrd(m, m->cpu.sp+10), mrd(m, m->cpu.sp+13), mrd(m, m->cpu.sp+12), mrd(m, m->cpu.sp+15), mrd(m, m->cpu.sp+14));
    m->ram[pg * 8192 + (a & 0x1fff)] = v;
}
static void nrw(void *c, uint8_t r, uint8_t v) {
    M *m = c;
    if (r >= 0x50 && r <= 0x57 && m->frame > 10 && (v < 16 || v >= 64)) fprintf(stderr, "MMU%d=%d pc=%04x[%d] sp=%04x f=%llu line=%d\n", r - 0x50, v, m->cpu.pc, m->nr[0x50 + (m->cpu.pc >> 13)], m->cpu.sp, (unsigned long long)m->frame, m->line), mmu_bad = 1;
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
    case 0xc8: m->intstatus &= ~v; return;
    }
    if (r != 0x18) m->nr[r] = v;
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
    size_t fl = strlen(fn);
    if (fl > 4 && !strcmp(fn + fl - 4, ".ram")) {   /* memory dump: all pages, then the 256 NEXTREGs */
        fwrite(m->ram, 1, sizeof m->ram, f);
        fwrite(m->nr, 1, sizeof m->nr, f);
        for (int i = 0; i < 256; i++) { uint8_t c[2] = { m->l2pal[i] & 0xff, m->l2pal[i] >> 8 }; fwrite(c, 1, 2, f); }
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
        else if (!strcmp(argv[i], "-N")) tracen = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-S")) tstart = atoi(argv[++i]);
        else if (!strcmp(argv[i], "-P")) prof = 1;
        else if (!strcmp(argv[i], "-D")) diprof = 1;
        else if (!strcmp(argv[i], "-C")) pccount = strtol(argv[++i], 0, 16);
        else if (!strcmp(argv[i], "-Z")) stopzero = 1;
        else if (!strcmp(argv[i], "-R")) ram_pc_ok = 1;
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
        if (prof && (int)m.frame >= tstart) phist[m.nr[0x50 + (z->pc >> 13)]][z->pc >> 2]++;
        if (icount < itrace && (int)m.frame >= tstart) { fprintf(stderr, "%04x[%d] A=%02x F=%02x BC=%02x%02x DE=%02x%02x HL=%02x%02x SP=%04x IX=%04x\n", z->pc, m.nr[0x50 + (z->pc >> 13)], z->a, z->f, z->b, z->c, z->d, z->e, z->h, z->l, z->sp, z->ix); icount++; }
        if (z->pc == pccount) pchits++;
        if (diprof && (int)m.frame >= tstart) {
            uint64_t now = (m.frame * FRAME_LINES + m.line) * LINE_T + m.tline + 1;
            if (z->iff1 == 0 && di_start == 0) { di_start = now; di_pc = z->pc; di_line = m.line; }
            else if (z->iff1 && di_start) { long d = (long)(now - di_start); if (d > 4000) fprintf(stderr, "DI %ld T from pc %04x line %d\n", d, di_pc, di_line); di_start = 0; }
        }
        if (z->pc == bpaddr && (int)m.frame >= eitrace) fprintf(stderr, "BP %04x[%d] f=%llu line=%d AF=%02x%02x BC=%02x%02x DE=%02x%02x HL=%02x%02x SP=%04x (sp)=%02x%02x %02x%02x %02x%02x %02x%02x\n", z->pc, m.nr[0x50 + (z->pc >> 13)], (unsigned long long)m.frame, m.line, z->a, z->f, z->b, z->c, z->d, z->e, z->h, z->l, z->sp, mrd(&m, z->sp + 1), mrd(&m, z->sp), mrd(&m, z->sp + 3), mrd(&m, z->sp + 2), mrd(&m, z->sp + 5), mrd(&m, z->sp + 4), mrd(&m, z->sp + 7), mrd(&m, z->sp + 6));
        if (stopzero && mmu_bad) { crashed = 1; break; }
        if (stopzero && !ram_pc_ok && m.frame > 10 && ((z->pc >= 0x4000 && z->pc < 0xab00) || (z->pc >= 0x40 && z->pc < 0x4000 && m.nr[0x50] == 32))) { fprintf(stderr, "PC in RAM %04x at frame %llu line %d\n", z->pc, (unsigned long long)m.frame, m.line); crashed = 1; break; }
        if (stopzero && z->pc == 0 && m.frame > 10) { fprintf(stderr, "PC=0 at frame %llu line %d\n", (unsigned long long)m.frame, m.line); crashed = 1; break; }
        int previff = z->iff1; uint16_t prevpc = z->pc; uint8_t prevpg = m.nr[0x50 + (z->pc >> 13)];
        int t = z80_step(z);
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
            if ((m.nr[0x22] & 2) && !m.lifired && m.line == trig && m.tline >= 255 * 4) {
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
            if (!(m.nr[0x22] & 4) && m.line == 0) { m.intpend = pulse_t; m.intacc = 0; m.intstatus |= 1; }
        }
    }
    while (si < nshots) { shot(&m, shots[si].file); si++; }
    fprintf(stderr, "frames=%llu PC=%04x SP=%04x AF=%02x%02x BC=%02x%02x DE=%02x%02x HL=%02x%02x IX=%04x IY=%04x IFF=%d IM=%d MMU=",
            (unsigned long long)m.frame, z->pc, z->sp, z->a, z->f, z->b, z->c, z->d, z->e, z->h, z->l, z->ix, z->iy, z->iff1, z->im);
    for (int i = 0; i < 8; i++) fprintf(stderr, "%d%c", m.nr[0x50 + i], i < 7 ? ',' : '\n');
    fprintf(stderr, "interrupts: %ld taken, %ld lost, %ld taken twice\n", ints_ok, ints_lost, ints_again);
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
        for (int i = tracen; i > 0; i--) { int j = (m.pch - i) & 4095; fprintf(stderr, "%04x[%d] ", m.pchist[j], m.pcslot[j]); if (i % 8 == 1) fprintf(stderr, "\n"); }
    }
    return crashed ? 2 : 0;
}
