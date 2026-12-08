/* Minimal Z80 core (plus the Z80N NEXTREG opcodes) for the headless test harness. */
/* Created with Claude Opus 5.5
 * Guided by Brett Hallen, Dec 2026
 */
#ifndef Z80_H
#define Z80_H
#include <stdint.h>

typedef struct z80 {
    uint8_t a, f, b, c, d, e, h, l;
    uint8_t a_, f_, b_, c_, d_, e_, h_, l_;
    uint16_t ix, iy, sp, pc;
    uint8_t i, r, im, iff1, iff2, halted, ei_delay;
    uint64_t cycles;
    void *ctx;
    uint8_t (*rd)(void *ctx, uint16_t addr);
    void (*wr)(void *ctx, uint16_t addr, uint8_t v);
    uint8_t (*in)(void *ctx, uint16_t port);
    void (*out)(void *ctx, uint16_t port, uint8_t v);
    void (*nextreg)(void *ctx, uint8_t reg, uint8_t v);
} z80;

void z80_reset(z80 *z);
int z80_step(z80 *z);          /* executes one instruction, returns T-states */
int z80_int(z80 *z);           /* maskable interrupt (IM 1/2); returns T or 0 if not accepted */

#endif
