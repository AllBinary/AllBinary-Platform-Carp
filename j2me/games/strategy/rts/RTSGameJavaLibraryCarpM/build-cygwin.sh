#!/usr/bin/env bash

# Checks the Carp files the Carp converter generated (converter/carp, the converter's own XSL), builds them through C and runs
# their static initializers. A project is one program like the other single program languages: the hand written runtime
# (workcarp J2SEForCarpLibraryCarpM), the Carp sources of the dependencies (META-INF/carp/src of their jars) and this project
# are copied to one tree and CarpProgramGenerator -clinits writes jprogram.carp (the runtime's globals, class ids, top level
# defs, a register forward declaration and a sig of every function, every file, method dispatchers, field accessors, stubs
# for classes of dependencies Maven does not add, which are reported, and jr_main/main running every static initializer).
# Carp integration s1 (2026-12-21, Scopes newt2 / VHDL e1cc3df2 / FreeBASIC 10b72419 precedent): the generator's exit status
# must be 0, its findings line "Carp generator findings: 0" (a missing class, an unresolved member, a function defined twice,
# a register without a definition or an untranslated file is a finding), and it must print exactly one to-run and one key line
# (a new random key per generation); the program must define as many static initializers as the to-run count.
# CarpProgramChunks splits the program into files: carp type checks each one against the register lines of the others (an
# undefined name, a wrong argument count or a type error fails it; any output line but "Carp program loaded" fails it too).
# Every function is type checked. carp -b writes the C, all of it for a small program, else of the functions main reaches (all
# others are in jcheck files, carp --check; the C output is slow), gcc (MinGW, CARP_GCC or the AIOGnuCOBOL one) compiles it,
# CARP_JOBS (default 3) files at a time, and gcc links them (a name no file defines fails the link). The program runs
# once (stdout and stderr apart, CR stripped, CARP_RUN_TIMEOUT seconds, default 300, no retry): every static initializer in
# class name order. A Java exception one leaves is reported ("Carp static initializer X__clinit left exception E (reset)")
# and reset. The run must exit 0 and its last two non-empty stdout lines must be exactly "Carp check key: <the key of this
# generation>" and "Carp static initializers run: N (K left an exception)" with N = the to-run count and K = the number of
# reset lines. Anything else (a carp error, a gcc error, a crash, System.exit in an initializer, a timeout, a missing or wrong
# key/count line) fails the module.
# Every process stays under 4 GB: the generator -Xmx3g, carp +RTS -M3500m (about 0.3 GB for a file of 400000 characters).
# CARP_DIR (the folder with carp's core/) is taken from the environment, else it is the folder of the compiler's bin folder.
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error
# compiler: carp.exe; flags: not used (the pom's --check)

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
compiler="$(cygpath -u "$6")"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}" # not used: a failing module always fails
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/carp/CarpProgramGenerator.java"
java_order_file="$(dirname "$0")/java-classpath-order.txt"
loaded="Carp program loaded"

if [ -z "${CARP_DIR:-}" ]; then
    CARP_DIR="$(cygpath -m "$(dirname "$(dirname "$compiler")")")"
fi
export CARP_DIR

if [ ! -d "$source_dir" ]; then
    echo "No Carp sources: $source_dir"
    exit 0
fi
# A failing module always fails (fail_on_error is ignored: Carp integration s1 of step 2, Berry/Umka/Jolt precedent)
fail() {
    echo "Carp errors: $1"
    echo "Carp build failed: $artifact" >&2
    exit 1
}
rm -rf "$output_dir" "$object_dir"
tree="$object_dir/tree"
mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$tree"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"
cp -R "$runtime_dir/." "$tree/"
if [ -d "$dependency_dir/src" ]; then
    cp -R "$dependency_dir/src/." "$tree/"
fi
# Carp integration s1 of step 2 (2026-12-28, Berry/Umka/Jolt/ChaiScript contract): a file several dependency modules have is the
# copy Java loads: the order of the JAVA module's class path (java-classpath-order.txt next to this script, artifactIds, written
# by llmtools.carp.CarpJavaClasspathOrderWriter); when the Java class path has none of the modules, the superset copy (not a
# No*/Null*/None* stub, else more functions). A duplicate with no usable order file is a "Carp duplicate fallback" and fails
# the module.
if [ -d "$dependency_dir/modules" ]; then
    duplicates="$(perl -e '
        use strict;
        my ($modules, $target, $javaorder) = @ARGV;
        my %javarank;
        my $javafile = 0;
        my $usable = 0;
        if (open(my $jo, "<", $javaorder)) {
            $javafile = 1;
            my $position = 0;
            while (my $line = <$jo>) {
                $line =~ s/[\r\n]//g;
                $line =~ s/^\s+|\s+$//g;
                next if $line eq "";
                # "# no Java counterpart": every duplicate is language-only (superset rule); the other markers mean the
                # Java class path is unknown or empty: no usable order
                if ($line =~ /^#/) { $usable = 1 if $line =~ /^# no Java counterpart/; next; }
                $usable = 1;
                $javarank{$line . "Carp"} = $position unless exists $javarank{$line . "Carp"};
                # the Carp poms use the polyglot fork X-for-polyglot where Java has the upstream X (microemu-midp,
                # microemu-cldc): the fork copy stands at the place of X
                $javarank{$line . "-for-polyglotCarp"} = $position unless exists $javarank{$line . "-for-polyglotCarp"};
                $position++;
            }
            close($jo);
            print "Carp java class path order: " . scalar(keys %javarank) . " artifacts\n";
        } else {
            print "Carp java class path order: no file $javaorder\n";
        }
        my %candidates;
        opendir(my $dir, $modules) or exit 0;
        my @names = sort grep { !/^\./ && -d "$modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@names) {
            my @stack = ("");
            while (@stack) {
                my $relative = shift @stack;
                my $path = $relative eq "" ? "$modules/$module" : "$modules/$module/$relative";
                if (-d $path) {
                    opendir(my $sub, $path) or next;
                    push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($sub);
                    closedir($sub);
                } elsif ($relative =~ /\.carp$/) {
                    push @{$candidates{$relative}}, $module;
                }
            }
        }
        sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
        sub members {
            my ($file) = @_;
            open(my $in, "<", $file) or return 0;
            my $count = 0;
            while (my $line = <$in>) { $count++ if $line =~ /^\(defn [A-Za-z_][A-Za-z0-9_]* /; }
            close($in);
            return $count;
        }
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $old = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($old), stub($module));
                if ($a != $b) {
                    $old = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$old/$relative")) {
                    $old = $module;
                }
            }
            if (!$javafile || !$usable) {
                print "Carp duplicate fallback: $relative: no usable java class path order file\n";
            }
            my @ranked = sort { $javarank{$a} <=> $javarank{$b} } grep { exists $javarank{$_} } @list;
            my $best = @ranked ? $ranked[0] : $old;
            my $by = @ranked ? "java class path" : "language-only: superset rule";
            print "Carp duplicate file $relative: using $best (of @list) by $by\n";
            print "Carp duplicate pick differs from the old rule: $relative: class path $best, old rule $old\n" if $best ne $old;
            system("cp", "$modules/$best/$relative", "$target/$relative");
            # Carp integration s1 of step 2 (Umka precedent): instance methods only a dropped copy has. Java loads only the
            # picked copy, so a call of one fails (NoSuchMethodError) only when it runs; the generator gets them in jdropped.txt
            my %kept = map { $_ => 1 } methods("$modules/$best/$relative");
            my $class = $relative; $class =~ s#^.*/##; $class =~ s#\.carp$##;
            for my $module (@list) {
                next if $module eq $best;
                for my $method (methods("$modules/$module/$relative")) {
                    next if $kept{$method};
                    $kept{$method} = 1;
                    print "Carp duplicate dropped member: $relative $class.$method (only in $module)\n";
                    if (open(my $dropped, ">>", "$target/jdropped.txt")) { print $dropped "$class $method\n"; close($dropped); }
                }
            }
        }
        sub methods {
            my ($file) = @_;
            my @found;
            open(my $in, "<", $file) or return @found;
            while (my $line = <$in>) {
                next unless $line =~ /^\(defn ([A-Za-z0-9_\$]+) /;
                my $name = $1;
                my $at = index($name, "__m_");
                next if $at < 0;
                my $method = substr($name, $at + 4);
                $method =~ s/__[hp].*$//;
                push @found, $method;
            }
            close($in);
            return @found;
        }
    ' "$dependency_dir/modules" "$tree" "$java_order_file")"
    echo "$duplicates"
    fallbacks="$(echo "$duplicates" | grep -c -E '^Carp duplicate fallback:')"
    if [ "$fallbacks" != "0" ]; then
        fail "duplicate: $fallbacks dependency file copies chosen without a usable class path order"
    fi
fi
cp -R "$source_dir/." "$tree/"
echo "Carp files: $(find "$source_dir" -type f -name '*.carp' | wc -l)"
# Carp integration s1 of step 2 (2026-12-29, marker audit): the shared walk writes an "Otherwise - <kind> - <JavaType>" comment
# where it has no translation, dropping the Java code; any such marker in a project file fails the module
marker_files="$(grep -r -l -F --include='*.carp' 'Otherwise - ' "$source_dir" | wc -l)"
if [ "$marker_files" != "0" ]; then
    grep -r -n -F --include='*.carp' 'Otherwise - ' "$source_dir" | head -10
    fail "converter fallback markers (Otherwise -) in $marker_files project files"
fi

# A deep project folder plus a deep package can pass the Windows 260 character path limit, so the program is made in a
# short temporary copy of the tree
short_tree="$(mktemp -d /tmp/carpXXXXXX)"
trap 'rm -rf "$short_tree"' EXIT
cp -R "$tree/." "$short_tree/"
cd "$short_tree" || exit 1

java -Xmx3g "$generator" . jprogram.carp -clinits parts > generator.out 2>&1
generator_status=$?
tr -d '\r' < generator.out > generator.lf
grep -v -E '^Carp program: (same name interface|a class of another package)' generator.lf | head -200
[ "$generator_status" = "0" ] || fail "generator exit $generator_status"
to_run_lines="$(grep -c -E '^Carp static initializers to run: [0-9]+$' generator.lf)"
key_lines="$(grep -c -E '^Carp check key: [0-9a-f]{32}$' generator.lf)"
findings_zero="$(grep -c -x 'Carp generator findings: 0' generator.lf)"
[ "$to_run_lines" = "1" ] && [ "$key_lines" = "1" ] || fail "generator to-run lines $to_run_lines, key lines $key_lines (1 each expected)"
to_run="$(grep -E '^Carp static initializers to run: [0-9]+$' generator.lf)"
to_run="${to_run##* }"
key_line="$(grep -E '^Carp check key: [0-9a-f]{32}$' generator.lf)"
# A class no file of the program defines, a member or virtual method no class of the program has, a function two files
# define, a register without a definition or an untranslated file: the module fails
findings="$(grep -c -E '^Carp (missing class|unresolved|duplicate function|untranslated file):' generator.lf)"
[ "$findings" = "0" ] && [ "$findings_zero" = "1" ] || fail "generator findings: $findings finding lines, findings-0 line $findings_zero"
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^; j(class|interface) [A-Za-z0-9_\$]+" -r --include='*.carp' . | while IFS= read -r class_line; do echo "${class_line##* }"; done | sort -u > "$object_dir/defined.txt"
cp jprogram.carp "$object_dir/"
# Every static initializer the program defines is run: the generator's to-run count must equal the definitions
defined_clinits="$(tr -d '\r' < jprogram.carp | grep -c -E '^\(defn [A-Za-z0-9_]+__clinit \[\]$|^\(defn [A-Za-z0-9_]+__clinit \[\] ')"
[ "$defined_clinits" = "$to_run" ] || fail "program defines $defined_clinits static initializers, to-run $to_run"
# Every function of the program is in the files carp type checks: jcore and jcheck_N, or jcore and jrun_N of a small program (a
# jcheck or jrun file has an entry main of its own, jcore has the program's)
checked="jrun_"
[ -f parts/jcheck_1.carp ] && checked="jcheck_"
program_functions="$(grep -c -E '^\(defn ' jprogram.carp)"
part_functions="$(cat parts/jcore.carp parts/$checked*.carp | grep -E '^\(defn ' | grep -c -v -x -F '(defn main [] 0)')"
[ "$program_functions" = "$part_functions" ] || fail "program defines $program_functions functions, its files $part_functions"

# carp --check of a jcheck file, carp -b --generate-only and gcc -c of the others: <name>.done holds "ok" only when all passed
gcc_exe="$(cygpath -u "${CARP_GCC:-C:/AIOGnuCOBOL/mingw64/bin/gcc.exe}")"
export PATH="$(dirname "$gcc_exe"):$PATH"
cp allbinary_carp.h parts/ || fail "no allbinary_carp.h"
cd parts || fail "no program files"
compile_part() {
    local name="$1" options="--no-core -b --generate-only" check=0 status extra
    [ "$name" = "jcore" ] && options="-b --generate-only"
    case "$name" in jcheck_*) options="--no-core --check"; check=1 ;; esac
    timeout 1800 "$compiler" $options --eval-preload "(Project.config \"output-directory\" \"w_$name\")" "$name.carp" +RTS -N1 -A64m -M3500m -RTS < /dev/null > "$name.out" 2>&1
    status=$?
    tr -d '\r' < "$name.out" > "$name.lf"
    extra="$(grep -v -x -F "$loaded" "$name.lf" | grep -c -v -E '^[[:space:]]*$')"
    if [ "$status" != "0" ] || [ "$extra" != "0" ] || [ "$(grep -c -x -F "$loaded" "$name.lf")" != "1" ] || { [ $check = 0 ] && [ ! -s "w_$name/main.c" ]; }; then
        { echo "carp $name: exit $status, $extra other output lines"; grep -v -x -F "$loaded" "$name.lf" | head -30; } > "$name.done"
        return
    fi
    [ $check = 1 ] && { echo ok > "$name.done"; return; }
    timeout 1800 "$gcc_exe" -O0 -Werror=implicit-function-declaration -fcommon -c -o "$name.o" -I "$CARP_DIR/core/" -I . "w_$name/main.c" < /dev/null > "$name.gcc" 2>&1
    status=$?
    if [ "$status" != "0" ] || [ ! -s "$name.o" ]; then
        { echo "gcc $name: exit $status"; tr -d '\r' < "$name.gcc" | head -30; } > "$name.done"
        return
    fi
    echo ok > "$name.done"
}
names="jcore"
for part_file in jrun_*.carp jcheck_*.carp; do
    [ -f "$part_file" ] && names="$names ${part_file%.carp}"
done
running=0
for name in $names; do
    compile_part "$name" &
    running=$((running + 1))
    if [ "$running" -ge "${CARP_JOBS:-3}" ]; then
        wait -n
        running=$((running - 1))
    fi
done
wait
compile_errors=0
objects=""
for name in $names; do
    if [ "$(cat "$name.done" 2>/dev/null)" != "ok" ]; then
        compile_errors=$((compile_errors + 1))
        [ "$compile_errors" -le 5 ] && cat "$name.done" 2>/dev/null
    fi
    case "$name" in jcheck_*) ;; *) objects="$objects $name.o" ;; esac
done
[ "$compile_errors" = "0" ] || fail "$compile_errors of the program's files failed in carp or gcc"
exe="allbinary_carp_${artifact}_clinits.exe"
"$gcc_exe" -O0 -w -c -o jglobals.o jglobals.c > jglobals.gcc 2>&1 || { head -20 jglobals.gcc; fail "gcc jglobals"; }
# The files repeat carp's own small functions (the same text): the first definition is taken
echo $objects jglobals.o > objects.txt
"$gcc_exe" -o "$exe" @objects.txt -Wl,--allow-multiple-definition -Wl,--stack,67108864 -lm > link.out 2>&1
link_status=$?
if [ "$link_status" != "0" ] || [ ! -f "$exe" ]; then
    tr -d '\r' < link.out | grep -E 'undefined reference|error|cannot' | head -30
    fail "link exit $link_status"
fi

run_timeout="${CARP_RUN_TIMEOUT:-300}"
timeout -k 10 "$run_timeout" "./$exe" < /dev/null > run.out 2> run.err
run_status=$?
tr -d '\r' < run.out > run.lf
tr -d '\r' < run.err > run.errlf
cp run.lf "$object_dir/run.out"
cp run.errlf "$object_dir/run.err"
resets="$(grep -a -c -E '^Carp static initializer [^ ]+ left exception .* \(reset\)$' run.lf)"
# Every line of the program and every reset report reach the build log
grep -a -v -E '^Carp static initializer' run.lf | head -60
grep -a -E '^Carp static initializer [^ ]+ left exception ' run.lf | head -400
if [ -s run.errlf ]; then
    echo "Carp run stderr ($(grep -a -c '' run.errlf) lines, first 20):"
    head -20 run.errlf
fi
last_two="$(grep -a -v -E '^[[:space:]]*$' run.lf | tail -2)"
expected="$key_line
Carp static initializers run: $to_run ($resets left an exception)"
if [ "$run_status" != "0" ] || [ "$last_two" != "$expected" ]; then
    echo "Carp run last lines:"
    tail -20 run.lf
    fail "run exit $run_status$([ "$run_status" = "124" ] && echo " (over $run_timeout s)"), last two lines $([ "$last_two" = "$expected" ] && echo ok || echo "not the key line + 'Carp static initializers run: $to_run ($resets left an exception)'")"
fi
echo "Carp static initializers run: $to_run ($resets left an exception)"
echo "Carp run checked: $artifact ($to_run static initializers, $resets left an exception)"
echo "Carp checked: $artifact"
exit 0
