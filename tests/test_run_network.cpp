#include <catch2/catch_test_macros.hpp>
#include <catch2/catch_approx.hpp>
#include <chrono>
#include <cmath>
#include <string>
#include <iostream>
#include <fstream>
#include <sstream>
#include <filesystem>
#include <cstdlib>

#ifndef RUN_NETWORK_PATH
#define RUN_NETWORK_PATH "../bng2/Network3/run_network"
#endif

// Check if a file exists
inline bool file_exists(const std::string& name) {
    if (FILE *file = fopen(name.c_str(), "r")) {
        fclose(file);
        return true;
    } else {
        return false;
    }
}

inline bool is_safe_shell_token(const std::string& value) {
    return value.find_first_of("&;|`$><\n\r") == std::string::npos;
}

// Run a command line through std::system. On Windows, cmd /c strips the first
// and last quote of a line that starts with a quote and has more than two, so
// wrap the whole line in one more pair.
inline int run_shell(const std::string& command) {
#ifdef _WIN32
    return std::system(("\"" + command + "\"").c_str());
#else
    return std::system(command.c_str());
#endif
}

TEST_CASE("run_network print_error calls exit(1) and prints usage", "[run_network]") {
    // If the executable hasn't been built (e.g., in modern C++ CI pipeline), skip the test gracefully
    if (!file_exists(RUN_NETWORK_PATH)) {
        SUCCEED("run_network executable not found at " << RUN_NETWORK_PATH << ". Skipping test.");
        return;
    }

    // Construct the command to run the executable and redirect stderr to a temporary file
    std::string temp_file = "test_run_network_stderr.txt";
    REQUIRE(is_safe_shell_token(RUN_NETWORK_PATH));
    REQUIRE(is_safe_shell_token(temp_file));
    std::string command = std::string("\"") + RUN_NETWORK_PATH + "\" 2> \"" + temp_file + "\"";

    // Execute the command
    int result = run_shell(command);

    // Check if the command ran
    REQUIRE(result != -1);

    // Verify exit status is not 0 (print_error calls exit(1))
    REQUIRE(result != 0);

    // Read the captured stderr output
    std::ifstream file(temp_file);
    REQUIRE(file.is_open());

    std::string output((std::istreambuf_iterator<char>(file)), std::istreambuf_iterator<char>());
    file.close();

    // Clean up the temporary file
    std::remove(temp_file.c_str());

    // Verify printed output contains the usage text from print_error()
    REQUIRE(output.find("Usage:") != std::string::npos);
    REQUIRE(output.find("run_network  [-bcdefkmsvx]") != std::string::npos);
}

// Issue #367: run_network's SSA used the C library's rand(). On macOS the first
// value after srand(seed) is 16807*seed, so with a small seed the first waiting
// time was about (11.76 - ln seed)/a_tot instead of an exponential draw. For
// 0 -> A at rate 0.5, every seed from 1 to 100 gave A(2.5) = 0.
TEST_CASE("run_network SSA is unbiased for small consecutive seeds", "[run_network][ssa]") {
    if (!file_exists(RUN_NETWORK_PATH)) {
        SKIP("run_network executable not found at " << RUN_NETWORK_PATH);
    }

    namespace fs = std::filesystem;
    const fs::path dir = fs::current_path() / "issue_367_ssa_seeds";
    fs::remove_all(dir);
    fs::create_directories(dir);
    const fs::path net = dir / "birth.net";
    {
        std::ofstream out(net);
        out << "begin parameters\n"
               "    1 k  0.5\n"
               "end parameters\n"
               "begin species\n"
               "    1 A() 0\n"
               "end species\n"
               "begin reactions\n"
               "    1 0 1 k #_R1\n"
               "end reactions\n"
               "begin groups\n"
               "    1 A                    1\n"
               "end groups\n";
    }
    // When a product species is populated for the first time, the SSA writes
    // "edgepop: ..." and reads BNG2.pl's reply from stdin, and it crashes if
    // there is none (#361). BNG2.pl answers "continue" for a network read
    // from a file, so supply that reply here.
    const fs::path replies = dir / "continue.txt";
    {
        std::ofstream out(replies);
        for (int i = 0; i < 10; ++i) out << "continue\n";
    }
    const fs::path prefix = dir / "birth";
    const fs::path gdat = dir / "birth.gdat";
    const fs::path log = dir / "birth.log";
    REQUIRE(is_safe_shell_token(RUN_NETWORK_PATH));
    REQUIRE(is_safe_shell_token(dir.string()));

    // A(2.5) is Poisson with mean 1.25, so it is 0 with probability
    // exp(-1.25) = 0.2865.
    const int n_seeds = 100;
    int n_zero = 0;
    double sum = 0.0;
    for (int seed = 1; seed <= n_seeds; ++seed) {
        fs::remove(gdat);
        std::string command = std::string("\"") + RUN_NETWORK_PATH + "\" -o \"" + prefix.string()
            + "\" -p ssa -h " + std::to_string(seed) + " --cdat 0 --fdat 0 -g \"" + net.string()
            + "\" \"" + net.string() + "\" 2.5 1 < \"" + replies.string() + "\" > \""
            + log.string() + "\" 2>&1";
        INFO("seed " << seed << ": " << command);
        REQUIRE(run_shell(command) == 0);

        std::ifstream in(gdat);
        REQUIRE(in.is_open());
        std::string line, last;
        while (std::getline(in, line)) {
            if (!line.empty() && line[0] != '#') last = line;
        }
        std::istringstream fields(last);
        double t = -1.0, a = -1.0;
        fields >> t >> a;
        REQUIRE(t == 2.5);
        REQUIRE(a >= 0.0);
        if (a == 0.0) ++n_zero;
        sum += a;
    }
    fs::remove_all(dir);

    // About four standard deviations either side: the zero count is
    // Binomial(100, 0.2865) (mean 28.65, sd 4.52) and the mean of 100 draws
    // has sd sqrt(1.25/100) = 0.112. Before the fix, macOS gave 100 zeros.
    INFO("runs with A(2.5) = 0: " << n_zero << ", mean A(2.5): " << sum / n_seeds);
    CHECK(n_zero >= 11);
    CHECK(n_zero <= 46);
    CHECK(sum / n_seeds >= 0.80);
    CHECK(sum / n_seeds <= 1.70);
}

TEST_CASE("run_network ODE updates time() during integration steps (issue #373)", "[run_network][ode][time]") {
    namespace fs = std::filesystem;
    if (!file_exists(RUN_NETWORK_PATH)) {
        SKIP("run_network executable not found at " << RUN_NETWORK_PATH);
    }

    fs::path dir = fs::temp_directory_path() / "bng_issue_373_time_ode";
    fs::remove_all(dir);
    fs::create_directories(dir);

    // dA/dt = -t * A, A(0) = 1 => A(t) = exp(-t^2 / 2). At t = 2, A(2) = exp(-2).
    fs::path net_path = dir / "time_ode.net";
    {
        std::ofstream net(net_path);
        net << "begin parameters\n"
            << "    1 _rateLaw1 1\n"
            << "end parameters\n"
            << "begin species\n"
            << "    1 A() 1\n"
            << "end species\n"
            << "begin reactions\n"
            << "    1 1 0 k\n"
            << "end reactions\n"
            << "begin groups\n"
            << "    1 Atot 1\n"
            << "end groups\n"
            << "begin functions\n"
            << "    1 k() time()\n"
            << "end functions\n";
    }

    const double expected = std::exp(-2.0);
    for (int n_steps : {1, 10, 100}) {
        fs::path out_prefix = dir / ("out_" + std::to_string(n_steps));
        double dt = 2.0 / static_cast<double>(n_steps);
        std::ostringstream cmd;
        cmd << "\"" << RUN_NETWORK_PATH << "\""
            << " -o \"" << out_prefix.string() << "\""
            << " -p cvode -a 1e-8 -r 1e-8"
            << " -g \"" << net_path.string() << "\""
            << " \"" << net_path.string() << "\" " << dt << " " << n_steps
            << " > \"" << (dir / "out.log").string() << "\" 2>&1";
        REQUIRE(run_shell(cmd.str()) == 0);

        std::ifstream gdat(out_prefix.string() + ".gdat");
        REQUIRE(gdat.is_open());
        std::string line, last;
        while (std::getline(gdat, line)) {
            if (!line.empty() && line[0] != '#') last = line;
        }
        REQUIRE_FALSE(last.empty());
        std::istringstream fields(last);
        double t = -1.0, a = -1.0;
        fields >> t >> a;
        INFO("n_steps=" << n_steps << ", t=" << t << ", A(2)=" << a << ", expected=" << expected);
        CHECK(t == Catch::Approx(2.0).margin(1e-9));
        CHECK(a == Catch::Approx(expected).epsilon(1e-4));
    }

    fs::remove_all(dir);
}

TEST_CASE("run_network SSA and PSA do not segfault on EOF when edge species populates (issue #361)", "[run_network][ssa][psa][edgepop]") {
    namespace fs = std::filesystem;
    if (!file_exists(RUN_NETWORK_PATH)) {
        SKIP("run_network executable not found at " << RUN_NETWORK_PATH);
    }

    fs::path dir = fs::temp_directory_path() / "bng_issue_361_eof";
    fs::remove_all(dir);
    fs::create_directories(dir);

    fs::path net_path = dir / "syn.net";
    {
        std::ofstream net(net_path);
        net << "begin parameters\n"
            << "    1 k1 100\n"
            << "end parameters\n"
            << "begin species\n"
            << "    1 A() 0\n"
            << "end species\n"
            << "begin reactions\n"
            << "    1 0 1 k1\n"
            << "end reactions\n"
            << "begin groups\n"
            << "    1 Atot 1\n"
            << "end groups\n";
    }

#ifdef _WIN32
    const std::string null_in = "NUL";
#else
    const std::string null_in = "/dev/null";
#endif

    for (const std::string& flags : {std::string("-p ssa --on-the-fly -h 1"), std::string("-p psa --on-the-fly --poplevel 100 -h 1")}) {
        fs::path out_prefix = dir / (flags.find("psa") != std::string::npos ? "out_psa" : "out_ssa");
        std::ostringstream cmd;
        cmd << "\"" << RUN_NETWORK_PATH << "\""
            << " -o \"" << out_prefix.string() << "\" " << flags
            << " -g \"" << net_path.string() << "\""
            << " \"" << net_path.string() << "\" 0.5 4"
            << " < " << null_in
            << " > \"" << (dir / "out.log").string() << "\" 2>&1";
        INFO("flags: " << flags);
        REQUIRE(run_shell(cmd.str()) == 0);

        std::ifstream gdat(out_prefix.string() + ".gdat");
        REQUIRE(gdat.is_open());
        std::string line, last;
        while (std::getline(gdat, line)) {
            if (!line.empty() && line[0] != '#') last = line;
        }
        REQUIRE_FALSE(last.empty());
        std::istringstream fields(last);
        double t = -1.0, a = -1.0;
        fields >> t >> a;
        CHECK(t == Catch::Approx(2.0).margin(1e-9));
        CHECK(a > 0.0);
    }

    fs::remove_all(dir);
}

TEST_CASE("run_network SSA bubbles fast reactions at end of reaction list (issue #265)", "[run_network][ssa][perf]") {
    namespace fs = std::filesystem;
    if (!file_exists(RUN_NETWORK_PATH)) {
        SKIP("run_network executable not found at " << RUN_NETWORK_PATH);
    }

    fs::path dir = fs::temp_directory_path() / "bng_issue_265_ssa_order";
    fs::remove_all(dir);
    fs::create_directories(dir);

    const int N = 200;
    auto write_ring = [&](const fs::path& p, bool fast_last) {
        std::ofstream net(p);
        net << "begin parameters\n"
            << "    1 k_slow 1e-3\n"
            << "    2 k_fast 50.0\n"
            << "end parameters\n"
            << "begin species\n";
        for (int i = 1; i <= N; ++i) {
            net << "    " << i << " S" << i << "() 10\n";
        }
        net << "end species\nbegin reactions\n";
        int r = 1;
        if (!fast_last) {
            net << "    " << r++ << " 1 2 k_fast\n";
            net << "    " << r++ << " 2 1 k_fast\n";
        }
        for (int i = 1; i <= N; ++i) {
            int next = (i % N) + 1;
            net << "    " << r++ << " " << i << " " << next << " k_slow\n";
        }
        if (fast_last) {
            net << "    " << r++ << " 1 2 k_fast\n";
            net << "    " << r++ << " 2 1 k_fast\n";
        }
        net << "end reactions\nbegin groups\n"
            << "    1 Stot ";
        for (int i = 1; i <= N; ++i) {
            if (i > 1) net << ",";
            net << i;
        }
        net << "\nend groups\n";
    };

    fs::path first_net = dir / "fast_first.net";
    fs::path last_net = dir / "fast_last.net";
    write_ring(first_net, false);
    write_ring(last_net, true);

    auto run_timed = [&](const fs::path& net_path, const std::string& tag) {
        fs::path out_prefix = dir / tag;
        std::ostringstream cmd;
        cmd << "\"" << RUN_NETWORK_PATH << "\""
            << " -o \"" << out_prefix.string() << "\" -p ssa -h 42"
            << " -g \"" << net_path.string() << "\""
            << " \"" << net_path.string() << "\" 20.0 5"
            << " > \"" << (dir / (tag + ".log")).string() << "\" 2>&1";
        auto t0 = std::chrono::steady_clock::now();
        REQUIRE(run_shell(cmd.str()) == 0);
        auto t1 = std::chrono::steady_clock::now();

        std::ifstream gdat(out_prefix.string() + ".gdat");
        REQUIRE(gdat.is_open());
        std::string line, last;
        while (std::getline(gdat, line)) {
            if (!line.empty() && line[0] != '#') last = line;
        }
        std::istringstream fields(last);
        double t = 0.0, stot = 0.0;
        fields >> t >> stot;
        CHECK(stot == Catch::Approx(static_cast<double>(N * 10)).margin(1e-9));
        return std::chrono::duration<double>(t1 - t0).count();
    };

    double dt_first = run_timed(first_net, "first");
    double dt_last = run_timed(last_net, "last");
    INFO("fast_first=" << dt_first << "s, fast_last=" << dt_last << "s");
    // Before #265 fix, fast_last is 3-4x slower than fast_first.
    // With the fix, both should be nearly identical (allow generous 2.2x margin for CI jitter).
    CHECK(dt_last <= std::max(dt_first * 2.2, dt_first + 0.15));

    fs::remove_all(dir);
}

TEST_CASE("run_network SSA and PSA only emit edgepop/read stdin with --on-the-fly (issue #394)", "[run_network][ssa][psa][edgepop]") {
    namespace fs = std::filesystem;
    if (!file_exists(RUN_NETWORK_PATH)) {
        SKIP("run_network executable not found at " << RUN_NETWORK_PATH);
    }

    fs::path dir = fs::temp_directory_path() / "bng_issue_394_edgepop";
    fs::remove_all(dir);
    fs::create_directories(dir);

    fs::path net_path = dir / "syn.net";
    {
        std::ofstream net(net_path);
        net << "begin parameters\n"
            << "    1 k1 100\n"
            << "end parameters\n"
            << "begin species\n"
            << "    1 A() 0\n"
            << "end species\n"
            << "begin reactions\n"
            << "    1 0 1 k1\n"
            << "end reactions\n"
            << "begin groups\n"
            << "    1 Atot 1\n"
            << "end groups\n";
    }

#ifdef _WIN32
    const std::string null_in = "NUL";
#else
    const std::string null_in = "/dev/null";
#endif

    // Standalone runs (without --on-the-fly) must never emit edgepop: or read stdin.
    for (const std::string& flags : {std::string("-p ssa -h 1"), std::string("-p psa -h 1")}) {
        std::string tag = flags.find("psa") != std::string::npos ? "standalone_psa" : "standalone_ssa";
        fs::path out_prefix = dir / tag;
        fs::path log_path = dir / (tag + ".log");
        std::ostringstream cmd;
        cmd << "\"" << RUN_NETWORK_PATH << "\""
            << " -o \"" << out_prefix.string() << "\" " << flags
            << " -g \"" << net_path.string() << "\""
            << " \"" << net_path.string() << "\" 0.5 4"
            << " < " << null_in
            << " > \"" << log_path.string() << "\" 2>&1";
        INFO("flags: " << flags);
        REQUIRE(run_shell(cmd.str()) == 0);

        std::ifstream log_in(log_path);
        std::ostringstream log_buf;
        log_buf << log_in.rdbuf();
        CHECK(log_buf.str().find("edgepop:") == std::string::npos);
    }

    // Opt-in --on-the-fly emits edgepop: and handles 'continue' on stdin.
    {
        fs::path out_prefix = dir / "otf_ssa";
        fs::path log_path = dir / "otf_ssa.log";
        fs::path in_path = dir / "continue.in";
        {
            std::ofstream inf(in_path);
            inf << "continue\n";
        }
        std::ostringstream cmd;
        cmd << "\"" << RUN_NETWORK_PATH << "\""
            << " -o \"" << out_prefix.string() << "\" -p ssa --on-the-fly -h 1"
            << " -g \"" << net_path.string() << "\""
            << " \"" << net_path.string() << "\" 0.5 4"
            << " < \"" << in_path.string() << "\""
            << " > \"" << log_path.string() << "\" 2>&1";
        REQUIRE(run_shell(cmd.str()) == 0);

        std::ifstream log_in(log_path);
        std::ostringstream log_buf;
        log_buf << log_in.rdbuf();
        CHECK(log_buf.str().find("edgepop: A()") != std::string::npos);
    }

    fs::remove_all(dir);
}

TEST_CASE("run_network -p psa defaults poplevel to 100 when omitted (issue #395)", "[run_network][psa]") {
    namespace fs = std::filesystem;
    if (!file_exists(RUN_NETWORK_PATH)) {
        SKIP("run_network executable not found at " << RUN_NETWORK_PATH);
    }

    fs::path dir = fs::temp_directory_path() / "bng_issue_395_psa_poplevel";
    fs::remove_all(dir);
    fs::create_directories(dir);

    auto write_net = [&](const std::string& name, const std::string& body) {
        fs::path p = dir / name;
        std::ofstream f(p);
        f << body;
        return p;
    };

    fs::path syn_net = write_net("syn.net",
        "begin parameters\n  1 k1 10\nend parameters\n"
        "begin species\n  1 A() 0\nend species\n"
        "begin reactions\n  1 0 1 k1\nend reactions\n"
        "begin groups\n  1 A 1\nend groups\n");
    fs::path dec_net = write_net("dec.net",
        "begin parameters\n  1 k1 1\nend parameters\n"
        "begin species\n  1 A() 1000\n  2 B() 0\nend species\n"
        "begin reactions\n  1 1 2 k1\nend reactions\n"
        "begin groups\n  1 A 1\n  2 B 2\nend groups\n");
    fs::path seed_net = write_net("syn_seed.net",
        "begin parameters\n  1 k1 10\nend parameters\n"
        "begin species\n  1 A() 5\nend species\n"
        "begin reactions\n  1 0 1 k1\nend reactions\n"
        "begin groups\n  1 A 1\nend groups\n");

#ifdef _WIN32
    const std::string null_in = "NUL";
#else
    const std::string null_in = "/dev/null";
#endif

    auto run_psa = [&](const fs::path& net_path, const std::string& tag, const std::string& extra_flags) {
        fs::path out_prefix = dir / tag;
        fs::path log_path = dir / (tag + ".log");
        std::ostringstream cmd;
        cmd << "\"" << RUN_NETWORK_PATH << "\""
            << " -o \"" << out_prefix.string() << "\" " << extra_flags
            << " -g \"" << net_path.string() << "\""
            << " \"" << net_path.string() << "\" 0.5 4"
            << " < " << null_in
            << " > \"" << log_path.string() << "\" 2>&1";
        REQUIRE(run_shell(cmd.str()) == 0);

        std::ifstream gdat(out_prefix.string() + ".gdat");
        REQUIRE(gdat.is_open());
        std::string line, last;
        while (std::getline(gdat, line)) {
            if (!line.empty() && line[0] != '#') last = line;
        }
        REQUIRE_FALSE(last.empty());
        std::istringstream fields(last);
        double t = -1.0, a = -1.0;
        fields >> t >> a;
        CHECK(t == Catch::Approx(2.0).margin(1e-9));
        return a;
    };

    double a_syn  = run_psa(syn_net,  "syn",      "-p psa -h 1");
    double a_dec  = run_psa(dec_net,  "dec",      "-p psa -h 1");
    double a_seed = run_psa(seed_net, "syn_seed", "-p psa -h 1");
    CHECK(a_syn > 0.0);
    CHECK(a_dec < 500.0);
    CHECK(a_seed > 5.0);

    // Reversed flag order (--poplevel 1 -p psa) must still fall back to SSA.
    double a_rev = run_psa(syn_net, "syn_rev", "--poplevel 1 -p psa -h 1");
    CHECK(a_rev > 0.0);

    fs::remove_all(dir);
}
