/* Minimal Z80 core for the headless test harness.
 *
 * Created with Claude Opus 5.5
 * Guided by Brett Hallen, Dec 2026
 *
 * Documented behaviour and flags (X/Y flags approximated). Z80N: NEXTREG only.
 * Timing is approximate (good enough for interrupt pacing). */
#include "z80.h"
#include <stdio.h>
#include <stdlib.h>

#define SF 0x80
#define ZF 0x40
#define YF 0x20
#define HF 0x10
#define XF 0x08
#define PF 0x04
#define NF 0x02
#define CF 0x01

static uint8_t szp[256], sz[256];
static int tables_done;
static void init_tables(void) {
    for (int i = 0; i < 256; i++) {
        int p = 0;
        for (int b = 0; b < 8; b++) p ^= (i >> b) & 1;
        sz[i] = (i & 0x80) | (i == 0 ? ZF : 0) | (i & (YF | XF));
        szp[i] = sz[i] | (p ? 0 : PF);
    }
    tables_done = 1;
}

#define RD(a) z->rd(z->ctx, (uint16_t)(a))
#define WR(a, v) z->wr(z->ctx, (uint16_t)(a), (uint8_t)(v))
#define BC ((uint16_t)(z->b << 8 | z->c))
#define DE ((uint16_t)(z->d << 8 | z->e))
#define HL ((uint16_t)(z->h << 8 | z->l))
#define SETBC(v) do { uint16_t _v = (v); z->b = _v >> 8; z->c = _v & 0xff; } while (0)
#define SETDE(v) do { uint16_t _v = (v); z->d = _v >> 8; z->e = _v & 0xff; } while (0)
#define SETHL(v) do { uint16_t _v = (v); z->h = _v >> 8; z->l = _v & 0xff; } while (0)

static uint8_t fetch(z80 *z) { uint8_t v = RD(z->pc); z->pc++; return v; }
static uint16_t fetch16(z80 *z) { uint8_t lo = fetch(z); uint8_t hi = fetch(z); return lo | hi << 8; }
static uint16_t rd16(z80 *z, uint16_t a) { return RD(a) | RD(a + 1) << 8; }
static void wr16(z80 *z, uint16_t a, uint16_t v) { WR(a, v & 0xff); WR(a + 1, v >> 8); }
static void push(z80 *z, uint16_t v) { z->sp -= 2; wr16(z, z->sp, v); }
static uint16_t pop(z80 *z) { uint16_t v = rd16(z, z->sp); z->sp += 2; return v; }

void z80_reset(z80 *z) {
    if (!tables_done) init_tables();
    z->pc = 0; z->sp = 0xffff; z->a = z->f = 0xff; z->iff1 = z->iff2 = 0; z->im = 0;
    z->i = z->r = 0; z->halted = 0; z->ei_delay = 0; z->cycles = 0;
}

/* ---- ALU ---- */
static void add8(z80 *z, uint8_t v, int carry) {
    int c = carry ? (z->f & CF) : 0;
    int r = z->a + v + c;
    uint8_t res = r;
    z->f = sz[res] | (r > 0xff ? CF : 0) | ((z->a ^ v ^ res) & HF) |
           (((z->a ^ ~v) & (z->a ^ res) & 0x80) ? PF : 0);
    z->a = res;
}
static void sub8(z80 *z, uint8_t v, int carry, int store) {
    int c = carry ? (z->f & CF) : 0;
    int r = z->a - v - c;
    uint8_t res = r;
    z->f = sz[res] | NF | (r < 0 ? CF : 0) | ((z->a ^ v ^ res) & HF) |
           (((z->a ^ v) & (z->a ^ res) & 0x80) ? PF : 0);
    if (!store) z->f = (z->f & ~(YF | XF)) | (v & (YF | XF));
    if (store) z->a = res;
}
static void and8(z80 *z, uint8_t v) { z->a &= v; z->f = szp[z->a] | HF; }
static void xor8(z80 *z, uint8_t v) { z->a ^= v; z->f = szp[z->a]; }
static void or8(z80 *z, uint8_t v) { z->a |= v; z->f = szp[z->a]; }
static void alu(z80 *z, int op, uint8_t v) {
    switch (op) {
    case 0: add8(z, v, 0); break; case 1: add8(z, v, 1); break;
    case 2: sub8(z, v, 0, 1); break; case 3: sub8(z, v, 1, 1); break;
    case 4: and8(z, v); break; case 5: xor8(z, v); break;
    case 6: or8(z, v); break; case 7: sub8(z, v, 0, 0); break;
    }
}
static uint8_t inc8(z80 *z, uint8_t v) {
    uint8_t r = v + 1;
    z->f = (z->f & CF) | sz[r] | ((v & 0xf) == 0xf ? HF : 0) | (v == 0x7f ? PF : 0);
    return r;
}
static uint8_t dec8(z80 *z, uint8_t v) {
    uint8_t r = v - 1;
    z->f = (z->f & CF) | sz[r] | NF | ((v & 0xf) == 0 ? HF : 0) | (v == 0x80 ? PF : 0);
    return r;
}
static uint16_t add16(z80 *z, uint16_t a, uint16_t b) {
    uint32_t r = a + b;
    z->f = (z->f & (SF | ZF | PF)) | ((r >> 8) & (YF | XF)) | (((a ^ b ^ r) >> 8) & HF) | (r > 0xffff ? CF : 0);
    return r;
}
static uint16_t adc16(z80 *z, uint16_t a, uint16_t b) {
    int c = z->f & CF;
    uint32_t r = a + b + c;
    uint16_t res = r;
    z->f = ((res >> 8) & (SF | YF | XF)) | (res == 0 ? ZF : 0) | (((a ^ b ^ r) >> 8) & HF) |
           (((a ^ ~b) & (a ^ res) & 0x8000) ? PF : 0) | (r > 0xffff ? CF : 0);
    return res;
}
static uint16_t sbc16(z80 *z, uint16_t a, uint16_t b) {
    int c = z->f & CF;
    int32_t r = a - b - c;
    uint16_t res = r;
    z->f = ((res >> 8) & (SF | YF | XF)) | (res == 0 ? ZF : 0) | (((a ^ b ^ res) >> 8) & HF) | NF |
           (((a ^ b) & (a ^ res) & 0x8000) ? PF : 0) | (r < 0 ? CF : 0);
    return res;
}
static uint8_t rot(z80 *z, int op, uint8_t v) {
    uint8_t r, c;
    switch (op) {
    case 0: c = v >> 7; r = v << 1 | c; break;                 /* RLC */
    case 1: c = v & 1; r = v >> 1 | c << 7; break;             /* RRC */
    case 2: c = v >> 7; r = v << 1 | (z->f & CF); break;       /* RL */
    case 3: c = v & 1; r = v >> 1 | (z->f & CF) << 7; break;   /* RR */
    case 4: c = v >> 7; r = v << 1; break;                     /* SLA */
    case 5: c = v & 1; r = (v >> 1) | (v & 0x80); break;       /* SRA */
    case 6: c = v >> 7; r = v << 1 | 1; break;                 /* SLL */
    default: c = v & 1; r = v >> 1; break;                     /* SRL */
    }
    z->f = szp[r] | c;
    return r;
}
static int cond(z80 *z, int y) {
    switch (y) {
    case 0: return !(z->f & ZF); case 1: return z->f & ZF;
    case 2: return !(z->f & CF); case 3: return z->f & CF;
    case 4: return !(z->f & PF); case 5: return z->f & PF;
    case 6: return !(z->f & SF); default: return z->f & SF;
    }
}

/* register access with index prefix: idx 0 = HL, 1 = IX, 2 = IY */
static uint8_t getr(z80 *z, int r, int idx, uint16_t addr) {
    switch (r) {
    case 0: return z->b; case 1: return z->c; case 2: return z->d; case 3: return z->e;
    case 4: return idx == 1 ? z->ix >> 8 : idx == 2 ? z->iy >> 8 : z->h;
    case 5: return idx == 1 ? z->ix & 0xff : idx == 2 ? z->iy & 0xff : z->l;
    case 6: return RD(addr);
    default: return z->a;
    }
}
static void setr(z80 *z, int r, int idx, uint16_t addr, uint8_t v) {
    switch (r) {
    case 0: z->b = v; break; case 1: z->c = v; break; case 2: z->d = v; break; case 3: z->e = v; break;
    case 4: if (idx == 1) z->ix = (z->ix & 0xff) | v << 8; else if (idx == 2) z->iy = (z->iy & 0xff) | v << 8; else z->h = v; break;
    case 5: if (idx == 1) z->ix = (z->ix & 0xff00) | v; else if (idx == 2) z->iy = (z->iy & 0xff00) | v; else z->l = v; break;
    case 6: WR(addr, v); break;
    default: z->a = v; break;
    }
}
static uint16_t getrp(z80 *z, int p, int idx) {
    switch (p) {
    case 0: return BC; case 1: return DE;
    case 2: return idx == 1 ? z->ix : idx == 2 ? z->iy : HL;
    default: return z->sp;
    }
}
static void setrp(z80 *z, int p, int idx, uint16_t v) {
    switch (p) {
    case 0: SETBC(v); break; case 1: SETDE(v); break;
    case 2: if (idx == 1) z->ix = v; else if (idx == 2) z->iy = v; else SETHL(v); break;
    default: z->sp = v; break;
    }
}
static uint16_t getrp2(z80 *z, int p, int idx) {
    if (p == 3) return z->a << 8 | z->f;
    return getrp(z, p, idx);
}
static void setrp2(z80 *z, int p, int idx, uint16_t v) {
    if (p == 3) { z->a = v >> 8; z->f = v & 0xff; } else setrp(z, p, idx, v);
}

static int exec_cb(z80 *z, int idx, uint16_t addr) {
    uint8_t op;
    if (idx) { op = fetch(z); } else { op = fetch(z); addr = HL; }
    int x = op >> 6, y = (op >> 3) & 7, r = op & 7;
    uint8_t v = idx ? RD(addr) : getr(z, r, 0, addr);
    switch (x) {
    case 0: v = rot(z, y, v); break;
    case 1:
        z->f = (z->f & CF) | HF | (sz[v & (1 << y)] & ~(YF | XF)) | ((v & (1 << y)) ? 0 : PF) | (v & (YF | XF));
        return idx ? 20 : (r == 6 ? 12 : 8);
    case 2: v &= ~(1 << y); break;
    case 3: v |= 1 << y; break;
    }
    if (idx) { WR(addr, v); if (r != 6) setr(z, r, 0, 0, v); return 23; }
    setr(z, r, 0, addr, v);
    return r == 6 ? 15 : 8;
}

static int exec_ed(z80 *z) {
    uint8_t op = fetch(z);
    int x = op >> 6, y = (op >> 3) & 7, zz = op & 7, p = y >> 1, q = y & 1;
    if (op == 0x91) { uint8_t reg = fetch(z); uint8_t v = fetch(z); z->nextreg(z->ctx, reg, v); return 20; }
    if (op == 0x92) { uint8_t reg = fetch(z); z->nextreg(z->ctx, reg, z->a); return 17; }
    if (x == 1) {
        switch (zz) {
        case 0: { uint8_t v = z->in(z->ctx, BC); if (y != 6) setr(z, y, 0, 0, v); z->f = (z->f & CF) | szp[v]; return 12; }
        case 1: z->out(z->ctx, BC, y == 6 ? 0 : getr(z, y, 0, 0)); return 12;
        case 2: if (q == 0) SETHL(sbc16(z, HL, getrp(z, p, 0))); else SETHL(adc16(z, HL, getrp(z, p, 0))); return 15;
        case 3: if (q == 0) wr16(z, fetch16(z), getrp(z, p, 0)); else setrp(z, p, 0, rd16(z, fetch16(z))); return 20;
        case 4: { uint8_t a = z->a; z->a = 0; sub8(z, a, 0, 1); return 8; }
        case 5: z->pc = pop(z); z->iff1 = z->iff2; return 14;
        case 6: z->im = (y & 3) == 0 ? 0 : (y & 3) == 2 ? 1 : (y & 3) == 3 ? 2 : 0; if (y == 2 || y == 6) z->im = 1; if (y == 3 || y == 7) z->im = 2; return 8;
        case 7:
            switch (y) {
            case 0: z->i = z->a; return 9;
            case 1: z->r = z->a; return 9;
            case 2: z->a = z->i; z->f = (z->f & CF) | sz[z->a] | (z->iff2 ? PF : 0); return 9;
            case 3: z->a = z->r; z->f = (z->f & CF) | sz[z->a] | (z->iff2 ? PF : 0); return 9;
            case 4: { uint8_t m = RD(HL); WR(HL, (z->a << 4) | (m >> 4)); z->a = (z->a & 0xf0) | (m & 0x0f); z->f = (z->f & CF) | szp[z->a]; return 18; } /* RRD */
            case 5: { uint8_t m = RD(HL); WR(HL, (m << 4) | (z->a & 0x0f)); z->a = (z->a & 0xf0) | (m >> 4); z->f = (z->f & CF) | szp[z->a]; return 18; } /* RLD */
            default: return 8;
            }
        }
    }
    if (x == 2 && zz <= 3 && y >= 4) {
        int inc = (y & 1) ? -1 : 1, rep = y >= 6;
        int t = 16;
        switch (zz) {
        case 0: { /* LDI/LDD/LDIR/LDDR */
            uint8_t v = RD(HL); WR(DE, v);
            SETHL(HL + inc); SETDE(DE + inc); SETBC(BC - 1);
            z->f = (z->f & (SF | ZF | CF)) | (BC ? PF : 0);
            if (rep && BC) { z->pc -= 2; t = 21; }
            break; }
        case 1: { /* CPI/CPD/CPIR/CPDR */
            uint8_t v = RD(HL); uint8_t r = z->a - v;
            SETHL(HL + inc); SETBC(BC - 1);
            z->f = (z->f & CF) | sz[r] | NF | ((z->a ^ v ^ r) & HF) | (BC ? PF : 0);
            if (rep && BC && r) { z->pc -= 2; t = 21; }
            break; }
        case 2: { /* INI etc */
            uint8_t v = z->in(z->ctx, BC); WR(HL, v); SETHL(HL + inc); z->b--;
            z->f = (z->b == 0 ? ZF : 0) | NF;
            if (rep && z->b) { z->pc -= 2; t = 21; }
            break; }
        case 3: { /* OUTI etc */
            uint8_t v = RD(HL); z->b--; z->out(z->ctx, BC, v); SETHL(HL + inc);
            z->f = (z->b == 0 ? ZF : 0) | NF;
            if (rep && z->b) { z->pc -= 2; t = 21; }
            break; }
        }
        return t;
    }
    return 8; /* NOP for unknown ED */
}

int z80_step(z80 *z) {
    if (!tables_done) init_tables();
    if (z->ei_delay) z->ei_delay--;
    if (z->halted) return 4;
    int idx = 0;
    uint8_t op = fetch(z);
    z->r = (z->r & 0x80) | ((z->r + 1) & 0x7f);
    int t = 0;
    while (op == 0xdd || op == 0xfd) { idx = op == 0xdd ? 1 : 2; op = fetch(z); t += 4; }
    if (op == 0xed) return t + exec_ed(z);
    uint16_t addr = 0;
    if (op == 0xcb) {
        if (idx) { int8_t d = (int8_t)fetch(z); addr = (idx == 1 ? z->ix : z->iy) + d; return t + exec_cb(z, idx, addr); }
        return t + exec_cb(z, 0, 0);
    }
    int x = op >> 6, y = (op >> 3) & 7, zz = op & 7, p = y >> 1, q = y & 1;
    /* (HL) operand with index: fetch displacement */
#define IDXADDR() (idx ? (uint16_t)((idx == 1 ? z->ix : z->iy) + (int8_t)fetch(z)) : HL)
    switch (x) {
    case 0:
        switch (zz) {
        case 0:
            switch (y) {
            case 0: return t + 4;
            case 1: { uint8_t a = z->a, f = z->f; z->a = z->a_; z->f = z->f_; z->a_ = a; z->f_ = f; return t + 4; }
            case 2: { int8_t d = fetch(z); z->b--; if (z->b) { z->pc += d; return t + 13; } return t + 8; }
            case 3: { int8_t d = fetch(z); z->pc += d; return t + 12; }
            default: { int8_t d = fetch(z); if (cond(z, y - 4)) { z->pc += d; return t + 12; } return t + 7; }
            }
        case 1:
            if (q == 0) { setrp(z, p, idx, fetch16(z)); return t + 10; }
            setrp(z, 2, idx, add16(z, getrp(z, 2, idx), getrp(z, p, idx))); return t + 11;
        case 2:
            switch (y) {
            case 0: WR(BC, z->a); return t + 7;
            case 1: z->a = RD(BC); return t + 7;
            case 2: WR(DE, z->a); return t + 7;
            case 3: z->a = RD(DE); return t + 7;
            case 4: wr16(z, fetch16(z), getrp(z, 2, idx)); return t + 16;
            case 5: setrp(z, 2, idx, rd16(z, fetch16(z))); return t + 16;
            case 6: WR(fetch16(z), z->a); return t + 13;
            default: z->a = RD(fetch16(z)); return t + 13;
            }
        case 3:
            if (q == 0) setrp(z, p, idx, getrp(z, p, idx) + 1); else setrp(z, p, idx, getrp(z, p, idx) - 1);
            return t + 6;
        case 4: { if (y == 6) addr = IDXADDR(); setr(z, y, idx, addr, inc8(z, getr(z, y, idx, addr))); return t + (y == 6 ? 11 : 4); }
        case 5: { if (y == 6) addr = IDXADDR(); setr(z, y, idx, addr, dec8(z, getr(z, y, idx, addr))); return t + (y == 6 ? 11 : 4); }
        case 6: { if (y == 6) addr = IDXADDR(); uint8_t v = fetch(z); setr(z, y, idx, addr, v); return t + 7; }
        default:
            switch (y) {
            case 0: { uint8_t c = z->a >> 7; z->a = z->a << 1 | c; z->f = (z->f & (SF | ZF | PF)) | (z->a & (YF | XF)) | c; return t + 4; }
            case 1: { uint8_t c = z->a & 1; z->a = z->a >> 1 | c << 7; z->f = (z->f & (SF | ZF | PF)) | (z->a & (YF | XF)) | c; return t + 4; }
            case 2: { uint8_t c = z->a >> 7; z->a = z->a << 1 | (z->f & CF); z->f = (z->f & (SF | ZF | PF)) | (z->a & (YF | XF)) | c; return t + 4; }
            case 3: { uint8_t c = z->a & 1; z->a = z->a >> 1 | (z->f & CF) << 7; z->f = (z->f & (SF | ZF | PF)) | (z->a & (YF | XF)) | c; return t + 4; }
            case 4: { /* DAA */
                uint8_t a = z->a, corr = 0, c = z->f & CF;
                if ((z->f & HF) || (a & 0x0f) > 9) corr |= 0x06;
                if (c || a > 0x99) { corr |= 0x60; c = CF; }
                if (z->f & NF) { z->a -= corr; z->f = (z->f & NF) | (((a & 0x0f) < 6 && (z->f & HF)) || ((a & 0x0f) < (corr & 0x0f)) ? HF : 0); }
                else { z->a += corr; z->f = ((a & 0x0f) > 9 ? HF : 0); }
                z->f = (z->f & (HF | NF)) | szp[z->a] | c;
                return t + 4; }
            case 5: z->a = ~z->a; z->f = (z->f & (SF | ZF | PF | CF)) | HF | NF | (z->a & (YF | XF)); return t + 4;
            case 6: z->f = (z->f & (SF | ZF | PF)) | (z->a & (YF | XF)) | CF; return t + 4;
            default: z->f = ((z->f & (SF | ZF | PF | CF)) | ((z->f & CF) ? HF : 0) | (z->a & (YF | XF))) ^ CF; return t + 4;
            }
        }
    case 1:
        if (y == 6 && zz == 6) { z->halted = 1; return t + 4; }
        if (y == 6 || zz == 6) {
            addr = IDXADDR();
            /* with (IX+d), H/L refer to the real H/L */
            if (y == 6) WR(addr, getr(z, zz, 0, 0)); else setr(z, y, 0, 0, RD(addr));
            return t + 7;
        }
        setr(z, y, idx, 0, getr(z, zz, idx, 0));
        return t + 4;
    case 2:
        if (zz == 6) addr = IDXADDR();
        alu(z, y, getr(z, zz, idx, addr));
        return t + (zz == 6 ? 7 : 4);
    default:
        switch (zz) {
        case 0: if (cond(z, y)) { z->pc = pop(z); return t + 11; } return t + 5;
        case 1:
            if (q == 0) { setrp2(z, p, idx, pop(z)); return t + 10; }
            switch (p) {
            case 0: z->pc = pop(z); return t + 10;
            case 1: { uint8_t v; v = z->b; z->b = z->b_; z->b_ = v; v = z->c; z->c = z->c_; z->c_ = v;
                      v = z->d; z->d = z->d_; z->d_ = v; v = z->e; z->e = z->e_; z->e_ = v;
                      v = z->h; z->h = z->h_; z->h_ = v; v = z->l; z->l = z->l_; z->l_ = v; return t + 4; }
            case 2: z->pc = getrp(z, 2, idx); return t + 4;
            default: z->sp = getrp(z, 2, idx); return t + 6;
            }
        case 2: { uint16_t a = fetch16(z); if (cond(z, y)) z->pc = a; return t + 10; }
        case 3:
            switch (y) {
            case 0: z->pc = fetch16(z); return t + 10;
            case 2: { uint8_t n = fetch(z); z->out(z->ctx, (uint16_t)(z->a << 8 | n), z->a); return t + 11; }
            case 3: { uint8_t n = fetch(z); z->a = z->in(z->ctx, (uint16_t)(z->a << 8 | n)); return t + 11; }
            case 4: { uint16_t v = rd16(z, z->sp); wr16(z, z->sp, getrp(z, 2, idx)); setrp(z, 2, idx, v); return t + 19; }
            case 5: { uint16_t v = DE; SETDE(HL); SETHL(v); return t + 4; }
            case 6: z->iff1 = z->iff2 = 0; return t + 4;
            default: z->iff1 = z->iff2 = 1; z->ei_delay = 1; return t + 4;
            }
        case 4: { uint16_t a = fetch16(z); if (cond(z, y)) { push(z, z->pc); z->pc = a; return t + 17; } return t + 10; }
        case 5:
            if (q == 0) { push(z, getrp2(z, p, idx)); return t + 11; }
            if (p == 0) { uint16_t a = fetch16(z); push(z, z->pc); z->pc = a; return t + 17; }
            return t + 4; /* prefixes handled above */
        case 6: alu(z, y, fetch(z)); return t + 7;
        default: push(z, z->pc); z->pc = y * 8; return t + 11;
        }
    }
    return t + 4;
}

int z80_int(z80 *z) {
    if (!z->iff1 || z->ei_delay) return 0;
    if (z->halted) { z->halted = 0; }
    z->iff1 = z->iff2 = 0;
    push(z, z->pc);
    if (z->im == 2) { uint16_t v = (z->i << 8) | 0xff; z->pc = rd16(z, v); return 19; }
    z->pc = 0x38;
    return 13;
}
