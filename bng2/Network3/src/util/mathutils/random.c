#include "mathutils.h"
#include <stdint.h>
#include <time.h>

/*
 * Uniform random numbers for run_network's SSA and PSA.
 *
 * The generator is xoshiro256** 1.0 (David Blackman and Sebastiano Vigna,
 * https://prng.di.unimi.it/, public domain), with its state seeded through
 * splitmix64 as its authors recommend. It is self-contained so that a seed
 * gives the same stream on every platform. The C library's rand() is not
 * suitable: on macOS its first value after srand(seed) is 16807*seed, which
 * biased runs with small seeds and correlated runs with nearby seeds (#367),
 * and on Windows RAND_MAX is only 32767.
 */

static uint64_t state[4];
static int initflag = 1;

static uint64_t splitmix64(uint64_t *x)
{
    uint64_t z = (*x += 0x9E3779B97F4A7C15ULL);
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

static uint64_t rotl(const uint64_t x, int k)
{
    return (x << k) | (x >> (64 - k));
}

static uint64_t next_uint64(void)
{
    const uint64_t result = rotl(state[1] * 5, 7) * 9;
    const uint64_t t = state[1] << 17;

    state[2] ^= state[0];
    state[3] ^= state[1];
    state[1] ^= state[2];
    state[0] ^= state[3];
    state[2] ^= t;
    state[3] = rotl(state[3], 45);

    return result;
}

/* splitmix64 scatters nearby seeds across the state space and never yields
   the all-zero state, which xoshiro cannot leave. */
static void seed_state(uint64_t seed)
{
    int i;
    for (i = 0; i < 4; ++i) state[i] = splitmix64(&seed);
}

/* generates a uniformly random number on the interval (min, max) */
double RANDOM(double min, double max)
{
    double u;
    if (initflag) {
        seed_state((uint64_t) time(NULL));
        initflag = 0;
    }
    /* The top 52 bits, offset by half a step, give u in [2^-53, 1 - 2^-53]:
       never 0 or 1, so callers can take log(u), and RANDOM(0, max) is never
       0 or max for max > 0. With min != 0, rounding in (max - min)*u + min
       can reach an endpoint, with probability about 2^-52 per draw. */
    u = ((double)(next_uint64() >> 12) + 0.5) * (1.0 / 4503599627370496.0);
    return (max - min) * u + min;
}

void SEED_RANDOM(int seed)
{
    seed_state((uint64_t)(unsigned int) seed);
    initflag = 0;
}
