# Regression test for issue #378: simulate_nf must not send repeated or
# out-of-order times to NFsim's -oTimes when both t_end and sample_times are given.

execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "-I${BNG2_PERL2_DIR}" -e "
use strict;
use warnings;
use BNGAction;

sub check_ok {
    my (\$label, \$times, \$t_start, \$t_end_opt, \$exp_end, \$exp_str) = \@_;
    my (\$t_end, \$rel, \$err) = BNGModel::_prepare_nfsim_sample_times(\$times, \$t_start, \$t_end_opt);
    die \"\$label: unexpected error: \$err\\n\" if \$err;
    die \"\$label: t_end=\$t_end expected \$exp_end\\n\" unless \$t_end == \$exp_end;
    my \$got = join(',', \@\$rel);
    die \"\$label: oTimes=\$got expected \$exp_str\\n\" unless \$got eq \$exp_str;
}

sub check_err {
    my (\$label, \$times, \$t_start, \$t_end_opt) = \@_;
    my (\$t_end, \$rel, \$err) = BNGModel::_prepare_nfsim_sample_times(\$times, \$t_start, \$t_end_opt);
    die \"\$label: expected error but succeeded\\n\" unless \$err;
}

check_ok('t_end == last',       [0,1,2],     0,   2,     2,   '0,1,2');
check_ok('t_end < last',        [0,1,2],     0,   1,     1,   '0,1');
check_ok('t_end > last',        [0,1,2],     0,   3,     3,   '0,1,2,3');
check_ok('t_end omitted',       [0,1,2],     0,   undef, 2,   '0,1,2');
check_ok('duplicates in input', [2,0,1,1,2], 0,   2,     2,   '0,1,2');
check_ok('all above t_end',     [2,3],       0,   1,     1,   '1');
check_ok('nonzero t_start',     [0,1,2],     0.5, 2,     2,   '0.5,1.5');
check_err('empty list',         [],          0,   2);
check_err('t_end <= t_start',   [0,1,2],     2,   1);
check_err('all before t_start', [0,1],       2,   3);
print \"issue 378 sample_times checks passed\\n\";
"
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
)

if(NOT result EQUAL 0)
    message(FATAL_ERROR "issue #378 unit test failed with ${result}:\n${output}${error}")
endif()
