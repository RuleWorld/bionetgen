#include <catch2/catch_test_macros.hpp>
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
