# $Id: Expression.pm,v 1.7 2007/02/20 17:39:38 faeder Exp $

# updated by msneddon, 2009/11/04
#   -added if statement as built in function
#   -added binary logical operators, <,>.<=,>=,==,!=,~=,&&,||
#    to the basic functional parser, the toString function, and 
#    to the evaluate function

package Expression;

# pragmas
use strict;
use warnings;
no warnings 'redefine';
no warnings 'recursion';
use Storable qw(dclone);

# Perl Modules
use Class::Struct;
use FindBin;
use lib $FindBin::Bin;
use Scalar::Util ("looks_like_number");

# BNG Modules
use Param;
use ParamList;

#use POSIX qw/floor ceil/; # safer to use 'floor' and 'ceil' instead of 'int'
use POSIX qw/floor/; # 'floor' and 'ceil' not supported by muParser. Use 'floor' for 'rint'.
use Math::Trig qw(tan asin acos atan sinh cosh tanh asinh acosh atanh pi); 
use List::Util qw(min max sum);

struct Expression =>
{
    Type    => '$',    # Valid types are 'NUM', 'VAR', 'FunctionCall', '+', '-', '*', '/', '^', '**',
                       # '>','<','>=','<=','==','!=','~=','&&','||','!','~'
    Arglist => '@',
    Err     => '$',
    # AS-2021 - old TFUN attributes (kept for backward compatibility)
    tfunFile => '$',
    ctrName => '$',
    # New tfun attributes (lowercase syntax)
    tfunData => '$',    # Hash ref with tfun configuration
    # AS-2021
};


# NOTE: it's weird that some built-in functions with names (like exp, cos, etc) are handled
#  differently than built-ins with operator symbols (like +, -, etc).  We could really simplify this.
#  --Justin
# Supported most muParser built-in functions. --LAH 
# See http://muparser.sourceforge.net/mup_features.html#idDef2 for the complete list.
my %functions =
(
  "_pi"   => { FPTR => sub { pi },                   NARGS => 0 }, # <pi>
  "_e"    => { FPTR => sub { exp(1) },               NARGS => 0 }, # <exponentiale> (MathML 2.0)
  "time"  => { FPTR => sub 
  	{ 
  		if (defined($BNGModel::GLOBAL_MODEL->time)) 
  		{$BNGModel::GLOBAL_MODEL->time} 
  		else {0} 
  	}, 												 NARGS => 0 }, # ???
  "exp"   => { FPTR => sub { exp( $_[0] ) },         NARGS => 1 }, # <exp/> (MathML 2.0)
  "ln"    => { FPTR => sub { log( $_[0] ) },         NARGS => 1 }, # <ln/>
  "log10" => { FPTR => sub { log($_[0])/log(10) },   NARGS => 1 }, # <log/>
  "log2"  => { FPTR => sub { log($_[0])/log(2) },    NARGS => 1 }, # <log/><logbase><cn>2</cn></logbase>
  "abs"   => { FPTR => sub { abs( $_[0] ) },         NARGS => 1 }, # <abs/>
# "int"   => { FPTR => sub { int( $_[0] ) },         NARGS => 1 }, # deprecated!
# "floor" => { FPTR => sub { floor( $_[0] ) },       NARGS => 1 }, # not supported by muParser
# "ceil"  => { FPTR => sub { ceil( $_[0] ) },        NARGS => 1 }, # not supported by muParser
  "rint"  => { FPTR => sub { floor( $_[0] + 0.5 ) }, NARGS => 1 }, # requires special handling (see toMathMLString)
  "sqrt"  => { FPTR => sub { sqrt( $_[0] ) },        NARGS => 1 }, # <root/>
  "cos"   => { FPTR => sub { cos( $_[0] ) },         NARGS => 1 }, # <cos/>
  "sin"   => { FPTR => sub { sin( $_[0] ) },         NARGS => 1 }, # <sin/>
  "tan"   => { FPTR => sub { tan( $_[0] ) },         NARGS => 1 }, # <tan/>
  "asin"  => { FPTR => sub { asin( $_[0] ) },        NARGS => 1 }, # <arcsin/>
  "acos"  => { FPTR => sub { acos( $_[0] ) },        NARGS => 1 }, # <arccos/>
  "atan"  => { FPTR => sub { atan( $_[0] ) },        NARGS => 1 }, # <arctan/>
  "sinh"  => { FPTR => sub { sinh( $_[0] ) },        NARGS => 1 }, # <sinh/>
  "cosh"  => { FPTR => sub { cosh( $_[0] ) },        NARGS => 1 }, # <cosh/>
  "tanh"  => { FPTR => sub { tanh( $_[0] ) },        NARGS => 1 }, # <tanh/>
  "asinh" => { FPTR => sub { asinh( $_[0] ) },       NARGS => 1 }, # <arcsinh/> (MathML 2.0)
  "acosh" => { FPTR => sub { acosh( $_[0] ) },       NARGS => 1 }, # <arccosh/> (MathML 2.0)
  "atanh" => { FPTR => sub { atanh( $_[0] ) },       NARGS => 1 }, # <arctanh/> (MathML 2.0)
  "if"    => { FPTR => sub { if($_[0]) { $_[1] } else { $_[2] } }, NARGS => 3 }, # requires special handling (see toMathMLString)
  "min"   => { FPTR => sub { min(@_) },              NARGS => scalar(@_) }, # <min/>
  "max"   => { FPTR => sub { max(@_) },              NARGS => scalar(@_) }, # <max/>
  "sum"   => { FPTR => sub { sum(@_) },              NARGS => scalar(@_) }, # <sum/>
  "avg"   => { FPTR => sub { sum(@_)/scalar(@_) },   NARGS => scalar(@_) }, # <mean/>
  "mratio" => { FPTR => sub { Mratio($_[0],$_[1],$_[2]) }, NARGS => 3 },
  "TFUN" => { FPTR => sub { TFUN($_[0], $_[1]) }, NARGS => 2 }, # AS-2021, old uppercase TFUN (backward compat)
  "tfun" => { FPTR => sub { tfun_placeholder(@_) }, NARGS => -1 }, # New lowercase tfun with variable args
);

# AS-2021 TFUN stuff
sub TFUN
{
    # this function is supposed to indicate NFsim that it needs to 
    # load the file in the second argument. Then use the observable 
    # given by the first argument to compare to the first column given 
    # in the file and pull values from the second column.
    my $obs = shift @_;
    my $file = shift @_;

    print "WARNING: Evaluating a TFUN function outside of NFsim. " .
          "Returning the first argument as a stub value.\n";

    return $obs;
}

# New tfun placeholder - actual evaluation happens in simulators
sub tfun_placeholder
{
    # This is a placeholder that should never be called during evaluation
    # The tfun will be handled specially by the parser and simulators
    print "WARNING: tfun_placeholder evaluated outside of supported simulators.\n";
    print "         Returning the first argument (or 0) as a stub value.\n";
    return @_ ? $_[0] : 0;
}

# Parse tfun() arguments directly from $$sptr positioned just after "tfun(".
# Advances $$sptr past the matching closing ')' and returns (\%tfun_data, $err).
# Supports both file-based and inline data:
#   tfun('file.tfun')                    - file-based, time-indexed (default)
#   tfun('file.tfun', time)              - file-based, explicit time index
#   tfun('file.tfun', x)                 - file-based, parameter/observable/function indexed
#   tfun([x], [y], index)                - inline data
#   tfun(..., method=>"linear")          - with method option
sub parse_tfun_args
{
    my $sptr = shift;  # Reference to remaining expression string just after "tfun("
    my %tfun_data;

    my $str = $$sptr;
    my $depth = 1;
    my $pos = 0;
    my $args = '';
    my $in_quote = '';

    while ($pos < length($str) && $depth > 0) {
        my $char = substr($str, $pos, 1);
        if ($in_quote ne '') {
            $args .= $char;
            if ($char eq $in_quote) {
                $in_quote = '';
            }
        } elsif ($char eq '"' || $char eq "'") {
            $in_quote = $char;
            $args .= $char;
        } elsif ($char eq '(') {
            $depth++;
            $args .= $char;
        } elsif ($char eq ')') {
            $depth--;
            $args .= $char if $depth > 0;
        } else {
            $args .= $char;
        }
        $pos++;
    }

    if ($depth != 0) {
        return (undef, "Unbalanced parentheses in tfun() call");
    }

    # Consume arguments and closing ')' from $$sptr
    $$sptr = substr($str, $pos);

    # Split top-level comma-separated arguments (respecting brackets, parens, quotes)
    my @parts;
    my $bracket_depth = 0;
    my $paren_depth = 0;
    my $current = '';
    $in_quote = '';

    for my $char (split //, $args) {
        if ($in_quote ne '') {
            $current .= $char;
            if ($char eq $in_quote) {
                $in_quote = '';
            }
        } elsif ($char eq '"' || $char eq "'") {
            $in_quote = $char;
            $current .= $char;
        } elsif ($char eq '[') {
            $bracket_depth++;
            $current .= $char;
        } elsif ($char eq ']') {
            $bracket_depth--;
            $current .= $char;
        } elsif ($char eq '(') {
            $paren_depth++;
            $current .= $char;
        } elsif ($char eq ')') {
            $paren_depth--;
            $current .= $char;
        } elsif ($char eq ',' && $bracket_depth == 0 && $paren_depth == 0) {
            push @parts, $current;
            $current = '';
        } else {
            $current .= $char;
        }
    }
    push @parts, $current if $current ne '';

    # Clean up whitespace
    @parts = map { s/^\s+|\s+$//gr } @parts;

    unless (@parts) {
        return (undef, "Empty tfun() call");
    }

    # Determine mode: file-based or inline
    if ($parts[0] =~ /^['"]/) {
        # File-based mode
        $tfun_data{mode} = 'file';
        my $file = $parts[0];
        $file =~ s/^['"]|['"]$//g;  # Remove quotes
        $tfun_data{file} = $file;

        # Index (default to 'time' if not specified)
        if (scalar(@parts) >= 2 && $parts[1] !~ /method\s*=>/) {
            $tfun_data{index} = $parts[1];
            # Check for method in third argument
            if (scalar(@parts) >= 3 && $parts[2] =~ /method\s*=>\s*["'](\w+)["']/) {
                $tfun_data{method} = $1;
            }
        } else {
            $tfun_data{index} = 'time';  # Default
            # Check for method in second argument
            if (scalar(@parts) >= 2 && $parts[1] =~ /method\s*=>\s*["'](\w+)["']/) {
                $tfun_data{method} = $1;
            }
        }
    } elsif ($parts[0] =~ /^\[/) {
        # Inline mode
        $tfun_data{mode} = 'inline';

        # Parse x array
        my $x_str = $parts[0];
        $x_str =~ s/^\[|\]$//g;
        my @x_vals = split(/,/, $x_str);
        @x_vals = map { s/^\s+|\s+$//gr } @x_vals;
        $tfun_data{x_vals} = \@x_vals;

        # Parse y array
        if (scalar(@parts) >= 2) {
            my $y_str = $parts[1];
            $y_str =~ s/^\[|\]$//g;
            my @y_vals = split(/,/, $y_str);
            @y_vals = map { s/^\s+|\s+$//gr } @y_vals;
            $tfun_data{y_vals} = \@y_vals;

            # Validate inline tfun data (per wshlavacek's requirements in issue #278)
            for my $val (@x_vals, @y_vals) {
                unless ($val =~ /^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$/) {
                    return (undef, "tfun() data values must be numeric (including scientific notation), got: '$val'");
                }
            }

            if (scalar(@x_vals) != scalar(@y_vals)) {
                return (undef, "tfun() xData and yData must have equal lengths (got " .
                        scalar(@x_vals) . " and " . scalar(@y_vals) . " values)");
            }

            for my $i (1..$#x_vals) {
                if ($x_vals[$i] <= $x_vals[$i-1]) {
                    return (undef, "tfun() xData must be strictly increasing, but " .
                            "x[$i]=$x_vals[$i] <= x[" . ($i-1) . "]=$x_vals[$i-1]");
                }
            }
        } else {
            return (undef, "tfun() inline mode requires both x and y arrays");
        }

        # Index (required for inline)
        if (scalar(@parts) >= 3 && $parts[2] !~ /method\s*=>/) {
            $tfun_data{index} = $parts[2];
            # Check for method in fourth argument
            if (scalar(@parts) >= 4 && $parts[3] =~ /method\s*=>\s*["'](\w+)["']/) {
                $tfun_data{method} = $1;
            }
        } else {
            return (undef, "tfun() inline mode requires index argument");
        }
    } else {
        return (undef, "Unable to parse tfun() syntax");
    }

    # Default method if not specified
    $tfun_data{method} = 'linear' unless exists $tfun_data{method};

    return (\%tfun_data, '');
}

# Check recursively whether an expression contains any tfun() node
sub hasTfun
{
    my $expr = shift;
    return 0 unless defined $expr && ref $expr eq 'Expression';
    return 1 if (defined $expr->Type && $expr->Type eq 'TFUN') || defined $expr->tfunData;
    foreach my $arg ( @{$expr->Arglist} ) {
        if ( ref $arg eq 'Expression' && $arg->hasTfun() ) {
            return 1;
        }
    }
    return 0;
}

# Return the first tfunData hashref found in this expression tree (for single-tfun XML export)
sub findTfunData
{
    my $expr = shift;
    return undef unless defined $expr && ref $expr eq 'Expression';
    return $expr->tfunData if defined $expr->tfunData;
    foreach my $arg ( @{$expr->Arglist} ) {
        if ( ref $arg eq 'Expression' ) {
            my $data = $arg->findTfunData();
            return $data if defined $data;
        }
    }
    return undef;
}

# Deep structural comparison of two tfunData hashrefs
sub tfunData_equivalent
{
    my ($d1, $d2) = @_;
    return 0 unless defined $d1 && defined $d2;
    return 0 unless ($d1->{mode} // '') eq ($d2->{mode} // '');
    return 0 unless ($d1->{index} // '') eq ($d2->{index} // '');
    return 0 unless ($d1->{method} // 'linear') eq ($d2->{method} // 'linear');

    if ( $d1->{mode} eq 'file' ) {
        return ($d1->{file} // '') eq ($d2->{file} // '') ? 1 : 0;
    }
    elsif ( $d1->{mode} eq 'inline' ) {
        my $x1 = $d1->{x_vals} || [];
        my $x2 = $d2->{x_vals} || [];
        my $y1 = $d1->{y_vals} || [];
        my $y2 = $d2->{y_vals} || [];
        return 0 unless scalar(@$x1) == scalar(@$x2) && scalar(@$y1) == scalar(@$y2);
        for ( my $i = 0; $i < @$x1; ++$i ) {
            return 0 unless $x1->[$i] == $x2->[$i] && $y1->[$i] == $y2->[$i];
        }
        return 1;
    }
    return 0;
}
# AS-2021

sub Mratio
{
	# Original Fortran code written by William Hlavacek (2018)
	# Converted to Python and then Perl by Leonard A. Harris (2019)
	my $a = shift @_;
	my $b = shift @_;
	my $z = shift @_;
	# c This routine calculates the ratio M(a+1,b+1,z)/M(a,b,z) 
	# c as a continued fraction f in the class of Gauss's continued fraction 
	# c [Gauss CF (1813)]
	# c using the modified method of Lentz WJ (1976) [Applied Optics 15:668-671]
	# c [Thompson IJ, Barnett AR (1986) J Comput Phys 64: 490-509].
	# c M(a,b,z) = {}_1F_1(a;b;z) is Kummer's (confluent hypergeometric) function 
	# c [Kummer EE (1837) Crelle's Journal 17:228-242].
	# c In general, we take f to have the following form:
	# c f = q_0 + \frac{p_1}{q_1 +} \frac{p_2}{q_2 +} \frac{p_3}{q_3 +} \cdots
	# c For the ratio of interest,
	# c p_1 = 1
	# c p_2 = z*[a-(b+0)]/[(b+0)*(b+1)]
	# c p_3 = z*(a+1)    /[(b+1)*(b+2)]
	# c p_4 = z*[a-(b+1)]/[(b+2)*(b+3)]
	# c p_5 = z*(a+2)    /[(b+3)*(b+4)]
	# c q_0 = 0
	# c q_j = 1 for j = 1, 2, ...
	# c [Van Vleck EB (1901) Ann Math 3: 1-18].
	#       implicit none
	# c argument
	#       double precision a,b,z
	# c parameter
	#       double precision eps,tiny
	#       parameter(eps=1.0d-16,tiny=1.0d-32)
    my $eps = 1e-16;
    my $tiny = 1e-32;
	# c local
	#       integer j,iodd,ieven
	#       integer odd,oddsave,even,evensave
	#       double precision f,fsave,C,Csave,D,Dsave,err
	#       double precision p,q,num,den,Delta
	# 
	# c initialize
	# c In general, we set f_0 = q_0. 
	# c However, if q_0 = 0, we set f_0 = tiny instead.
	# c We then set C_0 = f_0 and D_0 = 0.
    my $fsave = $tiny;
    my $Csave = $fsave;
    my $Dsave = 0.0;
      
	# c We set err to a value greater than eps.
    my $err = 1.0 + $eps;
           
    my $odd= 1;
    my $even= 0;
    my $iodd= 0;
    my $ieven= 0;
    my $j=0;
    my $f; # return value
    while($err > $eps){
        $j=$j+1;
        my $p;
		# c calculate p_j and q_j
		#         
		# c p_1 = 1
		# c p_j = num_j/den_j for j = 2, 3, ...
		# c den_j = [b+(j-2)]*[b+(j-1)] for j = 2, 3, ...
		# c if j>1 is even, then num_j = z*[a-(b+(j-2)/2)] = z*(a-(b+ieven-1))
		# c if j>1 is odd, then num_j = z*[a+(j-1)/2] = z*(a+iodd)
        if($j == 1){
            $p=1.0;
        }
        elsif($j > 1){
            my $den=($b+($j-2))*($b+($j-1));
            my $num;
            if($odd == 1){
                $iodd=$iodd+1;
                $num=$z*($a+$iodd);
            }
            elsif($even == 1){
                $ieven=$ieven+1;
                $num=$z*($a-($b+($ieven-1)));
            }
            else{
                print "Error: iodd=$iodd, ieven=$ieven\n";
                exit 1;
            }
            $p=$num/$den;
        }
        else{
            print "Error: j=$j\n";
            exit 1;
        }
        
		# c q_j = 1 for j = 1, 2, ...  
        my $q=1.0;
        
		# c calculate jth terms in recurrence relations
		# c C_j = q_j + p_j/C_{j-1}
		# c D_j = 1/(q_j + p_j*D_{j-1}) 
        my $D=$q+$p*$Dsave;
        if(abs($D) < $tiny){
            $D=$tiny;
        }
        my $C=$q+$p/$Csave;
        if(abs($C) < $tiny){
            $C=$tiny;
        }
        $D=1.0/$D; 
        
		# c current approximation
		# c f_j = C_j*D_j*f_{j-1}
        my $Delta=$C*$D;
        $f=$Delta*$fsave;
        
		# c if Delta is sufficiently close to 1, then the current approximation is acceptable.
        $err=abs($Delta-1.0);

		# c prepare for next iteration
        $fsave=$f;
        $Csave=$C;
        $Dsave=$D;
        my $oddsave=$odd;
        my $evensave=$even;
        $odd=$evensave;
        $even=$oddsave;
    }
    return $f;
}

my $MAX_LEVEL = 500;    # Prevent infinite loop due to dependency loops

# this hash maps operators to the min and max number of arguments
my %NARGS = ( '+'  => { 'min'=>2           }, # <plus/>
              '-'  => { 'min'=>1           }, # <minus/>
              '*'  => { 'min'=>2           }, # <times/>
              '/'  => { 'min'=>2           }, # <divide/>
              '^'  => { 'min'=>2, 'max'=>2 }, # <power/>
              '**' => { 'min'=>2, 'max'=>2 }, # Not supported by muParser
              '&&' => { 'min'=>2           }, # <and/>
              '||' => { 'min'=>2           }, # <or/>
              '<'  => { 'min'=>2, 'max'=>2 }, # <lt/>
              '>'  => { 'min'=>2, 'max'=>2 }, # <gt/>
              '<=' => { 'min'=>2, 'max'=>2 }, # <leq/>
              '>=' => { 'min'=>2, 'max'=>2 }, # <geq/>
              '!=' => { 'min'=>2, 'max'=>2 }, # <neq/>
              '~=' => { 'min'=>2, 'max'=>2 }, # Not supported by muParser
              '==' => { 'min'=>2, 'max'=>2 }, # <equivalent/> (MathML 2.0)
              '!'  => { 'min'=>1, 'max'=>1 }, # Not supported by muParser
              '~'  => { 'min'=>1, 'max'=>1 }  # Not supported by muParser
            );

# muParser operators
# ------------------
# +   addition	 
# -   subtraction	 
# *   multiplication	 
# /   division	 
# ^   raise x to the power of y	 
# &&  logical and	 
# ||  logical or	 
# <   less than	 
# >   greater than	 
# <=  less or equal	 
# >=  greater or equal	 
# !=  not equal	 
# ==  equal	 


# this regex matches param names (letter followed optional by word characters)
my $PARAM_REGEX  = '^\w+$';


###
###
###

sub isBuiltIn
{
	my $name = shift @_;
	return (exists $functions{$name} ? 1 : 0);
}

###
###
###


# get a recursive copy of an expression.
#   Note that the recursion does not descend past VAR and FunctionCall type expressions.
#   Returns a reference to the clone and any error messages.
sub clone
{
    return (dclone(shift), '');
}




###
###
# create a new expression from a number or a param name
sub newNumOrVar
{
    my $value = shift @_;
    my $plist = (@_) ? shift @_ : undef;

    if ( looks_like_number($value) ) {
        my $expr = Expression->new();
        $expr->Type('NUM');
        $expr->Arglist( [$value] );
        $expr->Err( undef );
        return $expr;
    }

    if ( $value =~ /$PARAM_REGEX/ && ref $plist eq "ParamList" ) {
        my ($param, $err) = $plist->lookup( $value );
        if (defined $param) {
            my $expr = Expression->new();
            $expr->Type('VAR');
            $expr->Arglist( [$value] );
            $expr->Err( undef );
            return $expr;
        }
    }
    
    die "Expression::newNumOrVar() - Attempted but failed to create number or variable expression";
}


###
###
###


# Creates a new expression from a list of existing expressions.
# The type argument indicates the operation used to combine the expressions.
#   E.g. '+', '-', 'FunctionCall'.
# If the type is 'FunctionCall', then the first argument should be the name of
#   a built-in or user-defined function.
sub operate
{
    my ($type, $args, $plist) = @_;
   
    # can't do anything without arguments!
    unless (@$args) { return undef; }
    
    # operate is unhappy without a paramlist!
    unless (ref $plist eq 'ParamList') { return undef; }
    
    my $err;
    my $args_copy;
    
    # copy the arguments
    @$args_copy = @$args;
        
    # Check for the right number of arguments..
   
    # is this a function?
    if ( $type eq 'FunctionCall' )
    {
        # get function name (first argument)
        my $fcn_name = $args_copy->[0];

        # is this a built-in function?
        if ( defined $fcn_name  and  exists $functions{$fcn_name} )
        {   # correct number of arguments?
            return undef  unless ( $functions{$fcn_name}->{NARGS} == (@$args_copy - 1) );
        }   
        # or is this custom?
        else
        {
            # lookup function in parameter list
            (my $fcn_param, $err) = $plist->lookup( $fcn_name );
            if ( $err  or  !defined($fcn_param) ) {   return undef;   }

            if ( ref $fcn_param  ne 'Param'  or  $fcn_param->Type ne 'Function' )
            {   return undef;  }

            # correct number of arguments?
            unless (  @{$fcn_param->Ref->Args} == (@$args_copy - 1)  )
            {   return undef;   }
        }
        
        # clone arguments (not first argument, which is the fcn name)
        foreach my $arg ( @$args_copy[1..$#$args_copy] )
        {
            # clone argument, if it's an expression
            if ( ref $arg eq 'Expression' ) 
            {   ($arg, $err) = $arg->clone($plist);   }
        
            # if arg isn't an expression, try to create one  
            else      
            {   $arg = Expression::newNumOrVar( $arg );   }
    
            # check that are is still defined
            unless (defined $arg) { return undef; }
        }        
    }
    # or an operator?
    else
    {
        # check that the operator exists and has the right number of arguments      
        unless ( exists $NARGS{$type} )
        {   return undef;   }
        if (  (exists $NARGS{$type}->{min})  and  (($NARGS{$type}->{min}) > (@$args_copy))  )
        {   return undef;   } 
        if (  (exists $NARGS{$type}->{max})  and  (($NARGS{$type}->{max}) < (@$args_copy))  )
        {   return undef;   }
        
        # clone arguments
        foreach my $arg ( @$args_copy )
        {
            # clone argument, if it's an expression
            if ( ref $arg eq 'Expression' ) 
            {   ($arg, $err) = $arg->clone($plist);   }
        
            # if arg isn't an expression, try to create one  
            else      
            {   $arg = Expression::newNumOrVar($arg,$plist);   }
    
            # check that are is still defined
            unless (defined $arg) { return undef; }  
        }             
    }
            
    # return undefined if there were any errors
    if ($err) { return undef; }
   
    # create the new expression
    my $expr = Expression->new();
    $expr->Type( $type );
    $expr->Arglist( $args_copy );
    $expr->Err( undef );
    
    # return reference to expression!
    return $expr;
}


###
###
###


# load an expression by parsing a string
{
    my $string_sav;
    my $variables = {};
    my $allowForward = 0;


    sub setAllowForward
    {
        my $expr = shift @_;
        $allowForward = shift @_;
    }


    sub readString
    {
        # get arguments
        my $expr      = shift @_;
        my $sptr      = shift @_;
        my $plist     = @_ ? shift @_ : undef;
        my $end_chars = @_ ? shift @_ : '';
        my $level     = @_ ? shift @_ : 0;
        
        my $err       = '';
        my $ops_bi    = '\*\*|[+\-*/^]|>=|<=|[<>]|==|!=|~=|&&|\|\|';
        my $ops_un    = '[+\-!~]';

        if ( $level==0 )
        {
            $string_sav = $$sptr;
            %$variables  = ();
        }

        # AS-2021
        # my $fstr;
        my $ctrName;
        # Pre-parse expression for TFUNC to remove string argument
        if ($$sptr =~ /TFUN\(.*\)/) 
        {
            # check to see if we have one or two arguments
            if ($$sptr =~ s/TFUN\(\s*([^\)\,]*)\s*,\s*[\'\"]\s*([^\)]*)\s*[\'\"]\s*\)/__TFUN_VAL__/) {
                # two arguments, first one is observable,
                # second is file
                $ctrName = $1;
                $expr->tfunFile($2);
                # $fstr = $2;
                $expr->ctrName($ctrName);
                $$sptr =~ s/__TFUN_VAL__/TFUN\($ctrName\)/;
            } 
            # else {
            #     print "I can't parse the arguments given to TFUN function: ".$$sptr."\n";
            #     exit 1
            # }
            # this is for single argument TFUN parsing, unhooking this for now
            # elsif ($$sptr =~ s/TFUN\(\s*(.*)\s*\)/$1/) {
            #     # we have a single file argument
            #     $expr->ctrName($1);
            #     $fstr = $1;
            #     if ($fstr =~ s/(\".*\")//) {
            #         $expr->tfunFile($1);
            #     } elsif ($fstr =~ s/(\'.*\')//) {
            #         $expr->tfunFile($1);
            #     } else {
            #         print "I can't parse the file given to TFUN function: ".$fstr."\n";
            #         exit 1
            #     }
        }
        # AS-2021

        # Lowercase tfun() calls are parsed directly as first-class TFUN AST nodes
        # in the token loop below (see issue #392).

        # parse string into form expr op expr op ...
        # a+b*(c+d)
        # -5.0e+3/4
        my $last_read       = '';
        my $expr_new        = '';
        my @list            = ();
        my $expect_op       = 0;
        my $assign_var_name = '';
        while ( $$sptr ne '' )
        {
            # OPERATORS
            if ($expect_op)
            {
                # Binary operator
                if ( $$sptr =~ s/^\s*($ops_bi)// )
                {
                    my $express = Expression->new( Type=>$1 );
                    push @list, $express;
                    $expect_op = 0;
                    next;
                }
    
                # Assignment using '='.  Valid syntax is PARAM = EXPRESSION
                # NOTE: this really stops the current expression (which should be a PARAM) and
                #  starts parsing a RHS expression which will be assigned to PARAM.
                elsif ( $$sptr =~ s/^\s*=// )
                {
                    # Check that only preceding argument is variable
                    unless ( @list==1 )
                    {  return "Invalid assignment syntax (VAR = EXPRESSION) in $string_sav at $$sptr";  }

                    my $param      = $list[0];
                    my $param_name = $param->Arglist->[0];
                    
					# Make sure parameter name not the same as built-in functions --Leonard
					if ( exists $functions{ $param_name } ){
						return "Cannot use built-in function name '$param_name' as a parameter name.";
					}
					
                    unless ( $param->Type eq 'VAR' )
                    {   return "Attempted assignment to non-variable type in $string_sav at $$sptr.";   }

                    # save old variables
                    my $old_variables;
                    %{$old_variables} = %{$variables};
                    %{$variables} = ();
                    # save old string_sav
                    my $old_string_sav = $string_sav;

                    # Read remainder as expression
                    my $rhs = Expression->new();
                    $err = $rhs->readString( $sptr, $plist, $end_chars, $level + 1 );
                    if ($err) {  return $err;  }

                    # check for recursive definitions
                    if ( exists $variables->{$param_name} )
                    {  return "Parameter $param_name is defined recursively.";  }

                    # fetch old variables and string_sav
                    %{$variables} = %{$old_variables};
                    $string_sav = $old_string_sav;

                    # assign the rhs expression to the parameter $vname
                    $plist->set( $param_name, $rhs );
                    last;
                }
    
                # Look for end characters
                elsif ( $end_chars  and  ( $$sptr =~ /^\s*[${end_chars}]/ ) )
                {   # end of expression
                    last;
                }
                else
                {   # nothing more to do
                    $$sptr =~ s/^\s*//;
                    if ( length($$sptr) > 0 )
                    {
                        return "Syntax error (invalid trailing characters) in $string_sav at $$sptr";
                    }
                    last;
                }
            }
    
            # Chop leading whitespace
            $$sptr =~ s/^\s*//;
    
            # look for a NUMBER
            if ( my $num_expr = getNumber($sptr) )
            {
                push @list, $num_expr;
                $expect_op = 1;
                next;
            }
    
            # look for a function call
            if ( $$sptr =~ s/^($ops_un)?\s*(\w+)\s*\(// )
            {
                my $express_u;
                if ( my $op = $1 )
                {   # (optional) UNARY OP at start of expression, as in -a + b, or -a^2
                    $express_u = Expression->new( Type=>$1 );
                }

                my $name  = $2;

                # Parse lowercase tfun(...) directly as a first-class TFUN AST node
                if ( $name eq 'tfun' )
                {
                    my ($tfun_data, $tfun_err) = parse_tfun_args($sptr);
                    if ( $tfun_err ) { return $tfun_err; }

                    my $index = $tfun_data->{index};
                    unless ( defined $index && $index =~ /^[A-Za-z_]\w*$/ )
                    {
                        return "tfun() index '$index' must be a single variable name ('time', a parameter, observable, or function), not an expression";
                    }

                    if ( $index ne 'time' && $index ne 't' )
                    {
                        if ($plist)
                        {
                            my ($idx_param) = $plist->lookup($index);
                            unless ( defined $idx_param )
                            {
                                if ($allowForward) { $plist->set($index); }
                                else { return "Can't reference undefined tfun() index '$index'"; }
                            }
                        }
                        ++($variables->{$index});
                    }

                    my $express = Expression->new( Type => 'TFUN', Arglist => [], tfunData => $tfun_data );
                    if ( defined $express_u )
                    {
                        push @{$express_u->Arglist}, $express;
                        push @list, $express_u;
                    }
                    else
                    {   push @list, $express;   }

                    $expect_op = 1;
                    next;
                }

                my @fargs = ();
                my $type  = '';
                my $nargs;
                my ($param, $err);
                if ($plist)
                { 
                    ($param, $err) = $plist->lookup($name); 
                }
                if ( exists $functions{$name} )
                {
                    $type  = "B";
                    $nargs = $functions{$name}->{NARGS};
                }
#                elsif ( $param  and  ($param->Type eq 'Observable') )
                elsif ( $param  and defined $param->Type and ($param->Type eq 'Observable') )
                {
                    $type = "O";
                    # number of args may be zero or one.
                }
#                elsif ( $param  and  ($param->Type eq 'Function') )
                elsif ( $param  and defined $param->Type and ($param->Type eq 'Function') )
                {
                    $type  = "F";
                    $nargs = scalar( @{ $param->Ref->Args } );
                }
                else
                {
					unless ( defined $param )
					{
	                    if ($allowForward)
	                    { $plist->set($name); }
	                    else
	                    {
	                        return "Function $name is not a built-in function, Observable, or defined Function";
	                    }
					}
                }
    
                # Read arguments to function
                while (1)
                {
                    my $express = Expression->new();
                    $err = $express->readString( $sptr, $plist, ',\)', $level + 1 );
                    if ($err) { return $err; }
                    if ($express->Type) { push @fargs, $express; }
                    
                    if ( $$sptr =~ s/^\)// )
                    {   last;   }
                    elsif ( $$sptr =~ s/^,// )
                    {   next;   }
                }
    
                # Check Argument list for consistency with function
                if ( $type eq "O" )
                {
                    $nargs= scalar(@fargs);
                    if  ($nargs>1){
                        return ("Observables $name is called with too many arguments");
                    }
                    elsif ($nargs==1)
                    {
                        # Argument must be VAR
                        if ($fargs[0]->Type ne "VAR"){
                            return("Argument to observable must be a variable");
                        }
                        # Argument to Observable must be Local type
                        (my $lv) = $plist->lookup($fargs[0]->Arglist->[0]);
                        if ($lv->Type ne "Local"){
                            return( "Argument to observable must be a local variable" );
                        }
                    }
                }
                else
                {
#					if ( $param  and  ($nargs != @fargs) )
					if ( $type ne '' and $param  and  ($nargs != @fargs) )
                    {   return "Incorrect number of arguments to function $name";   }
                }
                my $express = Expression->new( Type=>'FunctionCall', Arglist=>[$name, @fargs] );

                if (defined $express_u)
                {
                    push @{$express_u->Arglist}, $express;
                    push @list, $express_u;
                } 
                else
                {   push @list, $express;   }

                $expect_op = 1;
                next;
            }
    
            # VARIABLE
            elsif ( $$sptr =~ s/^($ops_un)?\s*(\w+)// )
            {
                my $express_u;
                if ( my $op = $1 )
                {   # (optional) UNARY OP at start of expression, as in -a + b, or -a^2
                    $express_u = Expression->new( Type=>$1 );
                }
                my $name = $2;

                # Validate against ParamList, if present
                if ($plist)
                {
                    # Create and set variable if next token is '='
                    # otherwise create referenced variable but leave its Expr unset
                    unless ( $$sptr =~ /^\s*=/ )
                    {
                        my ( $param, $err ) = $plist->lookup($name);
                        unless ( defined $param )
                        {
                            if ($allowForward)
                            {   $plist->set($name);   }
                            else
                            {   return "Can't reference undefined parameter $name";   }
                        }
                    }
                }
                else
                {   return "No parameter list provided";   }

                my $express = Expression->new( Type=>'VAR', Arglist=>[$name] );
                ++($variables->{$name});

                if (defined $express_u)
                {
                    push @{$express_u->Arglist}, $express;
                    push @list, $express_u;
                } 
                else
                {   push @list, $express;   }

                $expect_op = 1;
                next;
            }

            # Get expression enclosed in parentheses
            elsif ( $$sptr =~ s/^($ops_un)?\s*\(// )
            {
                my $express_u;
                if ( my $op = $1 )
                {   # (optional) UNARY OP at start of expression, as in -a + b, or -a^2
                    $express_u = Expression->new( Type=>$1 );
                }
                my $express = Expression->new();
                $err = $express->readString( $sptr, $plist, '\)', $level + 1 );
                if ($err) {  return ($err);  }
                unless ( $$sptr =~ s/^\s*\)// )
                {   return "Missing end parentheses in $string_sav at $$sptr";   }
    
                #printf "express=%s %s\n", $express->toString($plist), $$sptr;
                if (defined $express_u)
                {
                    push @{$express_u->Arglist}, $express;
                    push @list, $express_u;
                } 
                else
                {   push @list, $express;   }

                $expect_op = 1;
                next;
            }
            elsif ( $end_chars  and  ($$sptr =~ /^\s*[${end_chars}]/) )
            {   last;   }
          
            # ERROR
            else
            {   return "Expecting operator argument in $string_sav at $$sptr";   }
        }

        # Transform list into expression preserving operator precedence
        if (@list) { $expr->copy(arrayToExpression(@list)); }

        return $err;
    }
}


###
###
###




# check if expression depends on parameter "varname"
sub depends
{
    my $expr    = shift;
    my $plist   = shift;
    my $varname = shift;
    my $level   = (@_) ? shift : 0;
    my $dep     = (@_) ? shift : {};

    my $retval = '';
    my $err    = '';

    my $type = $expr->Type;
    if ( $type eq 'NUM' )
    {
        # this expression is a number: no dependency on varname
    }
    elsif ( $type eq 'TFUN' )
    {
        my $data = $expr->tfunData;
        if ( $data && defined $data->{index} && $data->{index} ne 'time' && $data->{index} ne 't' )
        {
            my $param_name = $data->{index};
            if ( exists $dep->{$param_name} and $dep->{$param_name} )
            {
                $err = sprintf "Cycle in parameter $param_name looking for dep in %s", $varname;
                print "$err\n";
                $retval = $param_name;
            }
            elsif ( $varname eq $param_name )
            {
                $retval = $param_name;
            }
            elsif ($plist)
            {
                (my $param) = $plist->lookup($param_name);
                if ( defined $param && defined $param->Expr )
                {
                    my $new_dep = { %$dep };
                    $new_dep->{$param_name} = 1;
                    (my $ret, $err) = $param->Expr->depends($plist, $varname, $level+1, $new_dep);
                    if ($ret)
                    {
                        $retval = $param_name . '->' . $ret;
                    }
                }
            }
        }
    }
    elsif ( $type eq 'VAR' )
    {
        # this expression is a parameter name: check if parameter depends on varname
        my $param_name = $expr->Arglist->[0];

        if ( exists $dep->{$param_name} and $dep->{$param_name} )
        {
            # cyclic dependency detected
            $err = sprintf "Cycle in parameter $param_name looking for dep in %s", $varname;
            print "$err\n";
            $retval = $param_name;
        }
        else
        {
            if ( $varname eq $param_name )
            {
                # the parameter is varname: we found a dependency!
                $retval = $param_name;
            }
            elsif ($plist)
            {
                # lookup parameter and see what it depends on..
                (my $param) = $plist->lookup($param_name);
                if ( defined $param )
                {
                    # copy dependency hash and pass it down
                    my $new_dep = { %$dep };
                    $new_dep->{$param_name} = 1;
                    (my $ret, $err) = $param->Expr->depends($plist, $varname, $level+1, $new_dep);
                    if ($ret)
                    {
                        $retval = $param_name . '->' . $ret;
                    }
                }
            }
        }
    }
    else
    {
        # this expression is an operator, function or observable
        # ..check if this depends on varname
        my @arglist = @{ $expr->Arglist };
        # Skip function name if this is a function
        if ( $type eq 'FunctionCall' ) {  shift @arglist;  }
        foreach my $arg (@arglist)
        {
            if (ref($arg) and $arg->can('depends')) {
                ($retval, $err) = $arg->depends($plist, $varname, $level + 1, $dep);
                last if $retval;
            }
        }
    }

    return ($retval, $err);
}



###
###
###



# copy the contents of this expression into a second expression.
#  NOTE: this is not recursive!!  use the clone method to get a recursive copy
sub copy
{
    my $edest   = shift;
    my $esource = shift;

    $edest->Type( $esource->Type );
    $edest->Arglist( [ @{ $esource->Arglist } ] );
    $edest->tfunData( $esource->tfunData );
    $edest->tfunFile( $esource->tfunFile ) if defined $esource->tfunFile;
    $edest->ctrName( $esource->ctrName )   if defined $esource->ctrName;
    return ($edest);
}



###
###
###


# evaluate an expression and return a numerical value
sub evaluate
{
    my $expr  = shift;
    my $plist = (@_) ? shift : undef;
    my $level = (@_) ? shift : 0;

    if ( $level > $MAX_LEVEL ) {  die "Max recursion depth $MAX_LEVEL exceeded.";  }

    my $val = undef;
    if ( $expr->Type eq 'NUM' )
    {
        $val = $expr->Arglist->[0];
    }
    elsif ( $expr->Type eq 'TFUN' )
    {
        $val = tfun_placeholder();
    }
    elsif ( $expr->Type eq 'VAR' )
    {        
        unless (defined $plist)
        {  die "Expression->evaluate: Error! Cannot evaluate VAR type without ParamList.";  }
    
        my $name = $expr->Arglist->[0];
        $val = $plist->evaluate( $name, [], $level+1 );
        unless (defined $val)
        {  die "Expression->evaluate: Error! Parameter $name is not defined!\n";  }
    }
    elsif ( $expr->Type eq 'FunctionCall' )
    {
        # first argument is function name
        my $name  = $expr->Arglist->[0];

        if ( exists $functions{$name} )
        {   # built-in function
            my $f = $functions{$name}->{FPTR};
            # evaluate all the remaining arguments
            my $eval_args = [];
            my $ii=1;
            while ( $ii < @{$expr->Arglist} )
            {
                push @$eval_args, $expr->Arglist->[$ii]->evaluate($plist, $level+1);
                ++$ii;
            }             
            $val = $f->(@$eval_args);
        }
        else
        {
            # user-defined function (anonymous or named)
            # eagerly evaluate arguments to prevent dynamic scoping issues
            my $eval_args = [];
            push @$eval_args, $name;
            my $ii = 1;
            while ( $ii < @{$expr->Arglist} )
            {
                my $arg_val = $expr->Arglist->[$ii]->evaluate($plist, $level+1);
                push @$eval_args, Expression->new( Type=>'NUM', Arglist=>[$arg_val] );
                ++$ii;
            }

            if ( ref $name eq "Function" )
            {   # anonymous function
                $val = $name->evaluate( $eval_args, $plist, $level+1);
            }
            else
            {   # lookup user-defined function in paramlist
                unless (defined $plist)
                {  die "Expression->evaluate: Error! Cannot evaluate user Function without ParamList.";  }

                $val = $plist->evaluate( $name, $eval_args, $level+1 );
            }
        }
    }
    else
    {
        my $operator = $expr->Type;

        # replace non-perl operators with the perl equivalents
        if    ( $operator eq '~=' ) {  $operator = '!=';  }
        elsif ( $operator eq '^'  ) {  $operator = '**';  }
        elsif ( $operator eq '~'  ) {  $operator = '!';   } 

        if ( @{$expr->Arglist} == 1 )
        {   # handle unary operators
            my $v = $expr->Arglist->[0]->evaluate($plist, $level+1);
            if    ( $operator eq '/' ) { $val = 1.0 / $v; }
            elsif ( $operator eq '-' ) { $val = -$v; }
            elsif ( $operator eq '+' ) { $val = +$v; }
            elsif ( $operator eq '!' ) { $val = !$v ? 1 : 0; }
            else {
                # fallback for math functions if they somehow end up here
                if ( exists $functions{$operator} ) {
                    my $f = $functions{$operator}->{FPTR};
                    $val = $f->($v);
                } else {
                    die "Expression->evaluate: Unrecognized unary operator $operator\n";
                }
            }
        }
        else
        {   # handle binary/n-ary operators
            # Note: && and || should implement short-circuiting!
            if ($operator eq '&&') {
                $val = 1;
                foreach my $arg (@{$expr->Arglist}) {
                    unless ($arg->evaluate($plist, $level+1)) { $val = 0; last; }
                }
            } elsif ($operator eq '||') {
                $val = 0;
                foreach my $arg (@{$expr->Arglist}) {
                    $val = $arg->evaluate($plist, $level+1);
                    if ($val) { $val = 1; last; }
                }
            } elsif ($operator eq '**') {
                # exponentiation is right-associative in Perl
                my $len = @{$expr->Arglist};
                $val = $expr->Arglist->[$len-1]->evaluate($plist, $level+1);
                for (my $i = $len - 2; $i >= 0; --$i) {
                    $val = $expr->Arglist->[$i]->evaluate($plist, $level+1) ** $val;
                }
            } else {
                $val = $expr->Arglist->[0]->evaluate($plist, $level+1);
                my $len = @{$expr->Arglist};
                for (my $i = 1; $i < $len; ++$i)
                {
                    my $next_val = $expr->Arglist->[$i]->evaluate($plist, $level+1);
                    if    ( $operator eq '+' )  { $val += $next_val; }
                    elsif ( $operator eq '-' )  { $val -= $next_val; }
                    elsif ( $operator eq '*' )  { $val *= $next_val; }
                    elsif ( $operator eq '/' )  { $val /= $next_val; }
                    elsif ( $operator eq '>' )  { $val = ($val >  $next_val) ? 1 : 0; }
                    elsif ( $operator eq '<' )  { $val = ($val <  $next_val) ? 1 : 0; }
                    elsif ( $operator eq '>=' ) { $val = ($val >= $next_val) ? 1 : 0; }
                    elsif ( $operator eq '<=' ) { $val = ($val <= $next_val) ? 1 : 0; }
                    elsif ( $operator eq '==' ) { $val = ($val == $next_val) ? 1 : 0; }
                    elsif ( $operator eq '!=' ) { $val = ($val != $next_val) ? 1 : 0; }
                    elsif ( $operator eq '&' )  { $val = ($val && $next_val) ? 1 : 0; }
                    elsif ( $operator eq '|' )  { $val = ($val || $next_val) ? 1 : 0; }
                    else { die "Expression->evaluate: Unrecognized operator $operator"; }
                }
            }
        }
    }

    return $val;
}



###
###
###



# Call this method to clone an expression and then descend into the expression
#  and evaluate any local observables.  The method returns the cloned variable
#  with local observables evaluated as numbers.  NOTE: this method will not
#  work correctly if observables haven't been computed prior to the call.
sub evaluate_local
{
    my $expr  = shift @_;
    my $plist = @_ ? shift @_ : undef;
    my $level = @_ ? shift @_ : 0;
    
    if ( $level > $MAX_LEVEL ) {  return (undef, "Max recursion depth $MAX_LEVEL exceeded.");  }
    unless (defined $plist)    {  die "Expression->evaluate_local: Error! Function called without required ParamList.";  }    
    
    # local variables
    my $local_expr = undef;
    my $err = '';

    # clone expression
    ($local_expr, $err) = $expr->clone( $plist, $level+1 );

    # evaluate local dependencies in arguments
    foreach my $arg ( @{$local_expr->Arglist} )
    {
        # only need to do this for expression arguments
        if ( ref $arg eq 'Expression' )
        {   $arg = $arg->evaluate_local($plist, $level+1);   }
    } 
   
    # some additional handling for Function expressions!
    if ( $expr->Type eq 'FunctionCall' )
    {
        # if local arguments are passed to this function, then we
        #  must go into the function and evaluate the local bits.  Then
        #  we need to create a clone of the function that has the local bits evaluated.
        #  Yuck!
        
        # First argument is the function name
        my $name = $expr->Arglist->[0];

        if ( ref $name eq "Function" )
        {   # anonymous function..
            my $fcn = $name;
            # get locally evaluated function
            my ($local_fcn, $elim_args) = $fcn->evaluate_local( $local_expr->Arglist, $plist, $level+1 );

            # if the local_fcn does not refer to observables of named functions,
            # then we can convert it to a constant expression
            my $dependencies = $local_fcn->Expr->getVariables($plist);
            if ( @{$local_fcn->Args}==0
                 and not exists $dependencies->{'Observable'}
                 and not exists $dependencies->{'Function'}
                 and not $local_fcn->Expr->hasTfun()   )
            {   # replace this fcn call with the localfcn expression
                $local_expr = $local_fcn->Expr;
            }                
            else
            {   # point this fcn call to the local expr
                $local_expr->Arglist->[0] = $local_fcn;
                # eliminate unused arguments
                foreach my $iarg (@$elim_args)
                {   splice @{$local_expr->Arglist}, $iarg, 1;   }
            }
        }
        elsif ( exists $functions{$name} )
        {
            # nothing to do
        }
        else
        {   # custom, named function 
            # lookup function parameter:
            (my $fcn_param) = $plist->lookup( $name );
            
            # Is this a true function or an observable??
            if ( $fcn_param->Type eq 'Function' )
            {                    
                # get locally evaluated function
                my ($local_fcn, $elim_args) = $fcn_param->Ref->evaluate_local( $local_expr->Arglist, $plist, $level+1 );

                # if the local_fcn does not refer to observables of named functions,
                # then we can convert it to a constant expression
                my $dependencies = $local_fcn->Expr->getVariables($plist);
                if ( @{$local_fcn->Args}==0
                     and not exists $dependencies->{'Observable'}
                     and not exists $dependencies->{'Function'}
                     and not $local_fcn->Expr->hasTfun()   )
                {   # replace this fcn call with the localfcn expression
                    $local_expr = $local_fcn->Expr;
                }                
                else
                {   # point this fcn call to the local expr
                    $local_expr->Arglist->[0] = $local_fcn;
                    # eliminate unused arguments
                    foreach my $iarg (@$elim_args)
                    {   splice @{$local_expr->Arglist}, $iarg, 1;   }
                }
            }
            # This function is Really an Observable!!    
            elsif ( $fcn_param->Type eq 'Observable' )
            {         
                if ( @{$expr->Arglist} > 1 )
                {
                    # get locally evaluated function
                    my $val = $fcn_param->Ref->evaluate( $local_expr->Arglist, $plist, $level+1 );      
           
                    # replace local expression with the evaluation
                    my $args = [ $val ];
                    $local_expr->Type('NUM');
                    $local_expr->Arglist($args);
                    $local_expr->Err(undef);
                }
            }
            # The reference type is not known, abort with error!
            else
            {   $err = "ERROR in Expression->evaluate_local(): expression is a function, but ref type is unknown!";   }   
        }
    }

    return $local_expr;
}



###
###
###


# check for local observable dependency, return true if found
sub checkLocalDependency
{
    my $expr  = shift;
    my $plist = shift;
    my $level = (@_) ? shift : 0;

    unless ( defined $plist )
    {   die "Expression->checkLocalDependency: Error! Missing argument ParamList!";   }
    

    # check dependence of arguments
    foreach my $arg ( @{$expr->Arglist} )
    {
        if ( ref $arg eq 'Expression' )
        {
            return 1  if ( $arg->checkLocalDependency( $plist, $level+1 ) );
        }
    }    
       
    if ( $expr->Type eq 'FunctionCall' )
    {    
        my $name = $expr->Arglist->[0];

        if ( ref $name eq "Function" )
        {   # anonymous function..
            my $fcn = $name;        
            return 1  if ( $fcn->checkLocalDependency( $plist, $level+1 ) );
        }
        elsif ( exists $functions{$name} )
        {
            # nothing to do
        }
        else
        {   # lookup custom function by name
            my ($fcn_param) = $plist->lookup( $expr->Arglist->[0] );
            # is this a true function or an observable?
            if ( $fcn_param->Type eq 'Function' ) 
            {   
                my $fcn = $fcn_param->Ref;            
                return 1  if ( $fcn->checkLocalDependency( $plist, $level+1 ) );
            }
            elsif ( $fcn_param->Type eq 'Observable' )
            {
                # function observables are locally dependent!!
                return (@{$expr->Arglist} > 1 ? 1 : 0);
            }
        }
    }
    
    return 0;
}


###
###
###


# check if two expressions are equivalent
sub equivalent
{
    my $expr1 = shift @_;
    my $expr2 = shift @_;
    my $plist = (@_) ? shift : undef;
    my $level = (@_) ? shift : 0;
  
    # make sure we have defined expressions!
    return 0  unless ( defined $expr1  and  ref $expr1 eq 'Expression' );
    return 0  unless ( defined $expr2  and  ref $expr2 eq 'Expression' );

    # shortcut: first check if we're looking at the same object
    return 1  if ( $expr1 == $expr2 );
    
    # check type equivalence
    return 0  unless ( $expr1->Type  eq  $expr2->Type );
    
    # check for equal number of arguments
    return 0  unless ( @{$expr1->Arglist} == @{$expr2->Arglist} );
    
    # now we have to look deeper into the arguments
    if    ( $expr1->Type eq 'NUM' )
    {
        # compare numbers
        return ( $expr1->Arglist->[0]  ==  $expr2->Arglist->[0] );
    }
    elsif ( $expr1->Type eq 'TFUN' )
    {
        return tfunData_equivalent( $expr1->tfunData, $expr2->tfunData );
    }
    elsif ( $expr2->Type eq 'VAR' )
    {
        # compare var names
        return ( $expr1->Arglist->[0]  eq  $expr2->Arglist->[0] );
    }
    elsif ( $expr2->Type eq 'FunctionCall' )
    {
        # compare function names (or refs)
        return 0  unless ( ref $expr1->Arglist->[0] eq ref $expr2->Arglist->[0] );
        return 0  unless ( $expr1->Arglist->[0] eq $expr2->Arglist->[0] );
    
        # check argument equivalence
        for ( my $i = 1;  $i < @{$expr1->Arglist};  ++$i )
        {   
            return 0
                unless ( Expression::equivalent($expr1->Arglist->[$i], $expr2->Arglist->[$i], $plist, $level+1) );
        }
    }
    else
    {
        # check argument equivalence
        for ( my $i = 0;  $i < @{$expr1->Arglist};  ++$i )
        {   
            return 0
                unless ( Expression::equivalent($expr1->Arglist->[$i], $expr2->Arglist->[$i], $plist, $level+1) );
        }
    }
    
    # return true if no differences have been found   
    return 1;
}


# Reconstruct tfun() call from tfunData
# This is used to replace the 0.0 placeholder in expressions
sub reconstruct_tfun_call
{
    my $data = shift;
    my $str = 'tfun(';

    if ($data->{mode} eq 'file') {
        # File-based: tfun('file.tfun', index, method=>"...")
        $str .= "'" . $data->{file} . "'";
        $str .= "," . $data->{index};
        if ($data->{method} && $data->{method} ne 'linear') {
            $str .= ',method=>"' . $data->{method} . '"';
        }
    }
    elsif ($data->{mode} eq 'inline') {
        # Inline: tfun([x...], [y...], index, method=>"...")
        $str .= "[" . join(",", @{$data->{x_vals}}) . "]";
        $str .= ",[" . join(",", @{$data->{y_vals}}) . "]";
        $str .= "," . $data->{index};
        if ($data->{method} && $data->{method} ne 'linear') {
            $str .= ',method=>"' . $data->{method} . '"';
        }
    }

    $str .= ')';
    return $str;
}


# write this expression as a string.
#  The expression is expanded up to the named Parameters and Functions.
sub toString
{
    my $expr   = shift;
    my $plist  = (@_) ? shift : undef;
    my $level  = (@_) ? shift : 0;
    my $expand = (@_) ? shift : 0;

    # simple error checking
    if ( $level > $MAX_LEVEL ) { die "Max recursion depth $MAX_LEVEL exceeded."; }
    if ( $expand  and  !$plist ) { die "Can't expand expression past parameters without a parameter list."; }

    # AS-2021
    if ( $expr->tfunFile ) { die "TFUN functions are not supported for non-NFsim simulators."; }
    # AS-2021

    # local variables
    my $err;
    my $string;
    
    # different handling depending on the type
    my $type = $expr->Type;
    if ( $type eq 'NUM' )
    {
        # if number, print the numerical value!
        $string = $expr->Arglist->[0];
        # A negative number that is an operand must keep its sign attached:
        # (-2)^k, not -2^k, which every reader takes as -(2^k) (issue #341).
        if ( $level  and  $string =~ /^-/ ) {  $string = '(' . $string . ')';  }
        #print "NUM=$string\n";
    }
    elsif ( $type eq 'TFUN' )
    {
        $string = reconstruct_tfun_call( $expr->tfunData );
    }
    elsif ( $type eq 'VAR' )
    {
        if ( $expand )
        {   # descend recursively into parameter!
            ( my $param, $err ) = $plist->lookup( $expr->Arglist->[0] );
            if (defined $param)
            {
                $string = $param->toString( $plist, $level+1, $expand );
            }
            else
            {
                $string = $expr->Arglist->[0];
            }
        }
        else
        {   # just write the parameter name
            $string = $expr->Arglist->[0];
        }
        #$string= $expr->evaluate($plist);
        #print "VAR=$string\n";
    }
    elsif ( $type eq 'FunctionCall' )
    {
        my $name = $expr->Arglist->[0];
        if ( $expand  or  (ref $name eq "Function") )
        {   # expand the function
            my @sarr = ($expr->Arglist->[0]);
            foreach my $i ( 1 .. $#{$expr->Arglist} )
            {
                my $arg = $expr->Arglist->[$i];
                if ( ref $arg )
                {   push @sarr, $arg->toString($plist, $level+1, $expand);   }
                else
                {   push @sarr, $arg;   }
            }

            if (ref $name eq "Function")
            {   # anonymous function
                my $fcn = $name;
                (my $local_fcn) = $fcn->evaluate_local( \@sarr, $plist, $level+1 );
                $string = $local_fcn->Expr->toString( $plist, $level+1, $expand );
            }
            elsif ( exists $functions{$name} )
            {   # built-in function
                $string = $expr->Arglist->[0] . "(" . join(",", @sarr[1..$#sarr]) . ")";
            }
            else
            {   # lookup custom function by name and expand
                ( my $param, $err ) = $plist->lookup($name);
                (my $local_fcn) = $param->Ref->evaluate_local( \@sarr, $plist, $level+1 );
                $string = $local_fcn->Expr->toString( $plist, $level+1, $expand );
            }
        }
        else
        {   # just write the function and its argument values
            my @sarr = ();
            foreach my $i ( 1 .. $#{$expr->Arglist} )
            {
                my $arg = $expr->Arglist->[$i];
                if ( ref $arg )
                {   push @sarr, $arg->toString( $plist, $level + 1 );   }
                else
                {   push @sarr, $arg;   }
            }
            $string = $name . '(' . join( ',', @sarr ) . ')';
        }
    }
    else
    {
        if ( $expand )
        {
            my @sarr = ();
            foreach my $e ( @{ $expr->Arglist } ) {
                if ( ref $e )
                {   push @sarr, $e->toString( $plist, $level+1, $expand );   }
                else
                {   push @sarr, $e;   }
            }
            if ( $#sarr > 0 )
            {   $string = join( $type, @sarr );   }
            else
            {   $string = $type . $sarr[0];       }

            # enclose in brackets if not at top level
            #    print "level=$level\n";
            if ($level)
            {   $string = '(' . $string . ')';    }          
        }
        else
        {
            my @sarr = ();
            foreach my $e ( @{ $expr->Arglist } ) {
                push @sarr, $e->toString( $plist, $level + 1 );
            }
            if ( $#sarr > 0 )
            {
                $string = join( $type, @sarr );
            }
            else {
                $string = $type . $sarr[0];
            }

            # enclose in brackets if not at top level
            #    print "level=$level\n";
            if ($level) {
                $string = '(' . $string . ')';
            }
            #printf "%s=$string\n", $expr->Type;
        }
    }

    return $string;
}



# write this expression as an XML string.
#  Same as toString, except a few operators are replaced to avoid clashes with XML
sub toXML
{
    my $expr   = shift;
    my $plist  = (@_) ? shift : undef;
    my $level  = (@_) ? shift : 0;
    my $expand = (@_) ? shift : 0;

    # simple error checking
    if ( $level > $MAX_LEVEL ) { die "Max recursion depth $MAX_LEVEL exceeded."; }
    if ( $expand  and  !$plist ) { die "Can't expand expression past parameters without a parameter list."; }

    # local variables
    my $err;
    my $string;
    
    # different handling depending on the type
    my $type = $expr->Type;
    if ( $type eq 'NUM' )
    {
        # if number, print the numerical value!
        $string = $expr->Arglist->[0];
        # keep a negative operand's sign attached: (-2)^k (issue #341)
        if ( $level  and  $string =~ /^-/ ) {  $string = '(' . $string . ')';  }
    }
    elsif ( $type eq 'TFUN' )
    {
        $string = '__TFUN_VAL__';
    }
    elsif ( $type eq 'VAR' )
    {
        if ( $expand )
        {
            # descend recursively into parameter!
            ( my $param, $err ) = $plist->lookup( $expr->Arglist->[0] );
             $string = $param->toXML( $plist, $level+1, $expand );
        }
        else
        {
            # just write the parameter name
            $string = $expr->Arglist->[0];
        }
    }
    elsif ( $type eq 'FunctionCall' )
    {
        my $name = $expr->Arglist->[0];
        if ( $expand  or  (ref $name eq "Function") )
        {   # expand the function
            my @sarr = ($expr->Arglist->[0]);
            foreach my $i ( 1 .. $#{$expr->Arglist} )
            {   push @sarr, $expr->Arglist->[$i]->toXML($plist, $level+1, $expand);   }

            if (ref $name eq "Function")
            {   # anonymous function
                my $fcn = $name;
                (my $local_fcn) = $fcn->evaluate_local( \@sarr, $plist, $level+1 );
                $string = $local_fcn->Expr->toXML( $plist, $level+1, $expand );
            }
            elsif ( exists $functions{$name} )
            {   # built-in function
                $string = $expr->Arglist->[0] . "(" . join(",", @sarr[1..$#sarr]) . ")";
            }
            else
            {   # lookup custom function by name and expand
                ( my $param, $err ) = $plist->lookup($name);
                (my $local_fcn) = $param->Ref->evaluate_local( \@sarr, $plist, $level+1 );
                $string = $local_fcn->Expr->toXML( $plist, $level+1, $expand );
            }
        }
        else
        {   # just write the function and its argument values
            my @sarr = ();
            foreach my $i ( 1 .. $#{$expr->Arglist} )
            {
                push @sarr, $expr->Arglist->[$i]->toXML( $plist, $level + 1 );
            }
            $string = $name . '(' . join( ',', @sarr ) . ')';
        }
    }
    else
    {
        my $xml_type = $type;
        $xml_type = '&lt;'   if $type eq '<';
        $xml_type = '&gt;'   if $type eq '>';
        $xml_type = '&lt;='  if $type eq '<=';
        $xml_type = '&gt;='  if $type eq '>=';
        # NFsim's parser reads 'and'/'or' as bitwise operators on integers
        # and needs spaces around them, so each operand of && and || is
        # written as a truth value: a && b -> (a!=0) and (b!=0) (issue #343)
        my $logical = ( $type eq '&&'  or  $type eq '||' );
        $xml_type = ' and '  if $type eq '&&';
        $xml_type = ' or '   if $type eq '||';

        if ( $expand )
        {
            my @sarr = ();
            foreach my $e ( @{$expr->Arglist} )
            {
                push @sarr, $e->toXML( $plist, $level+1, $expand );
            }
            @sarr = map { '(' . $_ . '!=0)' } @sarr  if $logical;
            if ( $#sarr > 0 )
            {   $string = join( $xml_type, @sarr );   }
            else
            {   $string = $xml_type . $sarr[0];       }

            # enclose in brackets if not at top level
            #    print "level=$level\n";
            if ($level)
            {   $string = '(' . $string . ')';    }          
        }
        else
        {
            my @sarr = ();
            foreach my $e ( @{ $expr->Arglist } ) {
                push @sarr, $e->toXML( $plist, $level + 1 );
            }
            @sarr = map { '(' . $_ . '!=0)' } @sarr  if $logical;
            if ( $#sarr > 0 )
            {
                $string = join( $xml_type, @sarr );
            }
            else {
                $string = $xml_type . $sarr[0];
            }

            # enclose in brackets if not at top level
            #    print "level=$level\n";
            if ($level) {
                $string = '(' . $string . ')';
            }
            #printf "%s=$string\n", $expr->Type;
        }
    }

    # AS-2021
    if ($expr->tfunFile) {
        # Old TFUN format: replace TFUN(cname) with __TFUN_VAL__
        my $cname = $expr->ctrName;
        $string =~ s/TFUN\(\s*$cname\s*\)/__TFUN_VAL__/
    }
    # AS-2021

    return ($string);
}




# write expression as a string suitable for
#  export to CVode.  This is the same as toString,
#  except variable names are replaced with pointers into
#  arrays.
sub toCVodeString
{
    my $expr   = shift;
    my $plist  = (@_) ? shift : '';
    my $level  = (@_) ? shift : 0;
    my $expand = (@_) ? shift : 0;

    if ( $level > $MAX_LEVEL ) {  die "Max recursion depth $MAX_LEVEL exceeded.";  }

    my $string;
    my $err;
    
    my $type   = $expr->Type;
    
    if ( $type eq 'NUM' )
    {
        $string = $expr->Arglist->[0];
        # if this is a pure integer,
        #  add a decimal place to make sure C knows this has type double
        $string =~ s/^(\d+)$/$1.0/;
    }
    elsif ( $type eq 'TFUN' )
    {
        $string = reconstruct_tfun_call( $expr->tfunData );
    }
    elsif ( $type eq 'VAR' )
    {   
        # lookup corresponding parameter ...
        (my $param, $err) = $plist->lookup( $expr->Arglist->[0] );
        if ($param)
        {   # return cvode ref
            $string = $param->getCVodeName();
        }
        else
        {   # parameter not defined, assume it's a local argument and write its name
            $string = $expr->Arglist->[0];
        }
    }
    elsif ( $type eq 'FunctionCall' )
    {
        # the first argument is the function name
        my $fcn_name = $expr->Arglist->[0];
        
        if ( ref $fcn_name eq "Function" )
        {   # anonymous function
            my $fcn = $fcn_name;
            # we can't call function by name, so we have to expand the function expression with args in place
            (my $local_fcn) = $fcn->evaluate_local( [@{$expr->Arglist}], $plist, $level+1 );
            unless (defined $local_fcn) { die "Error in Expression->toCVodeString(): some problem evaluating anonymous function"; }
            $string = $local_fcn->Expr->toCVodeString($plist, $level+1, $expand);
        }
        elsif ( isBuiltIn($fcn_name) )
        {
        		# convert '_pi()' to 'pi'
            if ($fcn_name eq '_pi'){ $string = 'M_PI'; }
            
        		# convert '_e()' to 'exp(1)'
            elsif ( $fcn_name eq '_e' ){ $string = "M_E"; }
            
        		# handle the 'if' built-in with 3 arguments
            elsif ( $fcn_name eq 'if' )
            {   
                # substitute the "?" operator for the if function
                my @sarr = ( map {$_->toCVodeString($plist, $level+1)} @{$expr->Arglist}[1..$#{$expr->Arglist}] );

                if ( @sarr == 3 )
                {   $string = '('. $sarr[0] .' ? '. $sarr[1] .' : '. $sarr[2] .')'; }
                else
                {   die "Error in Expression->toCVodeString():  built-in function 'if' must have three arguments!";   }    
            }
            
            # handle the 'sum' and 'avg' built-ins with >=1 argument
            elsif( $fcn_name eq 'sum' or $fcn_name eq 'avg')
            {
            		my @sarr = ( map {$_->toCVodeString($plist, $level+1)} @{$expr->Arglist}[1..$#{$expr->Arglist}] );
                if ( @sarr >= 1 )
                {   
                		$string = '('. $sarr[0];
                		for(my $i=1; $i < scalar(@sarr); $i++){
				    		$string .= '+'. $sarr[$i];
				    }
                		$string .= ')';
                		# if 'avg', divide sum by number of elements
                		if ( $fcn_name eq 'avg' )
                		{ $string = '(' . $string . '/' . scalar(@sarr) . ')'; }
                }
                else
                {   die "Error in Expression->toCVodeString():  built-in function $fcn_name must have at least 1 argument!";   }  
            }
            
            # all other built-ins
            else
            {
				if ($fcn_name eq 'ln'){ $fcn_name = 'log'; } # change 'ln' to 'log'
				if ($fcn_name eq 'min'){ $fcn_name = 'fmin'; } # change 'min' to 'fmin'
				if ($fcn_name eq 'max'){ $fcn_name = 'fmax'; } # change 'max' to 'fmax'
                my @sarr = ( map {$_->toCVodeString($plist, $level+1, $expand)} @{$expr->Arglist}[1..$#{$expr->Arglist}] );
                $string = $fcn_name .'('. join( ',', @sarr ) .')';
            }
        }
        else
        {   # user-defined function or observable
            # lookup function parameter:
            (my $fcn_param) = $plist->lookup( $fcn_name );
            unless ($fcn_param)
            {   die "Error in Expression->toCVodeString: could not find function parameter!";   }
            
            # Is this a true function or an observable??
            if ( $fcn_param->Type eq 'Function' )
            {   # Handling a true Function!                            
                # expand argument expressions up until named entities
                my @sarr = ( map {$_->toCVodeString($plist, $level+1, $expand)} @{$expr->Arglist}[1..$#{$expr->Arglist}] );
                # pass arguments pointing to the expressions array and observables array
                push @sarr, 'expressions', 'observables';
                $string = $fcn_name . '(' . join( ',', @sarr ) . ')';
            }
            elsif ( $fcn_param->Type eq 'Observable' )
            {
                if ( @{$expr->Arglist} > 1 )
                {
                    warn "WARNING: Cannot evaluate a local observable with arguments in a CVode function (arguments ignored for " . $fcn_param->Name . ")\n";
                }
                $string = $fcn_param->getCVodeName();
            }
            else
            {   die "Error in Expression->toCVodeString(): don't know how to process function expression of non-function type!";   }
            
        }
        
    }
    elsif ( ($type eq '**') or ($type eq '^') )
    {  
        # substitute the "pow" function for the exponentiation operator
        my @sarr = ( map {$_->toCVodeString($plist, $level+1)} @{$expr->Arglist} );
    
        if ( @sarr == 2 )
        {   $string = 'pow(' . $sarr[0] . ',' . $sarr[1] . ')';  }
        else
        {   die "Error in Expression->toCVodeString(): Exponentiation must have exactly two arguments!";   }
    }
    else
    {   
        # Convert operators that have different spellings in Perl and C.
        my $operator = $type;
        $operator = '!=' if $operator eq '~=';
        $operator = '!'  if $operator eq '~';

        # handling some other operator (+,-,*,/)
        # enclose in brackets (always. just to be safe)        
        my @sarr = ( map {$_->toCVodeString($plist, $level+1, $expand)} @{$expr->Arglist} );
        if ( @sarr > 1 )
        {   # binary or higher order
            $string = '(' . join( $operator, @sarr ) . ')';
        }
        else
        {   # unary operator
            $string = '(' . $operator . $sarr[0] . ')';
        }
    }

    return ($string);
}




# write expression as a string suitable for
#  export to a Matlab M-file.
sub toMatlabString
{
    my $expr   = shift @_;
    my $plist  = @_ ? shift @_ : undef;
    my $level  = @_ ? shift @_ : 0;
    my $expand = @_ ? shift @_ : 0;

    if ( $level > $MAX_LEVEL ) {  die "Max recursion depth $MAX_LEVEL exceeded.";  }

    my $string;
    my $err;
    
    my $type   = $expr->Type;
    
    if ( $type eq 'NUM' )
    {
        $string = $expr->Arglist->[0];
        # keep a negative operand's sign attached: (-2)^k (issue #341)
        if ( $level  and  $string =~ /^-/ ) {  $string = '(' . $string . ')';  }
    }
    elsif ( $type eq 'TFUN' )
    {
        $string = reconstruct_tfun_call( $expr->tfunData );
    }
    elsif ( $type eq 'VAR' )
    {   
        # lookup corresponding parameter ...
        (my $param, $err) = $plist->lookup( $expr->Arglist->[0] );
        if ($param)
        {   # return matlab ref
            $string = $param->getMatlabName();   
        }
        else
        {   # parameter not defined, assume it's a local argument and write its name
            $string = $expr->Arglist->[0];
        }        
    }
    elsif ( $type eq 'FunctionCall' )
    {
        # the first argument is the function name
        my $fcn_name = $expr->Arglist->[0];
        
        if ( ref $fcn_name eq "Function" )
        {   # anonymous function!
            my $fcn = $fcn_name;
            # we can't call function by name, so we have to expand the function expression with args in place
            (my $local_fcn) = $fcn->evaluate_local( [@{$expr->Arglist}], $plist, $level+1 );
            unless (defined $local_fcn) { die "Error in Expression->toMatlabString(): some problem evaluating anonymous function"; }
            $string = $local_fcn->Expr->toMatlabString($plist, $level+1, $expand);
        }
        elsif ( isBuiltIn($fcn_name) )
        {
        		# convert '_pi()' to 'pi'
            if ($fcn_name eq '_pi'){ $string = 'pi'; }
            
        		# convert '_e()' to 'exp(1)'
            elsif ( $fcn_name eq '_e' ){ $string = "exp(1)"; }
            
            # handle the 'rint' built-in with 1 argument
            elsif ( $fcn_name eq 'rint' )
            {
            		my @sarr = ( map {$_->toMatlabString($plist, $level+1)} @{$expr->Arglist}[1..$#{$expr->Arglist}] );
            		if ( @sarr == 1)
            		{
            			$string = sprintf( "floor(%s+0.5)", $sarr[0] );
            		}
            		else
                {   die "Error in Expression->toMatlabString():  built-in function 'rint' must have one argument!";   } 
            }
            
        		# handle the 'if' built-in with 3 arguments
            elsif ( $fcn_name eq 'if' )
            {   
                # substitute the "?" operator for the if function
                my @sarr = ( map {$_->toMatlabString($plist, $level+1)} @{$expr->Arglist}[1..$#{$expr->Arglist}] );

                if ( @sarr == 3)
                {
                    $string = sprintf( "if__fun( %s, %s, %s)", $sarr[0], $sarr[1], $sarr[2]);
                }
                else
                {   die "Error in Expression->toMatlabString():  built-in function 'if' must have three arguments!";   }    
            }
            
            # all other built-ins
            else
            {
				if ($fcn_name eq 'ln'){ $fcn_name = 'log'; } # change 'ln' to 'log'
				if ($fcn_name eq 'avg'){ $fcn_name = 'mean'; } # change 'avg' to 'mean'
                my @sarr = ( map {$_->toMatlabString($plist, $level+1, $expand)} @{$expr->Arglist}[1..$#{$expr->Arglist}] );
                $string = $fcn_name .'('. join( ',', @sarr ) .')';
            }
        }
        else
        {   # this is a user-defined function or observable
            # lookup function parameter:
            (my $fcn_param) = $plist->lookup( $fcn_name );
            unless ($fcn_param)
            {   die "Error in Expression->toMatlabString: could not find function parameter!";   }
            
            # Is this a true function or an observable??
            if ( $fcn_param->Type eq 'Function' )
            {   # Handling a true Function!                            
                # expand argument expressions up until named entities
                my @sarr = ( map {$_->toMatlabString($plist, $level+1, $expand)} @{$expr->Arglist}[1..$#{$expr->Arglist}] );
                # pass arguments pointing to the expressions array and observables array
                push @sarr, 'expressions', 'observables';
                $string = $fcn_name . '(' . join( ',', @sarr ) . ')';
            }
            elsif ( $fcn_param->Type eq 'Observable' )
            {
                if ( @{$expr->Arglist} > 1 )
                {
                    warn "WARNING: Cannot evaluate a local observable with arguments in a Matlab function (arguments ignored for " . $fcn_param->Name . ")\n";
                }
                $string = $fcn_param->getMatlabName();
            }
            else
            {   die "Error in Expression->toMatlabString(): don't know how to process function expression of non-function type!";   }   
        }
        
    }
    else
    {   
        # handling some other operator (+,-,*,/)
        # enclose in brackets (always. just to be safe)        
        my @sarr = ( map {$_->toMatlabString($plist, $level+1, $expand)} @{$expr->Arglist} );
        if ( @sarr > 1 )
        {   # binary or higher order
            $string = '(' . join( $type, @sarr ) . ')';
        }
        else
        {   # unary operator
            $string = '(' . $type . $sarr[0] . ')';
        }
    }

    return $string;
}


###
###
###


{
    my %ophash =
    (
        '+'  => 'plus',
        '-'  => 'minus',
        '*'  => 'times',
        '/'  => 'divide',
        '**' => 'power',
        '^'  => 'power',
        '&&' => 'and',
        '||' => 'or',
        '<'  => 'lt',
        '>'  => 'gt',
        '<=' => 'leq',
        '>=' => 'geq',
        '!=' => 'neq',
        '==' => 'equivalent',
        '~=' => 'neq',
        '!'  => 'not',
        '~'  => 'not'
    );

	my %fnhash =
	(
	  	'_pi'   => 'pi',
  		'_e'    => 'exponentiale',
		'exp'   => 'exp',
  		'ln'    => 'ln',
  		'log10' => 'log',
#  		'log2'  => Requires special handling (see below)
  		'abs'   => 'abs',
#  		'rint'  => Requires special handling (see below)
  		'sqrt'  => 'root',
  		'cos'   => 'cos',
  		'sin'   => 'sin',
  		'tan'   => 'tan',
  		'asin'  => 'arcsin',
  		'acos'  => 'arccos',
  		'atan'  => 'arctan',
  		'sinh'  => 'sinh',
  		'cosh'  => 'cosh',
  		'tanh'  => 'tanh',
  		'asinh' => 'arcsinh',
  		'acosh' => 'arccosh',
  		'atanh' => 'arctanh',
#  		'if'    => Requires special handling (see below)
  		'min'   => 'min',
  		'max'   => 'max',
  		'sum'   => 'sum',
  		'avg'   => 'mean'		
	);

    sub toMathMLString
    {
        my $expr   = shift;
        my $plist  = (@_) ? shift : '';
        my $indent = (@_) ? shift : '';
        my $level  = (@_) ? shift : 0;

        if ( $level > $MAX_LEVEL ) { die "Max recursion depth $MAX_LEVEL exceeded."; }

        my $string  = "";
        my $indentp = $indent;
        if ( $level == 0 )
        {
            $string .=
            $indent . "<math xmlns=\"http://www.w3.org/1998/Math/MathML\">\n";
            $indentp .= "  ";
        }

        my $type = $expr->Type;
        if ( $type eq 'NUM' )
        {
            $string .= sprintf "%s<cn> %s </cn>\n", $indentp, $expr->Arglist->[0];
        }
        elsif ( $type eq 'TFUN' )
        {
            $string .= Param::tfun_to_mathml_piecewise( $expr->tfunData, $indentp, 1 );
        }
        elsif ( $type eq 'VAR' )
        {
            $string .= sprintf "%s<ci> %s </ci>\n", $indentp, $expr->Arglist->[0];
        }
        elsif ( $type eq 'FunctionCall' ) {
			my @arglist  = @{ $expr->Arglist };
			my $func_name = shift(@arglist); # Get function name
			
			# Built-in functions
			if (isBuiltIn($func_name)){
				
				# Special handling for log2(x)
				if ($func_name eq 'log2'){
					$string .= $indentp . "<apply>\n"; 
					$string .= $indentp . "  <log/><logbase><cn>2</cn></logbase>\n";
					$string .= $arglist[0]->toMathMLString( $plist, $indentp . "  ", $level + 1 );
					$string .= $indentp . "</apply>\n";
				}
				# Special handling for rint(x)
				elsif ($func_name eq 'rint'){
					$string .= $indentp . "<apply>\n"; 
					$string .= $indentp . "  <floor/>\n";
					$string .= $indentp . "  <apply>\n";
					$string .= $indentp . "    <plus/>\n";
					$string .= $indentp . "    <cn> 0.5 </cn>\n";
					$string .= $arglist[0]->toMathMLString( $plist, $indentp . "    ", $level + 1 );
					$string .= $indentp . "  </apply>\n";
					$string .= $indentp . "</apply>\n";
				}
				# Special handling for if(x,y,z)
				elsif ($func_name eq 'if'){
					$string .= $indentp . "<piecewise>\n";
				    $string .= $indentp . "  <piece>\n";
					$string .= $arglist[1]->toMathMLString( $plist, $indentp . "    ", $level + 1 );
					$string .= $arglist[0]->toMathMLString( $plist, $indentp . "    ", $level + 1 );
				    $string .= $indentp . "  </piece>\n";
					$string .= $indentp . "  <otherwise>\n";
					$string .= $arglist[2]->toMathMLString( $plist, $indentp . "    ", $level + 1 );
					$string .= $indentp . "  </otherwise>\n";
					$string .= $indentp . "</piecewise>\n";
				}
				# All other built-ins
				else{
		            $string .= $indentp . "<apply>\n";
		            my $indentpp = $indentp . "  ";
		            $string .= sprintf "%s<%s/>\n", $indentpp, $fnhash{ $func_name }; #shift(@arglist);
		            foreach my $e (@arglist)
		            {
		                $string .= $e->toMathMLString( $plist, $indentpp, $level + 1 );
		            }
		            $string .= $indentp . "</apply>\n";
				}
			}
			# User-defined functions
			else{
				if (@arglist){ # There better not be any arguments
					die "Expression::toMathMLString: User-defined functions should not have arguments.";
				}
				$string .= sprintf "%s<ci> %s </ci>\n", $indentp, $func_name;
			}
        }
        else
        {
            $string .= $indentp . "<apply>\n";
            my $indentpp = $indentp . "  ";
            $string .= sprintf "%s<%s/>\n", $indentpp, $ophash{ $expr->Type };
            foreach my $e ( @{ $expr->Arglist } )
            {
                $string .= $e->toMathMLString( $plist, $indentpp, $level + 1 );
            }
            $string .= $indentp . "</apply>\n";
        }

        if ( $level == 0 )
        {
            $string .= $indent . "</math>\n";
        }
        return $string;
    }
}

# Convert an array of type EXPR OP EXPR OP ... to a single Expression.
sub arrayToExpression
{
    my @earr = @_;

    # list of optypes in order of precedence
    my @operators = ('\*\*|\^', '[*/]', '[+-]', '[<>]|==|!=|~=|>=|<=', '&&|\|\|');
    my $optype = shift @operators;
    while ($optype)
    {
        my $i = 0;
        # Consolidate EXPR OP EXPR into EXPR
        while ($i < $#earr)
        {
            my $expr = $earr[$i];
            if ( $expr->Type =~ /$optype/  and  !@{$expr->Arglist} )
            {
                if ( $i > 0 )
                {
                    $expr->Arglist->[0] = $earr[ $i - 1 ];
                    $expr->Arglist->[1] = $earr[ $i + 1 ];
                    splice @earr, $i - 1, 3, $expr;
                    next;
                }
                else
                {
                    # Handle leading unary op, as in -a + b
                    $expr->Arglist->[0] = $earr[ $i + 1 ];
                    splice @earr, $i, 2, $expr;
                    ++$i;
                    next;
                }
            }
            ++$i;
        }
        # Finished with current optype
        $optype = shift @operators;
    }

    return $earr[0];
}



# extract a number expression from a BNG string.
# NOTE: the method newNumOrVar is appropriate when
#  the string ONLY contains a number or param name.  This
#  method, however, is suitable for cases where the string 
#  contains additional content.
sub getNumber
{
    my $string = shift;

    my $number = '';
    # Decimal part
    if ( $$string =~ s/^([+-]?\d+)([.]?\d*)// )
    {
        $number = $1;
        if ($2 eq '.')
        {   # pad number ending in decimal point
            $number .= ".0";
        }
        else
        {
            $number .= $2;
        }
    }
    elsif ( $$string =~ s/^([+-]?[.]\d+)// )
    {
        $number = $1;
    }
    else
    {
        return '';
    }

    # Exponent part
    if ( $$string =~ s/^([DEFGdefg][+-]?\d+)// )
    {
        $number .= $1;
    }
    elsif ( $$string =~ /^[A-Za-z_]/ )
    {
        # String is non a number; restore value of string
        $$string = $number . $$string;
        return '';
    }
  
    # create number expression and return
    my $express = Expression->new();
    $express->Type('NUM');
    $express->Arglist( [$number] );
    return $express;
}



# Returns name of VAR if expression is an existing VAR or
# creates a new VAR with name derived from $basename and 
# returns name of new VAR containing expression.
sub getName
{
    my $expr      = shift @_;
    my $plist     = shift @_;
    my $basename  = @_ ? shift @_ : "k";
    my $force_fcn = @_ ? shift @_ : 0; 

    my $name;
    if ( $expr->Type eq 'VAR'  and  !$force_fcn )
    {
        $name = $expr->Arglist->[0];
    }
    elsif ( $expr->Type eq "FunctionCall"
             and @{$expr->Arglist}==1
             and ref $expr->Arglist->[0] ne "Function" )
    {   # function call without arguments, no need to create a new parameter
        $name = $expr->Arglist->[0];
    }
    elsif ( $expr->Type eq "FunctionCall"
    		and $expr->Arglist->[0] =~ /^$basename/ )
    {   # already a derived function, no need to create a new parameter
    	$name = $expr->Arglist->[0];
    }
    else 
    {
        # Find unused name
        my $index = 1;
        while (1)
        {
            my ($param, $err) = $plist->lookup($basename . $index);
            last unless $param;
            ++$index;
        }
        $name = $basename . $index;         
        # set parameter in list (with type Function, if force)
        $plist->set( $name, $expr, 0, ($force_fcn ? 'Function' : '') );
    }

    return $name;
}



# Return a hash of all the variable names referenced in the current expression.
sub getVariables
{
    my $expr    = shift @_;
    my $plist   = shift @_;
    my $level   = @_ ? shift @_ : 0;
    my $rethash = @_ ? shift @_ : {};

    if ($level > $MAX_LEVEL) { die "Max recursion depth $MAX_LEVEL exceeded."; }

    my $type = $expr->Type;
    if ( $type eq 'NUM' )
    {
        # nothing to do
    }
    elsif ( $type eq 'TFUN' )
    {
        my $data = $expr->tfunData;
        if ( $data && defined $data->{index} && $data->{index} ne 'time' && $data->{index} ne 't' && $plist )
        {
            my ($param, $err) = $plist->lookup( $data->{index} );
            if ( $param )
            {
                if ( defined $param->Type )
                {   $rethash->{$param->Type}->{$param->Name} = $param;   }
                else
                {   $rethash->{'UNDEF'}->{$param->Name} = $param;   }
            }
        }
    }
    elsif ( $type eq 'VAR' )
    {
        my ($param, $err) = $plist->lookup( $expr->Arglist->[0] );
        # if ($err) { die $err };    # Shouldn't be an undefined variable name here
        if ($param)
        {
            if ( defined $param->Type )
            {   # add parameter name to type hash
                $rethash->{$param->Type}->{$param->Name} = $param;
            }
            else
            {   # this parameter has undefined type!
                $rethash->{'UNDEF'}->{$param->Name} = $param;
            }
        }
    }
    elsif ( $type eq 'FunctionCall' )
    {
        if ( ref $expr->Arglist->[0] eq "Function" )
        {   # anonymous function
            # we have to descend into the function expression to see what it may reference
            $expr->Arglist->[0]->Expr->getVariables($plist, $level+1, $rethash);
        }
        elsif ( exists $functions{$expr->Arglist->[0]} )
        {   # built-in function..
            # nothing to do
        }
        else
        {   # named function
            my ($param, $err) = $plist->lookup( $expr->Arglist->[0] );
            if (defined $param && defined $param->Type)
            {   # add named function to rethash
                $rethash->{$param->Type}->{$param->Name} = $param;
            }
        }

        # handle the function arguments
        foreach my $i ( 1 .. $#{$expr->Arglist} )
        {
            my $arg = $expr->Arglist->[$i];
            if ( ref($arg) && $arg->can('getVariables') )
            {
                $arg->getVariables($plist, $level+1, $rethash);
            }
        }
    }
    else
    {
        foreach my $e ( @{$expr->Arglist} )
        {
            if ( ref($e) && $e->can('getVariables') )
            {
                $e->getVariables($plist, $level + 1, $rethash);
            }
        }
    }

    return $rethash;
}

1;
