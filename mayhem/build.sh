#!/usr/bin/env bash
#
# mayhem/build.sh — build Seamly2D's fuzz harnesses and the qmuparser self-test.
#
# Upstream builds with qmake; we use the same .pro files as shadow builds under
# mayhem/build/ (gitignored by upstream's `build/` rule), so the tree itself stays clean:
#   mayhem/build/fuzz/   qmuparser, vmisc, ifc static libs with $SANITIZER_FLAGS $DEBUG_FLAGS
#   mayhem/build/normal/ qmuparser + src/test/ParserTest with the project's normal flags (test.sh)
# Re-runnable and offline: Qt and xerces-c come from apt in the image; make is incremental.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS
export LC_ALL=C.UTF-8 2>/dev/null || true

cd "$SRC"
QMAKE="${QMAKE:-qmake6}"
FUZZ_B="$SRC/mayhem/build/fuzz"
NORM_B="$SRC/mayhem/build/normal"

# qmake_build <build-root> <relative .pro dir> <name> <extra flags>
qmake_build() {
  local root="$1" dir="$2" name="$3" flags="$4"
  mkdir -p "$root/$dir"
  ( cd "$root/$dir" \
    && "$QMAKE" -spec linux-clang "$SRC/$dir/$name.pro" CONFIG+=release CONFIG-=debug \
         "QMAKE_CC=$CC" "QMAKE_CXX=$CXX" "QMAKE_LINK=$CXX" \
         "QMAKE_CFLAGS+=$flags" "QMAKE_CXXFLAGS+=$flags" "QMAKE_LFLAGS+=$flags" \
         -after "CONFIG-=precompile_header" \
    && make -j"$MAYHEM_JOBS" )
}

# 1) Sanitized + DWARF-3 project libraries (the fuzzed code), with libFuzzer's coverage
#    instrumentation (-fsanitize=fuzzer-no-link) so the fuzzer sees edges inside them.
FUZZ_FLAGS="$SANITIZER_FLAGS $DEBUG_FLAGS"
LIB_FLAGS="$FUZZ_FLAGS -fsanitize=fuzzer-no-link"
for lib in qmuparser vmisc ifc; do
  qmake_build "$FUZZ_B" "src/libs/$lib" "$lib" "$LIB_FLAGS"
done

# 2) Harnesses: libFuzzer binary + run-once standalone reproducer each.
QT_CFLAGS="$(pkg-config --cflags Qt6Widgets Qt6Xml Qt6PrintSupport Qt6Core)"
QT_LIBS="$(pkg-config --libs Qt6Widgets Qt6Xml Qt6PrintSupport Qt6Gui Qt6Core)"
HCXXFLAGS="-std=c++17 -fPIC -O1 -DQT_NO_DEBUG -DV_NO_ASSERT -DV_NO_DEBUG -DQT_MESSAGELOGCONTEXT
  -I$SRC/src/libs -I$SRC/src/libs/qmuparser -I$SRC/src/libs/ifc -I$SRC/src/libs/vmisc $QT_CFLAGS"
LIBS_QMU="$FUZZ_B/src/libs/qmuparser/bin/libqmuparser.a"
LIBS_ALL="-Wl,--start-group $FUZZ_B/src/libs/ifc/bin/libifc.a $FUZZ_B/src/libs/vmisc/bin/libvmisc.a $LIBS_QMU -Wl,--end-group"

OBJ="$FUZZ_B/harness-obj"
# Fuzzer binaries land in mayhem/bin/ (gitignored by upstream's `bin/` rule).
BIN="$SRC/mayhem/bin"
mkdir -p "$BIN"
mkdir -p "$OBJ"
$CXX $FUZZ_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$OBJ/lsan_off.o"
$CC $FUZZ_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OBJ/standalone_main.o"

# link_harness <name> <source> <extra cxxflags> <libs>
link_harness() {
  local name="$1" src="$2" extra="$3" libs="$4"
  # shellcheck disable=SC2086
  $CXX $LIB_FLAGS $HCXXFLAGS $extra -c "$src" -o "$OBJ/$name.o"
  # shellcheck disable=SC2086
  $CXX $FUZZ_FLAGS $LIB_FUZZING_ENGINE "$OBJ/$name.o" "$OBJ/lsan_off.o" $libs $QT_LIBS -lxerces-c \
    -o "$BIN/$name"
  # shellcheck disable=SC2086
  $CXX $FUZZ_FLAGS "$OBJ/standalone_main.o" "$OBJ/$name.o" "$OBJ/lsan_off.o" $libs $QT_LIBS -lxerces-c \
    -o "$BIN/$name-standalone"
}

link_harness fuzz_qmuparser          "$SRC/mayhem/harnesses/fuzz_qmuparser.cpp" "" "$LIBS_QMU"
link_harness fuzz_pattern_converter  "$SRC/mayhem/harnesses/fuzz_converter.cpp" "-DFUZZ_KIND=1" "$LIBS_ALL"
link_harness fuzz_measurements_converter "$SRC/mayhem/harnesses/fuzz_converter.cpp" "-DFUZZ_KIND=2" "$LIBS_ALL"
link_harness fuzz_label_template_converter "$SRC/mayhem/harnesses/fuzz_converter.cpp" "-DFUZZ_KIND=3" "$LIBS_ALL"

# 3) Upstream's own qmuparser test suite (src/test/ParserTest runs qmu::Test::QmuParserTester,
#    hundreds of known-answer formula evaluations) with the project's NORMAL flags.
qmake_build "$NORM_B" "src/libs/qmuparser" qmuparser "$COVERAGE_FLAGS"
qmake_build "$NORM_B" "src/test/ParserTest" ParserTest "$COVERAGE_FLAGS"
test -x "$NORM_B/src/test/ParserTest/bin/ParserTest" || { ls -R "$NORM_B/src/test/ParserTest" >&2; exit 1; }
echo "build.sh: done"
