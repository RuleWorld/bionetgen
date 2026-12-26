# Regression test for issue #398: simulate() must warn when PSA-only options
# ('poplevel' or 'check_product_scale') are supplied with a non-PSA method.

execute_process(
    COMMAND "${BNG_PERL_EXECUTABLE}" "-I${BNG2_PERL2_DIR}" -e "
use strict;
use warnings;
use BNGModel;
use BNGAction;

my \@warnings;
{
    no warnings 'redefine';
    *BNGModel::send_warning = sub { push \@warnings, join('', \@_); };
    *BNGModel::generate_network = sub { return ''; };
    # Stop right after method validation and option warnings so the test does
    # not depend on compiled run_network / NFsim executables.
    *BNGModel::findExec = sub { return undef; };
}

sub make_model {
    my \$m = BNGModel->new();
    \$m->RxnList(RxnList->new());
    return \$m;
}

sub run_case {
    my (\$label, \$fn, \$params) = \@_;
    \@warnings = ();
    my \$m = make_model();
    my \$err = \$m->\$fn(\$params);
    die \"\$label: expected stub findExec error, got: \" . (defined \$err ? \$err : 'undef') . \"\\n\"
        unless defined \$err && \$err =~ /Could not find executable/;
    return (\@warnings);
}

# 1. method=>'ssa' with poplevel => warns and still targets run_network for SSA
my \@w = run_case('ssa+poplevel', 'simulate', { method => 'ssa', poplevel => 100 });
die \"ssa+poplevel: expected 1 warning, got \" . scalar(\@w) . \": \@w\\n\" unless \@w == 1;
die \"ssa+poplevel: unexpected warning text: \$w[0]\\n\"
    unless \$w[0] =~ /'poplevel' is only used with method=>\"psa\"/ && \$w[0] =~ /ignored for method=>\"ssa\"/;

# 2. simulate_ssa wrapper with poplevel => warns
\@w = run_case('simulate_ssa+poplevel', 'simulate_ssa', { poplevel => 100 });
die \"simulate_ssa+poplevel: expected 1 warning, got \" . scalar(\@w) . \": \@w\\n\" unless \@w == 1;
die \"simulate_ssa+poplevel: unexpected warning text: \$w[0]\\n\"
    unless \$w[0] =~ /'poplevel' is only used with method=>\"psa\"/;

# 3. method=>'ode' with poplevel => warns
\@w = run_case('ode+poplevel', 'simulate', { method => 'ode', poplevel => 100 });
die \"ode+poplevel: expected 1 warning, got \" . scalar(\@w) . \": \@w\\n\" unless \@w == 1;
die \"ode+poplevel: unexpected warning text: \$w[0]\\n\"
    unless \$w[0] =~ /ignored for method=>\"cvode\"/;

# 4. method=>'nf' with poplevel => warns
\@w = run_case('nf+poplevel', 'simulate', { method => 'nf', poplevel => 100 });
die \"nf+poplevel: expected 1 warning, got \" . scalar(\@w) . \": \@w\\n\" unless \@w == 1;
die \"nf+poplevel: unexpected warning text: \$w[0]\\n\"
    unless \$w[0] =~ /ignored for method=>\"nf\"/;

# 5. method=>'ssa' with check_product_scale => warns
\@w = run_case('ssa+check_product_scale', 'simulate', { method => 'ssa', check_product_scale => 1 });
die \"ssa+check_product_scale: expected 1 warning, got \" . scalar(\@w) . \": \@w\\n\" unless \@w == 1;
die \"ssa+check_product_scale: unexpected warning text: \$w[0]\\n\"
    unless \$w[0] =~ /'check_product_scale' is only used with method=>\"psa\"/;

# 6. method=>'psa' with poplevel and check_product_scale => no warning
\@w = run_case('psa+poplevel', 'simulate', { method => 'psa', poplevel => 100, check_product_scale => 1 });
die \"psa+poplevel: expected 0 warnings, got \" . scalar(\@w) . \": \@w\\n\" unless \@w == 0;

# 7. method=>'ssa' without poplevel => no warning
\@w = run_case('ssa_plain', 'simulate', { method => 'ssa' });
die \"ssa_plain: expected 0 warnings, got \" . scalar(\@w) . \": \@w\\n\" unless \@w == 0;

print \"issue 398 poplevel warning checks passed\\n\";
"
    RESULT_VARIABLE result
    OUTPUT_VARIABLE output
    ERROR_VARIABLE error
)

if(NOT result EQUAL 0)
    message(FATAL_ERROR "issue #398 unit test failed with ${result}:\n${output}${error}")
endif()
