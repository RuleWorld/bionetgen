// Tests for the uniform random number generator that run_network's SSA and
// PSA use (RANDOM and SEED_RANDOM in bng2/Network3/src/util/mathutils/random.c).
//
// Issue #367: random.c used the C library's rand(). On macOS the first value
// after srand(seed) is 16807*seed, so for small seeds the first draw was close
// to 0 and draws for nearby seeds were nearly linear in the seed. These tests
// pin a portable stream and check that draws are uniform across small,
// consecutive seeds. The stream is deterministic, so the statistical checks
// give the same answer on every run and every platform.

#include <catch2/catch_test_macros.hpp>

#include <cmath>
#include <vector>

extern "C" {
#include "mathutils.h"
}

namespace {

// First draw of RANDOM(0,1) after SEED_RANDOM(seed), for seeds 1..n.
std::vector<double> first_draws(int n, int draw_index)
{
    std::vector<double> u;
    for (int seed = 1; seed <= n; ++seed) {
        SEED_RANDOM(seed);
        double x = 0.0;
        for (int k = 0; k <= draw_index; ++k) x = RANDOM(0.0, 1.0);
        u.push_back(x);
    }
    return u;
}

// Pearson chi-square statistic of the values in [0,1) against 20 equal bins.
double chi_square_20_bins(const std::vector<double>& u)
{
    const int bins = 20;
    std::vector<int> count(bins, 0);
    for (double x : u) {
        int b = static_cast<int>(x * bins);
        if (b >= bins) b = bins - 1;
        ++count[b];
    }
    const double expected = static_cast<double>(u.size()) / bins;
    double chi2 = 0.0;
    for (int c : count) chi2 += (c - expected) * (c - expected) / expected;
    return chi2;
}

// Sample correlation of u[i] and u[i+1].
double lag1_correlation(const std::vector<double>& u)
{
    const size_t n = u.size() - 1;
    double mx = 0.0, my = 0.0;
    for (size_t i = 0; i < n; ++i) { mx += u[i]; my += u[i + 1]; }
    mx /= n; my /= n;
    double sxy = 0.0, sxx = 0.0, syy = 0.0;
    for (size_t i = 0; i < n; ++i) {
        sxy += (u[i] - mx) * (u[i + 1] - my);
        sxx += (u[i] - mx) * (u[i] - mx);
        syy += (u[i + 1] - my) * (u[i + 1] - my);
    }
    return sxy / std::sqrt(sxx * syy);
}

// Upper 0.001 point of chi-square with 19 degrees of freedom.
const double CHI2_19_P001 = 43.82;

} // namespace

TEST_CASE("RANDOM gives the pinned xoshiro256** stream for a seed", "[network3][random]")
{
    // Reference values from an independent implementation of splitmix64
    // seeding and xoshiro256** (checked against both algorithms' published
    // test vectors), mapped to (0,1) as ((x >> 12) + 0.5) / 2^52. Part of
    // the state update first reaches the output at the fourth draw, so the
    // 1000th draw is pinned too.
    SEED_RANDOM(1);
    CHECK(RANDOM(0.0, 1.0) == 0.7029218331588506);
    CHECK(RANDOM(0.0, 1.0) == 0.5204366199388569);
    CHECK(RANDOM(0.0, 1.0) == 0.5741057000197226);
    for (int i = 4; i < 1000; ++i) RANDOM(0.0, 1.0);
    CHECK(RANDOM(0.0, 1.0) == 0.7199933649419735);

    SEED_RANDOM(12345);
    CHECK(RANDOM(0.0, 1.0) == 0.7438081631565895);
    CHECK(RANDOM(0.0, 1.0) == 0.13004553462783452);
    CHECK(RANDOM(0.0, 1.0) == 0.9633344930128546);
    for (int i = 4; i < 1000; ++i) RANDOM(0.0, 1.0);
    CHECK(RANDOM(0.0, 1.0) == 0.23723629264221768);
}

TEST_CASE("RANDOM repeats its stream when reseeded", "[network3][random]")
{
    SEED_RANDOM(42);
    std::vector<double> a;
    for (int i = 0; i < 100; ++i) a.push_back(RANDOM(0.0, 1.0));
    SEED_RANDOM(42);
    for (int i = 0; i < 100; ++i) REQUIRE(RANDOM(0.0, 1.0) == a[i]);
}

TEST_CASE("RANDOM(0, max) stays strictly inside (0, max)", "[network3][random]")
{
    // gillespie_direct_network takes -log(RANDOM(0,1)) and select_next_rxn
    // needs 0 < RANDOM(0,a_tot) < a_tot. An endpoint could only come from
    // the extreme generator outputs, which a million draws will not reach;
    // the pinned values above are what guard the half-step offset that
    // excludes them. This checks the scaling.
    SEED_RANDOM(7);
    const double maxes[] = {1.0, 0.37, 3.0, 1.0e6};
    for (double max : maxes) {
        for (int i = 0; i < 250000; ++i) {
            double x = RANDOM(0.0, max);
            REQUIRE(x > 0.0);
            REQUIRE(x < max);
        }
    }
}

TEST_CASE("First draws after small consecutive seeds are uniform", "[network3][random]")
{
    // With macOS rand(), the first draw after seed s was 16807*s/RAND_MAX, so
    // every seed from 1 to 1000 put it below 0.008.
    for (int draw = 0; draw < 3; ++draw) {
        std::vector<double> u = first_draws(1000, draw);
        INFO("draw " << draw << " after SEED_RANDOM(1..1000)");
        CHECK(chi_square_20_bins(u) < CHI2_19_P001);
    }
}

TEST_CASE("Draws after consecutive seeds are uncorrelated", "[network3][random]")
{
    // With macOS rand(), the second draw after seed s was 0.1315*s mod 1, so
    // runs with seeds s and s+1 were strongly related.
    for (int draw = 0; draw < 3; ++draw) {
        std::vector<double> u = first_draws(1000, draw);
        INFO("draw " << draw << " after SEED_RANDOM(1..1000)");
        // The correlation of 1000 independent pairs has standard deviation
        // about 0.032; 0.13 is about four standard deviations.
        CHECK(std::fabs(lag1_correlation(u)) < 0.13);
    }
}
