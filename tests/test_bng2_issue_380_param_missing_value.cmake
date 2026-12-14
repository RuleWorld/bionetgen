# Regression test for issue #380: a parameter line with no value (e.g. kon12,
# k_3, kfoo) must be rejected instead of backtracking the name and treating its
# last character as the value.

execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "-I${BNG2_PERL2_DIR}" -e "
use strict;
use warnings;
use ParamList;

sub check_reject {
    my (\$line) = \@_;
    my \$pl = ParamList->new();
    my \$err = \$pl->readString(\$line);
    die \"Expected error for '\$line', but succeeded\\n\" unless \$err;
    die \"Unexpected error for '\$line': \$err\\n\"
        unless \$err =~ /Invalid parameter declaration/;
}

sub check_accept {
    my (\$line, \$expected_name, \$expected_val) = \@_;
    my \$pl = ParamList->new();
    my \$err = \$pl->readString(\$line);
    die \"Unexpected error for '\$line': \$err\\n\" if \$err;
    my (\$p) = \$pl->lookup(\$expected_name);
    die \"Parameter '\$expected_name' missing for '\$line'\\n\" unless defined \$p;
    my \$val = \$p->evaluate(\$pl);
    die \"Expected \$expected_name=\$expected_val for '\$line', got \$val\\n\"
        unless \$val == \$expected_val;
}

check_reject('kon12');
check_reject('kon12   ');
check_reject('kon12 # trailing comment');
check_reject('k_3');
check_reject('kfoo');
check_reject('1 kon12');

check_accept('kon1 5', 'kon1', 5);
check_accept('kon1=5', 'kon1', 5);
check_accept('kon1 = 5', 'kon1', 5);
check_accept('1 kon1 5', 'kon1', 5);
check_accept('kon1 2+3 # sum', 'kon1', 5);

print \"issue 380 ParamList::readString checks passed\\n\";
"
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
)

if(NOT result EQUAL 0)
    message(FATAL_ERROR "issue #380 unit test failed with ${result}:\n${output}${error}")
endif()
