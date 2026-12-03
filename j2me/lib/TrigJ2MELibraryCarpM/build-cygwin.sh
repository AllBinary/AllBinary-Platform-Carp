#!/usr/bin/env bash

# Checks the Carp files the Carp converter generated and runs their static initializers. The Carp files are the Goose
# converter's output translated to Carp functions, so a project is one program like Goose: the hand written runtime, the
# Carp sources of the dependencies (META-INF/carp/src of their jars) and this project are copied to one tree and
# CarpProgramGenerator -clinits writes jprogram.carp (the runtime's globals, class ids, top level defs, a register forward
# declaration and a sig of every function, every file, method dispatchers, field accessors, stubs for classes of
# dependencies Maven does not add, which are reported, and jr_main/main running every static initializer). The generator
# reports missing classes, unresolved members, functions defined twice (Carp would quietly keep the last one; a later
# definition equal up to its p_/l_ names is dropped with a note), registers without a definition and files the
# translator could not translate. Then carp --check type checks the program: an undefined name, a wrong argument count or
# a type error is reported as a line "file:line:col message".
# carp --check exits 0 even when it reports errors, so the module fails on ANY output line other than the line
# "Carp program loaded" the program prints at its end (macro-log), and also when that line is missing (carp stopped
# before the end, for example on a parse error).
# When the check passes, CarpRunProgramPruner writes jprogram_run.carp (only the functions main reaches), carp -b
# --generate-only writes its C (out/main.c), gcc (MinGW, CARP_GCC or the
# AIOGnuCOBOL one) builds allbinary_carp_<artifact>_clinits.exe and it runs (CARP_RUN_TIMEOUT seconds, default 120):
# every static initializer of the program, in class name order. A static initializer that leaves a Java exception is
# reported ("Carp static initializer X__clinit left exception E", every such line goes to the build log) and the
# exception is reset, so it does not fail the module (Tier 3, as GNU Awk, Ring and Hare); the run ends with "Carp static
# initializers run: N (K left an exception)". A failed C output, a failed gcc, a nonzero run exit or a missing count line
# fails the module. carp runs with +RTS -N1 -RTS (its parallel runtime is several times slower on a busy machine), the C
# output also with -A256m (a larger allocation area: less GC time); both capped with -M3500m and the generator with -Xmx2g
# (every process under 4 GB: a 14000 function program peaks at ~3.5 GB in carp -b, ~1.1 GB in cc1).
# CARP_DIR (the folder with carp's core/) is taken from the environment, else it is the folder of the compiler's bin folder.
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error
# compiler: carp.exe; flags: carp's check options (--check)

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
fail_on_error="${9:-true}"
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/carp/CarpProgramGenerator.java"
pruner="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/carp/CarpRunProgramPruner.java"
loaded="Carp program loaded"

if [ -z "${CARP_DIR:-}" ]; then
    CARP_DIR="$(cygpath -m "$(dirname "$(dirname "$compiler")")")"
fi
export CARP_DIR

if [ ! -d "$source_dir" ]; then
    echo "No Carp sources: $source_dir"
    exit 0
fi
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
# A file more dependency modules have: the one of a module that is not a No*/Null*/None* stub, else the one with more
# functions (a superset satisfies code written against the smaller one), as for Goose
if [ -d "$dependency_dir/modules" ]; then
    perl -e '
        use strict;
        my ($modules, $target) = @ARGV;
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
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print "Carp duplicate file $relative: using $best (of @list)\n";
            system("cp", "$modules/$best/$relative", "$target/$relative");
        }
    ' "$dependency_dir/modules" "$tree"
fi
cp -R "$source_dir/." "$tree/"
echo "Carp files: $(find "$source_dir" -type f -name '*.carp' | wc -l)"

# A deep project folder plus a deep package can pass the Windows 260 character path limit, so the program is made in a
# short temporary copy of the tree
short_tree="$(mktemp -d /tmp/carpXXXXXX)"
trap 'rm -rf "$short_tree"' EXIT
cp -R "$tree/." "$short_tree/"
cd "$short_tree" || exit 1
generated="$(java -Xmx2g "$generator" . jprogram.carp -clinits)" || { echo "$generated"; exit 1; }
echo "$generated" | grep -v -E '^Carp program: (same name interface|a class of another package)' | head -60
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^; j(class|interface) [A-Za-z0-9_\$]+" -r --include='*.carp' . | sed 's/^.* //' | sort -u > "$object_dir/defined.txt"
cp jprogram.carp "$object_dir/"

errors=0
# A class no file of the program defines, a member or virtual method no class of the program has, a function two files
# define, a register without a definition or an untranslated file: the module fails
findings="$(echo "$generated" | grep -c -E '^Carp (missing class|unresolved|duplicate function|untranslated file):')"
errors=$((errors + findings))
# carp --check type checks every function (it exits 0 even on errors: every output line but the end marker is an error)
output="$(timeout 3600 "$compiler" "${compiler_flags[@]}" jprogram.carp +RTS -N1 -M3500m -RTS < /dev/null 2>&1 | tr -d '\r')"
status=$?
diagnostics="$(echo "$output" | grep -v -x -F "$loaded" | grep -v -E '^[[:space:]]*$')"
diagnostic_count=0
if [ -n "$diagnostics" ]; then
    diagnostic_count="$(echo "$diagnostics" | wc -l)"
    echo "$diagnostics" | head -60
fi
errors=$((errors + diagnostic_count))
if [ "$status" != "0" ]; then
    echo "carp exit status $status"
    errors=$((errors + 1))
fi
if ! echo "$output" | grep -q -x -F "$loaded"; then
    echo "carp did not reach the end of the program (no \"$loaded\" line)"
    errors=$((errors + 1))
fi
run_failed=0
if [ "$errors" = "0" ]; then
    # The C of the program, built and run: every static initializer
    gcc_exe="${CARP_GCC:-C:/AIOGnuCOBOL/mingw64/bin/gcc.exe}"
    exe="allbinary_carp_${artifact}_clinits.exe"
    # Only the functions main reaches (CarpRunProgramPruner: the C output time grows faster than the program)
    pruned="$(java -Xmx2g "$pruner" jprogram.carp jprogram_run.carp 2>&1)"
    echo "$pruned"
    cp jprogram_run.carp "$object_dir/" 2>/dev/null
    generate_output="$(timeout 3600 "$compiler" -b --generate-only jprogram_run.carp +RTS -N1 -A256m -M3500m -RTS < /dev/null 2>&1 | tr -d '\r')"
    generate_status=$?
    if [ "$generate_status" != "0" ] || [ ! -s out/main.c ]; then
        echo "$generate_output" | grep -v -x -F "$loaded" | head -40
        echo "carp -b --generate-only failed (exit $generate_status)"
        run_failed=1
    else
        gcc_output="$(PATH="$(dirname "$(cygpath -u "$gcc_exe")"):$PATH" timeout 1800 "$gcc_exe" -O0 -w -o "$exe" -I "$CARP_DIR/core/" -I . -D_CRT_SECURE_NO_WARNINGS out/main.c -lm 2>&1 | tr -d '\r')"
        gcc_status=$?
        if [ "$gcc_status" != "0" ] || [ ! -f "$exe" ]; then
            echo "$gcc_output" | head -40
            echo "gcc failed (exit $gcc_status)"
            run_failed=1
        else
            run_output="$(timeout "${CARP_RUN_TIMEOUT:-120}" "./$exe" < /dev/null 2>&1 | tr -d '\r')"
            run_status=$?
            echo "$run_output" | grep -v -E '^Carp static initializer' | head -60
            # Every reset static initializer exception and the count line reach the build log
            echo "$run_output" | grep -E '^Carp static initializer'
            if [ "$run_status" != "0" ]; then
                echo "Carp run exit status $run_status"
                run_failed=1
            fi
            if ! echo "$run_output" | grep -q -E '^Carp static initializers run: [0-9]+ \([0-9]+ left an exception\)$'; then
                echo "Carp run did not reach its end (no \"Carp static initializers run:\" line)"
                run_failed=1
            fi
        fi
    fi
    errors=$((errors + run_failed))
fi
if [ "$errors" = "0" ]; then
    echo "Carp checked: $artifact"
    exit 0
fi
echo "Carp errors: $errors (generator findings $findings, carp diagnostics $diagnostic_count, carp exit $status, build/run failed $run_failed)"
echo "Carp build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
