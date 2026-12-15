#!/usr/bin/env bash
#
# mayhem/build.sh — build project64's INI parser (Source/Common) and texture-pack image readers
# (Project64-video TxImage) for fuzzing. Upstream ships no functional test suite, so there is no
# mayhem/test.sh and no test build.
#
# Upstream builds only with MSVC (.sln/.vcxproj), so this compiles the portable Common library
# sources directly with clang. Two compile shims live in mayhem/shim/ (no upstream file is edited):
#   msvc.h     force-included prelude: standard headers MSVC pulls in implicitly, plus a few MSVC names
#   file_va.h  File.cpp only: its non-Windows ReadInterger calls va_start in a non-variadic function
# Outputs: /mayhem/fuzz_ini_file and /mayhem/fuzz_tximage (libFuzzer), each with a -standalone
#          run-once reproducer.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
# SanCov for the fuzzed code: $LIB_FUZZING_ENGINE only instruments the TU it is linked into, so the
# library and harness objects get -fsanitize=fuzzer-no-link unconditionally.
FUZZ_CFLAGS="$SANITIZER_FLAGS -fsanitize=fuzzer-no-link"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
M="$SRC/mayhem"
OUT="$M/build"            # gitignored (mayhem/.gitignore)
mkdir -p "$OUT/fuzz"

# -fno-sized-deallocation: the same upstream pattern (new char[n] freed by unique_ptr<char>) would
# otherwise also call the sized `operator delete(p, 1)` — an ASan new-delete-type-mismatch on every file.
CXXSTD="-std=c++17 -fno-sized-deallocation -I$SRC/Source -include $M/shim/msvc.h"
COMMON_SRCS=$(ls "$SRC"/Source/Common/*.cpp | grep -v '/MemTest.cpp$')

# compile <outdir> <flags...> : every Common source into <outdir>/*.o, in parallel
compile_common() {
  local outdir="$1"; shift
  local flags="$*"
  printf '%s\n' $COMMON_SRCS | xargs -P "$MAYHEM_JOBS" -I{} bash -c '
    f="$1"; out="$2"; shift 2
    extra=""; case "$f" in */Common/File.cpp) extra="-include '"$M"'/shim/file_va.h";; esac
    $CXX '"$CXXSTD"' $extra "$@" -c "$f" -o "$out/$(basename "$f" .cpp).o"' _ {} "$outdir" $flags
}

# 1) The project (Common) with sanitizers + DWARF 3, and the harness pieces.
compile_common "$OUT/fuzz" $FUZZ_CFLAGS $DEBUG_FLAGS
rm -f "$OUT/libcommon_fuzz.a"; ar rcs "$OUT/libcommon_fuzz.a" "$OUT"/fuzz/*.o
$CXX $CXXSTD $FUZZ_CFLAGS $DEBUG_FLAGS -c "$M/harnesses/fuzz_ini_file.cpp" -o "$OUT/fuzz_ini_file.o"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$M/harnesses/array_new_scalar.cc" -o "$OUT/array_new_scalar.o"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$M/lsan_off.cc" -o "$OUT/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$OUT/standalone_main.o"

# 1b) Texture-pack image readers (Project64-video's TxImage) with the vendored libpng + zlib.
#     -ftrivial-auto-var-init=zero on TxImage.cpp only: its BMP/DDS headers are `unsigned long`/`long`
#     fields filled by 4-byte freads (MSVC's LLP64 layout), so on LP64 Linux the upper half of each
#     field would be whatever the previous input left on the stack. Zeroing makes every input's
#     result depend on that input alone (and matches the Windows values for positive fields).
mkdir -p "$OUT/tx"
TXI="-I$SRC/Source -I$SRC/Source/3rdParty -I$SRC/Source/3rdParty/zlib"
for f in "$SRC"/Source/3rdParty/png/png*.c; do   # png.vcxproj's sources: all but the pngtest program
  case "$f" in */pngtest.c) continue;; esac
  $CC $FUZZ_CFLAGS $DEBUG_FLAGS $TXI -c "$f" -o "$OUT/tx/$(basename "$f" .c).o"
done
for f in "$SRC"/Source/3rdParty/zlib/*.c; do      # TxImage also links writePNG, so deflate is needed
  case "$f" in */gz*.c) continue;; esac           # gzip file I/O: unused by libpng
  $CC $FUZZ_CFLAGS $DEBUG_FLAGS -c "$f" -o "$OUT/tx/z_$(basename "$f" .c).o"
done
$CXX $CXXSTD $FUZZ_CFLAGS $DEBUG_FLAGS $TXI -ftrivial-auto-var-init=zero \
  -c "$SRC/Source/Project64-video/TextureEnhancer/TxImage.cpp" -o "$OUT/tx/TxImage.o"
$CXX $CXXSTD $FUZZ_CFLAGS $DEBUG_FLAGS $TXI -c "$M/harnesses/fuzz_tximage.cpp" -o "$OUT/fuzz_tximage.o"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/fuzz_tximage.o" "$OUT"/tx/*.o "$OUT/lsan_off.o" \
  -o "$SRC/fuzz_tximage"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$OUT/standalone_main.o" "$OUT/fuzz_tximage.o" "$OUT"/tx/*.o "$OUT/lsan_off.o" \
  -o "$SRC/fuzz_tximage-standalone"

# 2) libFuzzer binary + standalone reproducer.
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$OUT/fuzz_ini_file.o" "$OUT/array_new_scalar.o" \
  "$OUT/lsan_off.o" "$OUT/libcommon_fuzz.a" -lpthread -ldl -o "$SRC/fuzz_ini_file"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$OUT/standalone_main.o" "$OUT/fuzz_ini_file.o" "$OUT/array_new_scalar.o" \
  "$OUT/lsan_off.o" "$OUT/libcommon_fuzz.a" -lpthread -ldl -o "$SRC/fuzz_ini_file-standalone"

echo "build.sh: built $SRC/fuzz_ini_file, $SRC/fuzz_tximage (+ -standalone)"
