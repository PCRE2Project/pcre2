# CMakeLists.txt
#
# This file enables PCRE2 to be built with the CMake configuration and build
# tool. Download CMake in source or binary form from http://www.cmake.org/
# Converted to support PCRE2 from the original PCRE file, August 2014.
#
# Original listfile by Christian Ehrlicher <Ch.Ehrlicher@gmx.de>
# Refined and expanded by Daniel Richard G. <skunk@iSKUNK.ORG>
# 2007-09-14 mod by Sheri so 7.4 supported configuration options can be entered
# 2007-09-19 Adjusted by PH to retain previous default settings
# 2007-12-26 (a) On UNIX, use names libpcre instead of just pcre
#            (b) Ensure pcretest and pcregrep link with the local library,
#                not a previously-installed one.
#            (c) Add PCRE_SUPPORT_LIBREADLINE, PCRE_SUPPORT_LIBZ, and
#                PCRE_SUPPORT_LIBBZ2.
# 2008-01-20 Brought up to date to include several new features by Christian
#            Ehrlicher.
# 2008-01-22 Sheri added options for backward compatibility of library names
#            when building with minGW:
#            if "ON", NON_STANDARD_LIB_PREFIX causes shared libraries to
#            be built without "lib" as prefix. (The libraries will be named
#            pcre.dll, pcreposix.dll and pcrecpp.dll).
#            if "ON", NON_STANDARD_LIB_SUFFIX causes shared libraries to
#            be built with suffix of "-0.dll". (The libraries will be named
#            libpcre-0.dll, libpcreposix-0.dll and libpcrecpp-0.dll - same names
#            built by default with Configure and Make.
# 2008-01-23 PH removed the automatic build of pcredemo.
# 2008-04-22 PH modified READLINE support so it finds NCURSES when needed.
# 2008-07-03 PH updated for revised UCP property support (change of files)
# 2009-03-23 PH applied Steven Van Ingelgem's patch to change the name
#            CMAKE_BINARY_DIR to PROJECT_BINARY_DIR so that it works when PCRE
#            is included within another project.
# 2009-03-23 PH applied a modified version of Steven Van Ingelgem's patches to
#            add options to stop the building of pcregrep and the tests, and
#            to disable the final configuration report.
# 2009-04-11 PH applied Christian Ehrlicher's patch to show compiler flags that
#            are set by specifying a release type.
# 2010-01-02 PH added test for stdint.h
# 2010-03-02 PH added test for inttypes.h
# 2011-08-01 PH added PCREGREP_BUFSIZE
# 2011-08-22 PH added PCRE_SUPPORT_JIT
# 2011-09-06 PH modified WIN32 ADD_TEST line as suggested by Sergey Cherepanov
# 2011-09-06 PH added PCRE_SUPPORT_PCREGREP_JIT
# 2011-10-04 Sheri added support for including coff data in windows shared libraries
#            compiled with MINGW if pcre.rc and/or pcreposix.rc are placed in
#            the source dir by the user prior to building
# 2011-10-04 Sheri changed various add_test's to use exes' location built instead
#            of DEBUG location only (likely only matters in MSVC)
# 2011-10-04 Sheri added scripts to provide needed variables to RunTest and
#            RunGrepTest (used for UNIX and Msys)
# 2011-10-04 Sheri added scripts to provide needed variables and to execute
#            RunTest.bat in Win32 (for effortless testing with "make test")
# 2011-10-04 Sheri Increased minimum required cmake version
# 2012-01-06 PH removed pcre_info.c and added pcre_string_utils.c
# 2012-01-10 Zoltan Herczeg added libpcre16 support
# 2012-01-13 Stephen Kelly added out of source build support
# 2012-01-17 PH applied Stephen Kelly's patch to parse the version data out
#            of the configure.ac file
# 2012-02-26 PH added support for libedit
# 2012-09-06 PH added support for PCRE_EBCDIC_NL25
# 2012-09-08 ChPe added PCRE32 support
# 2012-10-23 PH added support for VALGRIND and GCOV
# 2012-12-08 PH added patch from Daniel Richard G to quash some MSVC warnings
# 2013-07-01 PH realized that the "support" for GCOV was a total nonsense and
#            so it has been removed.
# 2013-10-08 PH got rid of the "source" command, which is a bash-ism (use ".")
# 2013-11-05 PH added support for PARENS_NEST_LIMIT
# 2014-08-29 PH converted the file for PCRE2 (which has no C++).
# 2015-04-24 PH added support for PCRE2_DEBUG
# 2015-07-16 PH updated for new pcre2_find_bracket source module
# 2015-08-24 PH correct C_FLAGS setting (patch from Roy Ivy III)
# 2015-10=16 PH added support for never-backslash-C
# 2016-03-01 PH applied Chris Wilson's patch for MSVC static
# 2016-06-24 PH applied Chris Wilson's second patch, putting the first under
#            a new option instead of being unconditional.
# 2016-10-05 PH fixed a typo (PCRE should be PCRE2) in above patch
#            fix by David Gaussmann
# 2016-10-07 PH added PCREGREP_MAX_BUFSIZE
# 2017-03-11 PH turned HEAP_MATCH_RECURSE into a NO-OP for 10.30
# 2017-04-08 PH added HEAP_LIMIT
# 2017-06-15 ZH added SUPPORT_JIT_SEALLOC support
# 2018-06-19 PH added checks for stdint.h and inttypes.h (later removed)
# 2018-06-27 PH added Daniel's patch to increase the stack for MSVC
# 2018-11-14 PH removed unnecessary checks for stdint.h and inttypes.h
# 2018-11-16 PH added PCRE2GREP_SUPPORT_CALLOUT_FORK support and tidied
# 2019-02-16 PH hacked to avoid CMP0026 policy issue (see comments below)
# 2020-03-16 PH renamed dftables as pcre2_dftables (as elsewhere)
# 2020-03-24 PH changed CMAKE_MODULE_PATH definition to add, not replace
# 2020-04-08 Carlo added function check for secure_getenv, fixed strerror
# 2020-04-16 enh added check for __attribute__((uninitialized))
# 2020-04-25 PH applied patches from Uwe Korn to support pkg-config and
#            library versioning.
# 2020-04-25 Carlo added function check for mkostemp used in ProtExecAllocator
# 2020-04-28 PH added function check for memfd_create based on Carlo's patch
# 2020-05-25 PH added a check for Intel CET
# 2020-12-03 PH altered the definition of pcre2test as suggested by Daniel
# 2021-06-29 JWSB added the option to build static library with PIC.
# 2021-07-05 JWSB modified such both the static and shared library can be
#            build in one go.
# 2021-08-28 PH increased minimum version
# 2021-08-28 PH added test for realpath()
# 2022-12-10 PH added support for pcre2posix_test
# 2023-01-15 Carlo added C99 as the minimum required
# 2023-08-06 PH added support for setting variable length lookbehind maximum
# 2025-03-27 Theodore used standard CMake constructs to export the library's
#            targets.

# -----------------------------------------------------------------------------
# Project setup
# -----------------------------------------------------------------------------

message(STATUS "Using CMake version ${CMAKE_VERSION} (${CMAKE_COMMAND})")

# Increased minimum to 3.15 to allow use of string(REPEAT). Increase policy
# version to 3.31 to obtain better defaults such as CMP0126 and CMP0137.
#
# Note that for all policies between 3.15 and 3.31, we must therefore support
# both the old and new behaviour.
cmake_minimum_required(VERSION 3.15...3.31 FATAL_ERROR)

project(PCRE2 C)
if("c_std_11" IN_LIST CMAKE_C_COMPILE_FEATURES)
  set(CMAKE_C_STANDARD 11)
elseif("c_std_99" IN_LIST CMAKE_C_COMPILE_FEATURES)
  set(CMAKE_C_STANDARD 99)
else()
  message(FATAL_ERROR "C compiler must support at least C99.")
endif()
set(CMAKE_C_STANDARD_REQUIRED TRUE)
set(CMAKE_C_VISIBILITY_PRESET hidden)

set(ALL_COMPILE_DEFINITIONS "")
set(ALL_INCLUDE_DIRECTORIES "")

# Solaris-specific fix for "CMAKE_C_VISIBILITY_PRESET": this feature was only
# recently added to CMake for the `cc` compiler (Oracle Developer Studio). The
# CMake version from OpenCSW and Oracle's package repository is too old and
# requires this fix.
if(
  CMAKE_SYSTEM_NAME STREQUAL "SunOS"
  AND CMAKE_VERSION VERSION_LESS 3.31
  AND CMAKE_C_COMPILER_ID STREQUAL "SunPro"
  AND CMAKE_C_COMPILER_VERSION VERSION_GREATER_EQUAL 5.15
)
  set(CMAKE_C_COMPILE_OPTIONS_VISIBILITY "-fvisibility=")
endif()

# Use 'MSVC' to detect a compiler using arguments compatible with cl.exe's syntax
# (so, MSVC, but also clang-cl.exe, acting as a drop-in replacement to cl.exe).
# Use 'WIN32' to detect any compiler targeting the Windows platform (MSVC, but
# also ordinary clang.exe taking Clang's commandline arguments).
# Use 'PCRE2_MSVC_ABI' to detect targetting ordinary Windows binaries using the
# MSVC ABI.
set(PCRE2_MSVC_ABI FALSE)
if(WIN32 AND (MSVC OR CMAKE_C_SIMULATE_ID STREQUAL "MSVC"))
  set(PCRE2_MSVC_ABI TRUE)
endif()

# Small over-approximation to detect linking against the Windows CRT.
if(WIN32)
  list(APPEND ALL_COMPILE_DEFINITIONS _CRT_SECURE_NO_DEPRECATE _CRT_SECURE_NO_WARNINGS)
endif()

# For our modules in cmake/. This uses list(APPEND) rather than set() to allow
# setting CMAKE_MODULE_PATH on the command line.
list(APPEND CMAKE_MODULE_PATH ${PROJECT_SOURCE_DIR}/cmake)

# Useful properties for working with multi/single-config generators.
get_property(PCRE2_MULTI_CONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(PCRE2_MULTI_CONFIG)
  set(PCRE2_CONFIGURATION_TYPES ${CMAKE_CONFIGURATION_TYPES})
else()
  set(PCRE2_CONFIGURATION_TYPES "${CMAKE_BUILD_TYPE}")
endif()

# -----------------------------------------------------------------------------
# External packages
# -----------------------------------------------------------------------------

find_package(BZip2)
find_package(ZLIB)
find_package(Readline)
find_package(Editline)

# -----------------------------------------------------------------------------
# Configuration checks
# -----------------------------------------------------------------------------

include(CheckCSourceCompiles)
include(CheckFunctionExists)
include(CheckSymbolExists)
include(CheckIncludeFile)
include(CheckTypeSize)
include(CMakePackageConfigHelpers)
include(CMakePushCheckState)
include(GNUInstallDirs) # for CMAKE_INSTALL_LIBDIR
include(PCRE2CheckVscript)
include(PCRE2UseSystemExtensions)
include(PCRE2WarningAsError)

check_include_file(assert.h HAVE_ASSERT_H)
check_include_file(dirent.h HAVE_DIRENT_H)
check_include_file(sys/stat.h HAVE_SYS_STAT_H)
check_include_file(sys/types.h HAVE_SYS_TYPES_H)
check_include_file(unistd.h HAVE_UNISTD_H)
check_include_file(windows.h HAVE_WINDOWS_H)

# Check whether any system-wide extensions need to be enabled, in order for
# OS functionality to be exposed.
pcre2_use_system_extensions(SYSTEM_EXTENSION_COMPILE_DEFINITIONS)
list(APPEND ALL_COMPILE_DEFINITIONS ${SYSTEM_EXTENSION_COMPILE_DEFINITIONS})

# Propagate _GNU_SOURCE from our system-extension checks so that these
# check_symbol_exists() calls can find GNU-specific symbols.
macro(pcre2_check_with_system_extensions)
  cmake_push_check_state(RESET)
  # The CMAKE_REQUIRED_DEFINITIONS API is a bit legacy and needs the -D prefix.
  set(tmp_compile_definitions "${SYSTEM_EXTENSION_COMPILE_DEFINITIONS}")
  list(TRANSFORM tmp_compile_definitions PREPEND "-D")
  list(APPEND CMAKE_REQUIRED_DEFINITIONS ${tmp_compile_definitions})
  unset(tmp_compile_definitions)

  check_symbol_exists(memfd_create "sys/mman.h" HAVE_MEMFD_CREATE) # glibc 2.27
  check_symbol_exists(secure_getenv "stdlib.h" HAVE_SECURE_GETENV) # glibc 2.17
  check_symbol_exists(setrlimit "sys/resource.h" HAVE_SETRLIMIT)
  cmake_pop_check_state()
endmacro()
pcre2_check_with_system_extensions()

check_c_source_compiles(
  [=[
  #ifdef __STDC_NO_ATOMICS__
  #error "C compiler does not support standard C atomics"
  #endif
  #include <stdatomic.h>
  int main(void) {
    atomic_int value;
    atomic_init(&value, 0);
    return atomic_load(&value);
  }
  ]=]
  HAVE_STDATOMIC_H
)

check_c_source_compiles(
  [=[
  #include <stdlib.h>
  #include <limits.h>
  int main(int c, char *v[]) { char buf[PATH_MAX]; return realpath(v[c], buf) == NULL; }
  ]=]
  HAVE_REALPATH
)

# Many CMake tests use highly-dubious C source code which generates warnings
# (for example, calling a function with the wrong signature just to see whether
# the linker can find it). These couple of tests here though need to be compiled
# with -Werror to be effective.
macro(pcre2_check_with_werror)
  cmake_push_check_state()
  if(NOT DEFINED CMAKE_REQUIRED_FLAGS)
    set(CMAKE_REQUIRED_FLAGS "")
  endif()
  pcre2_warning_as_error(WARNING_AS_ERROR_FLAGS)
  set(CMAKE_REQUIRED_FLAGS "${CMAKE_REQUIRED_FLAGS} ${WARNING_AS_ERROR_FLAGS}")

  check_c_source_compiles(
    "int main(void) { char buf[128] __attribute__((uninitialized)); (void)buf; return 0; }"
    HAVE_ATTRIBUTE_UNINITIALIZED
  )

  if(PCRE2_MSVC_ABI)
    set(HAVE_VISIBILITY 0)
  else()
    check_c_source_compiles(
      [=[
      extern __attribute__ ((visibility ("default"))) int f(void);
      int main(void) { return f(); }
      int f(void) { return 42; }
      ]=]
      HAVE_VISIBILITY
    )
  endif()
  if(CMAKE_C_COMPILE_OPTIONS_VISIBILITY AND NOT HAVE_VISIBILITY)
    # Hmm. We don't know of any way to set a symbol to have default visibility, other
    # than the common "__attribute__((visibility("default")))". But CMake thinks that
    # the compiler supports CMAKE_C_VISIBILITY_PRESET. The build is likely to fail to
    # generate a usable shared library.
    message(
      WARNING
      "C compiler uses the visibility flag ${CMAKE_C_COMPILE_OPTIONS_VISIBILITY}. We did not detect support for __attribute__((visibility(\"default\"))). We do not know how to set a symbol to have default visibility."
    )
  elseif(HAVE_VISIBILITY AND NOT CMAKE_C_COMPILE_OPTIONS_VISIBILITY)
    # Here, the build may well work, but it's possible that CMake isn't correctly
    # suppressing the visibility of private symbols.
    message(
      WARNING
      "C compiler appears to support __attribute__((visibility(\"default\"))). However, CMake is not using a visibility flag. The visibility of private symbols may not be correct."
    )
  endif()
  if(HAVE_VISIBILITY)
    set(PCRE2_EXPORT [=[__attribute__ ((visibility ("default")))]=])
  else()
    set(PCRE2_EXPORT "")
  endif()
  cmake_pop_check_state()
endmacro()
pcre2_check_with_werror()

check_c_source_compiles("int main(void) { __assume(1); return 0; }" HAVE_BUILTIN_ASSUME)

check_c_source_compiles(
  [=[
  #include <stddef.h>
  int main(void) { int a,b; size_t m; __builtin_mul_overflow(a,b,&m); return 0; }
  ]=]
  HAVE_BUILTIN_MUL_OVERFLOW
)

check_c_source_compiles(
  "int main(int c, char *v[]) { if (c) __builtin_unreachable(); return (int)(*v[0]); }"
  HAVE_BUILTIN_UNREACHABLE
)

# Detect support for linker scripts.
pcre2_check_vscript(HAVE_VSCRIPT VSCRIPT_FLAG HAVE_VSCRIPT_NO_STAR)

# Check whether Intel CET is enabled, and if so, adjust compiler flags.
check_c_source_compiles(
  [=[
  #ifndef __CET__
  #error CET is not enabled
  #endif
  int main() { return 0; }
  ]=]
  INTEL_CET_ENABLED
)
if(INTEL_CET_ENABLED)
  set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -mshstk")
endif()

# -----------------------------------------------------------------------------
# User-configurable options
# -----------------------------------------------------------------------------
#
# Note: CMakeSetup displays these in alphabetical order, regardless of
# the order we use here.

option(BUILD_SHARED_LIBS "Build shared libraries." OFF)

option(BUILD_STATIC_LIBS "Build static libraries." ON)

option(PCRE2_BUILD_PCRE2_8 "Build 8 bit PCRE2 library" ON)

option(PCRE2_BUILD_PCRE2_16 "Build 16 bit PCRE2 library" OFF)

option(PCRE2_BUILD_PCRE2_32 "Build 32 bit PCRE2 library" OFF)

option(PCRE2_STATIC_PIC "Build the static library with the option position independent code enabled." OFF)

set(PCRE2_DEBUG "IfDebugBuild" CACHE STRING "Include debugging code")
set_property(CACHE PCRE2_DEBUG PROPERTY STRINGS "IfDebugBuild" "ON" "OFF")

option(PCRE2_DISABLE_PERCENT_ZT "Disable the use of %zu and %td (rarely needed)" OFF)

option(
  PCRE2_EBCDIC
  "Use EBCDIC coding instead of ASCII. (This is rarely used outside of mainframe systems.)"
  OFF
)

option(PCRE2_EBCDIC_NL25 "Use 0x25 as EBCDIC NL character instead of 0x15; implies EBCDIC." OFF)

option(
  PCRE2_EBCDIC_IGNORING_COMPILER
  "Force EBCDIC 1047 using numeric literals rather than C character literals; implies EBCDIC."
  OFF
)

option(PCRE2_REBUILD_CHARTABLES "Rebuild char tables" OFF)

set(
  PCRE2_LINK_SIZE
  "2"
  CACHE STRING
  "Internal link size (2, 3 or 4 allowed). See LINK_SIZE in src/config.h.generic for details."
)

set(
  PCRE2_PARENS_NEST_LIMIT
  "250"
  CACHE STRING
  "Default nested parentheses limit. See PARENS_NEST_LIMIT in src/config.h.generic for details."
)

set(
  PCRE2_HEAP_LIMIT
  "20000000"
  CACHE STRING
  "Default limit on heap memory (kibibytes). See HEAP_LIMIT in src/config.h.generic for details."
)

set(PCRE2_MAX_VARLOOKBEHIND "255" CACHE STRING "Default limit on variable lookbehinds.")

set(
  PCRE2_MATCH_LIMIT
  "10000000"
  CACHE STRING
  "Default limit on internal looping. See MATCH_LIMIT in src/config.h.generic for details."
)

set(
  PCRE2_MATCH_LIMIT_DEPTH
  "MATCH_LIMIT"
  CACHE STRING
  "Default limit on internal depth of search (an integer or MATCH_LIMIT). See MATCH_LIMIT_DEPTH in src/config.h.generic for details."
)

set(
  PCRE2GREP_BUFSIZE
  "20480"
  CACHE STRING
  "Buffer starting size parameter for pcre2grep. See PCRE2GREP_BUFSIZE in src/config.h.generic for details."
)

set(
  PCRE2GREP_MAX_BUFSIZE
  "1048576"
  CACHE STRING
  "Buffer maximum size parameter for pcre2grep. See PCRE2GREP_MAX_BUFSIZE in src/config.h.generic for details."
)

set(PCRE2_NEWLINE "LF" CACHE STRING "What to recognize as a newline (one of CR, LF, CRLF, ANY, ANYCRLF, NUL).")

set(PCRE2_HEAP_MATCH_RECURSE OFF CACHE BOOL "Obsolete option: do not use")
mark_as_advanced(PCRE2_HEAP_MATCH_RECURSE)

set(PCRE2_SUPPORT_JIT "OFF" CACHE STRING "Enable support for Just-in-time compiling (OFF, ON, or AUTO).")
set_property(CACHE PCRE2_SUPPORT_JIT PROPERTY STRINGS "OFF" "ON" "AUTO")

if(${CMAKE_SYSTEM_NAME} MATCHES Linux|NetBSD)
  option(PCRE2_SUPPORT_JIT_SEALLOC "Enable SELinux compatible execmem allocator in JIT (experimental)." OFF)
else()
  set(PCRE2_SUPPORT_JIT_SEALLOC IGNORE)
endif()

option(PCRE2GREP_SUPPORT_JIT "Enable use of Just-in-time compiling in pcre2grep." ON)

option(PCRE2GREP_SUPPORT_CALLOUT "Enable callout string support in pcre2grep." ON)

option(PCRE2GREP_SUPPORT_CALLOUT_FORK "Enable callout string fork support in pcre2grep." ON)

option(PCRE2_SUPPORT_UNICODE "Enable support for Unicode and UTF-8/UTF-16/UTF-32 encoding." ON)

option(
  PCRE2_SUPPORT_BSR_ANYCRLF
  "ON=Backslash-R matches only LF CR and CRLF, OFF=Backslash-R matches all Unicode Linebreaks"
  OFF
)

option(PCRE2_NEVER_BACKSLASH_C "If ON, backslash-C (upper case C) is locked out." OFF)

option(PCRE2_SUPPORT_VALGRIND "Enable Valgrind support." OFF)

option(PCRE2_FUZZ_SUPPORT "Enable fuzzer support (requires the 8-bit library)." OFF)
option(PCRE2_DIFF_FUZZ_SUPPORT "Enable differential fuzzer support (requires fuzz support and JIT)" OFF)

option(PCRE2_SHOW_REPORT "Show the final configuration report" ON)
option(PCRE2_BUILD_PCRE2GREP "Build pcre2grep" ON)
option(PCRE2_BUILD_TESTS "Build the tests" ON)

set(
  PCRE2_INSTALL_CMAKEDIR
  "${CMAKE_INSTALL_LIBDIR}/cmake/pcre2"
  CACHE STRING
  "Path used during CMake install for placing PCRE2's CMake config files, relative to the installation root (prefix)"
)

if(CMAKE_C_LINKER_SUPPORTS_PDB)
  # Despite the name "INSTALL_MSVC_PDB", this actually controls whether .pdb files
  # are installed, regardless of the compiler.
  option(INSTALL_MSVC_PDB "ON=Install .pdb files, if produced" OFF)
endif()

set(PCRE2_HAS_IMPORT_LIBRARY FALSE)
if(DEFINED CMAKE_IMPORT_LIBRARY_SUFFIX)
  if(NOT "${CMAKE_IMPORT_LIBRARY_SUFFIX}" STREQUAL "")
    set(PCRE2_HAS_IMPORT_LIBRARY TRUE)
  endif()
endif()
if(PCRE2_HAS_IMPORT_LIBRARY)
  # Our "-static" postfix is a bit idiosyncratic, so we should allow it to be customized by the user.
  # Customising this filename was added for use by vcpkg.
  # The default "-static" postfix is used regardless of the BUILD_STATIC_LIBS and BUILD_SHARED_LIBS settings, for output stability.
  set(PCRE2_STATIC_LIBRARY_POSTFIX_DEFAULT "")
  if("${CMAKE_STATIC_LIBRARY_PREFIX}" STREQUAL "${CMAKE_IMPORT_LIBRARY_PREFIX}" AND
     "${CMAKE_STATIC_LIBRARY_SUFFIX}" STREQUAL "${CMAKE_IMPORT_LIBRARY_SUFFIX}")
    set(PCRE2_STATIC_LIBRARY_POSTFIX_DEFAULT "-static")
  endif()
  set(PCRE2_STATIC_LIBRARY_POSTFIX "${PCRE2_STATIC_LIBRARY_POSTFIX_DEFAULT}" CACHE STRING "Postfix to append to static library output names, before any suffix provided by the toolchain (CMAKE_STATIC_LIBRARY_SUFFIX). Static library .lib files may conflict with the import library .lib files corresponding to a shared library DLL. Must be set to a non-empty string if both static and shared library outputs are selected and a name collision occurs.")
endif()

if(HAVE_VSCRIPT)
  option(PCRE2_SYMVERS "Enable library symbol versioning" ON)
endif()

# bzip2 lib
if(BZip2_FOUND)
  option(PCRE2_SUPPORT_LIBBZ2 "Enable support for linking pcre2grep with libbz2." ON)
endif()

# zlib
if(ZLIB_FOUND)
  option(PCRE2_SUPPORT_LIBZ "Enable support for linking pcre2grep with libz." ON)
endif()

# editline lib
if(Editline_FOUND)
  option(
    PCRE2_SUPPORT_LIBEDIT
    "Enable support for linking pcre2test with libedit. Cannot be combined with libreadline support."
    OFF
  )
endif()

# readline lib
if(Readline_FOUND)
  option(
    PCRE2_SUPPORT_LIBREADLINE
    "Enable support for linking pcre2test with libreadline. Cannot be combined with libedit support."
    ON
  )
endif()

# -----------------------------------------------------------------------------
# Build configuration
# -----------------------------------------------------------------------------

list(APPEND ALL_INCLUDE_DIRECTORIES ${PROJECT_BINARY_DIR}/interface ${PROJECT_BINARY_DIR}/src ${PROJECT_SOURCE_DIR}/src)

list(APPEND ALL_COMPILE_DEFINITIONS "HAVE_CONFIG_H")

if(PCRE2_DEBUG STREQUAL "IfDebugBuild")
  list(APPEND ALL_COMPILE_DEFINITIONS "$<$<CONFIG:Debug>:PCRE2_DEBUG>")
elseif(PCRE2_DEBUG)
  list(APPEND ALL_COMPILE_DEFINITIONS "PCRE2_DEBUG")
endif()

if(NOT BUILD_SHARED_LIBS AND NOT BUILD_STATIC_LIBS)
  message(FATAL_ERROR "At least one of BUILD_SHARED_LIBS or BUILD_STATIC_LIBS must be enabled.")
endif()

if(NOT PCRE2_BUILD_PCRE2_8 AND NOT PCRE2_BUILD_PCRE2_16 AND NOT PCRE2_BUILD_PCRE2_32)
  message(
    FATAL_ERROR
    "At least one of PCRE2_BUILD_PCRE2_8, PCRE2_BUILD_PCRE2_16 or PCRE2_BUILD_PCRE2_32 must be enabled"
  )
endif()

if(PCRE2_BUILD_PCRE2_8)
  set(SUPPORT_PCRE2_8 1)
endif()

if(PCRE2_BUILD_PCRE2_16)
  set(SUPPORT_PCRE2_16 1)
endif()

if(PCRE2_BUILD_PCRE2_32)
  set(SUPPORT_PCRE2_32 1)
endif()

if(PCRE2_BUILD_PCRE2GREP AND NOT PCRE2_BUILD_PCRE2_8)
  message(STATUS "** PCRE2_BUILD_PCRE2_8 must be enabled for the pcre2grep program")
  set(PCRE2_BUILD_PCRE2GREP OFF)
endif()

if(PCRE2_SUPPORT_LIBBZ2)
  if(NOT BZip2_FOUND)
    message(
      FATAL_ERROR
      " libbz2 not found. Set BZIP2_INCLUDE_DIRS to a compatible header\n"
      " or set BZip2_ROOT to a full bzip2 installed tree, as needed."
    )
  endif()
endif()

if(PCRE2_SUPPORT_LIBZ)
  if(NOT ZLIB_FOUND)
    message(
      FATAL_ERROR
      " zlib not found. Set ZLIB_INCLUDE_DIRS to a compatible header\n"
      " or set ZLIB_ROOT to a full zlib installed tree, as needed."
    )
  endif()
endif()

if(PCRE2_SUPPORT_LIBEDIT)
  if(NOT Editline_FOUND)
    message(
      FATAL_ERROR
      " libedit not found. Set EDITLINE_INCLUDE_DIRS to a compatible header\n"
      " or set Editline_ROOT to a full libedit installed tree, as needed."
    )
  endif()
endif()

if(PCRE2_SUPPORT_LIBREADLINE)
  if(NOT Readline_FOUND)
    message(
      FATAL_ERROR
      " libreadline not found. Set READLINE_INCLUDE_DIRS to a compatible header\n"
      " or set Readline_ROOT to a full libreadline installed tree, as needed."
    )
  endif()
endif()

if(PCRE2_SUPPORT_LIBREADLINE AND PCRE2_SUPPORT_LIBEDIT)
  if(Readline_FOUND)
    message(
      FATAL_ERROR
      " Only one of the readline compatible libraries can be enabled.\n"
      " Disable libreadline with -DPCRE2_SUPPORT_LIBREADLINE=OFF"
    )
  endif()
endif()

if(PCRE2_SUPPORT_BSR_ANYCRLF)
  set(BSR_ANYCRLF 1)
endif()

if(PCRE2_NEVER_BACKSLASH_C)
  set(NEVER_BACKSLASH_C 1)
endif()

if(PCRE2_SUPPORT_UNICODE)
  set(SUPPORT_UNICODE 1)
endif()

# Handle JIT auto-detection
if(PCRE2_SUPPORT_JIT STREQUAL "AUTO")
  # Try to compile a test that checks if SLJIT supports this CPU
  function(pcre2_check_sljit_supports_this_cpu out_var)
    set(first_run FALSE)
    if(NOT DEFINED SLJIT_SUPPORTS_THIS_CPU)
      set(first_run TRUE)
    endif()

    cmake_push_check_state(RESET)
    set(CMAKE_REQUIRED_INCLUDES "${PROJECT_SOURCE_DIR}/deps/sljit")
    set(
      _jit_test_source
      "
      #define SLJIT_CONFIG_AUTO 1
      #include \"./sljit_src/sljitConfigCPU.h\"
      #if (defined SLJIT_CONFIG_UNSUPPORTED && SLJIT_CONFIG_UNSUPPORTED)
      #error unsupported
      #endif
      int main(void) { return 0; }
    "
    )
    check_c_source_compiles("${_jit_test_source}" SLJIT_SUPPORTS_THIS_CPU)
    cmake_pop_check_state()

    if(SLJIT_SUPPORTS_THIS_CPU)
      if(first_run)
        message(STATUS "JIT auto-detection: supported on this CPU")
      endif()
      set(${out_var} ON PARENT_SCOPE)
    else()
      if(first_run)
        message(STATUS "JIT auto-detection: not supported on this CPU")
      endif()
      set(${out_var} OFF PARENT_SCOPE)
    endif()
  endfunction()

  pcre2_check_sljit_supports_this_cpu(PCRE2_SUPPORT_JIT_DETECTED)
elseif(PCRE2_SUPPORT_JIT)
  set(PCRE2_SUPPORT_JIT_DETECTED ON)
else()
  set(PCRE2_SUPPORT_JIT_DETECTED OFF)
endif()

if(PCRE2_SUPPORT_JIT_DETECTED)
  set(SUPPORT_JIT 1)
  if(UNIX)
    find_package(Threads REQUIRED)
    if(CMAKE_USE_PTHREADS_INIT)
      set(REQUIRE_PTHREAD 1)
    endif()
  endif()
endif()

if(PCRE2_SUPPORT_JIT_SEALLOC)
  set(SLJIT_PROT_EXECUTABLE_ALLOCATOR 1)
endif()

if(PCRE2GREP_SUPPORT_JIT)
  set(SUPPORT_PCRE2GREP_JIT 1)
endif()

if(PCRE2GREP_SUPPORT_CALLOUT)
  set(SUPPORT_PCRE2GREP_CALLOUT 1)
  if(PCRE2GREP_SUPPORT_CALLOUT_FORK)
    set(SUPPORT_PCRE2GREP_CALLOUT_FORK 1)
  endif()
endif()

if(PCRE2_SUPPORT_VALGRIND)
  set(SUPPORT_VALGRIND 1)
endif()

# Fuzz support validation
if(PCRE2_FUZZ_SUPPORT)
  if(NOT PCRE2_BUILD_PCRE2_8)
    message(FATAL_ERROR "Fuzzer support requires the 8-bit library (PCRE2_BUILD_PCRE2_8)")
  endif()
endif()

if(PCRE2_DIFF_FUZZ_SUPPORT)
  if(NOT PCRE2_FUZZ_SUPPORT)
    message(FATAL_ERROR "Differential fuzzing support requires fuzzing support (PCRE2_FUZZ_SUPPORT)")
  endif()
  if(NOT PCRE2_SUPPORT_JIT_DETECTED)
    message(FATAL_ERROR "Differential fuzzing support requires JIT support (PCRE2_SUPPORT_JIT)")
  endif()
  set(SUPPORT_DIFF_FUZZ 1)
endif()

if(PCRE2_DISABLE_PERCENT_ZT)
  set(DISABLE_PERCENT_ZT 1)
endif()

set(PCRE2TEST_LIBS "")
set(PCRE2GREP_LIBS "")
set(PCRE2TEST_INCLUDE_DIRECTORIES "")
set(PCRE2GREP_INCLUDE_DIRECTORIES "")

if(PCRE2_SUPPORT_LIBREADLINE)
  set(SUPPORT_LIBREADLINE 1)
  list(APPEND PCRE2TEST_LIBS ${READLINE_LIBRARIES})
  list(APPEND PCRE2TEST_INCLUDE_DIRECTORIES ${READLINE_INCLUDE_DIRS})
endif()

# libedit is a plug-compatible alternative to libreadline

if(PCRE2_SUPPORT_LIBEDIT)
  set(SUPPORT_LIBEDIT 1)
  list(APPEND PCRE2TEST_LIBS ${EDITLINE_LIBRARIES})
  list(APPEND PCRE2TEST_INCLUDE_DIRECTORIES ${EDITLINE_INCLUDE_DIRS})
endif()

if(PCRE2_SUPPORT_LIBZ)
  set(SUPPORT_LIBZ 1)
  list(APPEND PCRE2GREP_LIBS ${ZLIB_LIBRARIES})
  list(APPEND PCRE2GREP_INCLUDE_DIRECTORIES ${ZLIB_INCLUDE_DIRS})
endif()

if(PCRE2_SUPPORT_LIBBZ2)
  set(SUPPORT_LIBBZ2 1)
  list(APPEND PCRE2GREP_LIBS ${BZIP2_LIBRARIES})
  list(APPEND PCRE2GREP_INCLUDE_DIRECTORIES ${BZIP2_INCLUDE_DIRS})
endif()

set(NEWLINE_DEFAULT "")

if(PCRE2_NEWLINE STREQUAL "CR")
  set(NEWLINE_DEFAULT "1")
endif()
if(PCRE2_NEWLINE STREQUAL "LF")
  set(NEWLINE_DEFAULT "2")
endif()
if(PCRE2_NEWLINE STREQUAL "CRLF")
  set(NEWLINE_DEFAULT "3")
endif()
if(PCRE2_NEWLINE STREQUAL "ANY")
  set(NEWLINE_DEFAULT "4")
endif()
if(PCRE2_NEWLINE STREQUAL "ANYCRLF")
  set(NEWLINE_DEFAULT "5")
endif()
if(PCRE2_NEWLINE STREQUAL "NUL")
  set(NEWLINE_DEFAULT "6")
endif()

if(NEWLINE_DEFAULT STREQUAL "")
  message(
    FATAL_ERROR
    "The PCRE2_NEWLINE variable must be set to one of the following values: \"LF\", \"CR\", \"CRLF\", \"ANY\", \"ANYCRLF\"."
  )
endif()

set(REBUILD_CHARTABLES OFF)
if(PCRE2_REBUILD_CHARTABLES)
  set(REBUILD_CHARTABLES ON)
endif()

set(EBCDIC OFF)
if(PCRE2_EBCDIC)
  set(EBCDIC ON)
endif()

if(PCRE2_EBCDIC_NL25)
  set(EBCDIC ON)
  set(EBCDIC_NL25 ON)
endif()

if(PCRE2_EBCDIC_IGNORING_COMPILER)
  set(EBCDIC ON)
  set(EBCDIC_IGNORING_COMPILER ON)
endif()

# Make sure that if EBCDIC is set (without EBCDIC_IGNORING_COMPILER), then
# REBUILD_CHARTABLES is also enabled.
# Also check that UTF support is not requested, because PCRE2 cannot handle
# EBCDIC and UTF in the same build. To do so it would need to use different
# character constants depending on the mode.
# Also, EBCDIC cannot be used with 16-bit and 32-bit libraries.
if(EBCDIC)
  if(NOT EBCDIC_IGNORING_COMPILER)
    set(REBUILD_CHARTABLES ON)
  endif()
  if(PCRE2_SUPPORT_UNICODE)
    message(FATAL_ERROR "Support for EBCDIC and Unicode cannot be enabled at the same time")
  endif()
  if(PCRE2_BUILD_PCRE2_16 OR PCRE2_BUILD_PCRE2_32)
    message(FATAL_ERROR "EBCDIC support is available only for the 8-bit library")
  endif()
endif()

# Detect the Autotools-generated copy of config.h and pcre2.h. I sometimes switch
# between Autoconf and other build systems, and the conflicting copies of config.h
# generate some very unintuitive build errors.
foreach(header IN ITEMS config.h pcre2.h)
  # An in-source CMake build generates ${PROJECT_BINARY_DIR}/src/config.h itself.
  if(header STREQUAL "config.h" AND PROJECT_SOURCE_DIR STREQUAL PROJECT_BINARY_DIR)
    continue()
  endif()
  if(EXISTS "${PROJECT_SOURCE_DIR}/src/${header}" OR IS_SYMLINK "${PROJECT_SOURCE_DIR}/src/${header}")
    message(
      FATAL_ERROR
      "Source-tree header src/${header} conflicts with CMake-generated headers. "
      "Remove it before configuring with CMake. "
      "After an in-source Autotools build, run 'make distclean' first."
    )
  endif()
endforeach()

# -----------------------------------------------------------------------------
# Release and library version information
# -----------------------------------------------------------------------------

# These lines are updated by UpdateRelease.rb
set(PCRE2_MAJOR "10")
set(PCRE2_MINOR "50")
set(PCRE2_PRERELEASE "-DEV")
set(PCRE2_DATE "2026-11-31")
set(LIBPCRE2_POSIX_VERSION "3:10:0")
set(LIBPCRE2_8_VERSION "17:0:17")
set(LIBPCRE2_16_VERSION "17:0:17")
set(LIBPCRE2_32_VERSION "17:0:17")

macro(_pcre2_parse_lib_version variable_prefix)
  string(REPLACE ":" ";" ${variable_prefix}_VERSION_LIST ${${variable_prefix}_VERSION})
  list(GET ${variable_prefix}_VERSION_LIST 0 ${variable_prefix}_VERSION_CURRENT)
  list(GET ${variable_prefix}_VERSION_LIST 1 ${variable_prefix}_VERSION_REVISION)
  list(GET ${variable_prefix}_VERSION_LIST 2 ${variable_prefix}_VERSION_AGE)

  math(EXPR ${variable_prefix}_SOVERSION "${${variable_prefix}_VERSION_CURRENT} - ${${variable_prefix}_VERSION_AGE}")
  math(EXPR ${variable_prefix}_MACHO_COMPATIBILITY_VERSION "${${variable_prefix}_VERSION_CURRENT} + 1")
  math(EXPR ${variable_prefix}_MACHO_CURRENT_VERSION "${${variable_prefix}_VERSION_CURRENT} + 1")
  set(
    ${variable_prefix}_MACHO_CURRENT_VERSION
    "${${variable_prefix}_MACHO_CURRENT_VERSION}.${${variable_prefix}_VERSION_REVISION}"
  )
  set(
    ${variable_prefix}_VERSION
    "${${variable_prefix}_SOVERSION}.${${variable_prefix}_VERSION_AGE}.${${variable_prefix}_VERSION_REVISION}"
  )
endmacro()

_pcre2_parse_lib_version(LIBPCRE2_POSIX)
_pcre2_parse_lib_version(LIBPCRE2_8)
_pcre2_parse_lib_version(LIBPCRE2_16)
_pcre2_parse_lib_version(LIBPCRE2_32)

# -----------------------------------------------------------------------------
# Generated files
# -----------------------------------------------------------------------------

configure_file(src/config-cmake.h.in ${PROJECT_BINARY_DIR}/src/config.h @ONLY)

configure_file(src/pcre2.h.in ${PROJECT_BINARY_DIR}/interface/pcre2.h @ONLY)
configure_file(src/pcre2posix.h ${PROJECT_BINARY_DIR}/interface/pcre2posix.h COPYONLY)

# Configure the version script files.

if(HAVE_VSCRIPT AND PCRE2_SYMVERS)
  if(HAVE_VSCRIPT_NO_STAR)
    set(PCRE2_EXTRA_LOCAL_SYMS "")
  else()
    set(PCRE2_EXTRA_LOCAL_SYMS "  local: *;")
  endif()

  configure_file(src/libpcre2-8.sym.in ${PROJECT_BINARY_DIR}/src/libpcre2-8.sym @ONLY)
  configure_file(src/libpcre2-16.sym.in ${PROJECT_BINARY_DIR}/src/libpcre2-16.sym @ONLY)
  configure_file(src/libpcre2-32.sym.in ${PROJECT_BINARY_DIR}/src/libpcre2-32.sym @ONLY)
  configure_file(src/libpcre2-posix.sym.in ${PROJECT_BINARY_DIR}/src/libpcre2-posix.sym @ONLY)
endif()

# -----------------------------------------------------------------------------
# Character table generation
# -----------------------------------------------------------------------------

if(REBUILD_CHARTABLES)
  add_executable(pcre2_dftables src/pcre2_dftables.c)
  target_compile_definitions(pcre2_dftables PRIVATE ${ALL_COMPILE_DEFINITIONS})
  target_include_directories(pcre2_dftables PRIVATE ${ALL_INCLUDE_DIRECTORIES})
  add_custom_command(
    OUTPUT ${PROJECT_BINARY_DIR}/src/pcre2_chartables.c
    COMMAND pcre2_dftables
    ARGS ${PROJECT_BINARY_DIR}/src/pcre2_chartables.c
    DEPENDS pcre2_dftables
    COMMENT "Generating character tables (pcre2_chartables.c) for current locale"
    VERBATIM
  )
elseif(NOT PCRE2_EBCDIC)
  configure_file(
    ${PROJECT_SOURCE_DIR}/src/pcre2_chartables.c.dist
    ${PROJECT_BINARY_DIR}/src/pcre2_chartables.c
    COPYONLY
  )
elseif(PCRE2_EBCDIC_NL25)
  configure_file(
    ${PROJECT_SOURCE_DIR}/src/pcre2_chartables.c.ebcdic-1047-nl25
    ${PROJECT_BINARY_DIR}/src/pcre2_chartables.c
    COPYONLY
  )
else()
  configure_file(
    ${PROJECT_SOURCE_DIR}/src/pcre2_chartables.c.ebcdic-1047-nl15
    ${PROJECT_BINARY_DIR}/src/pcre2_chartables.c
    COPYONLY
  )
endif()

# -----------------------------------------------------------------------------
# Source code
# -----------------------------------------------------------------------------

set(PCRE2_HEADERS ${PROJECT_BINARY_DIR}/interface/pcre2.h)

set(
  PCRE2_SOURCES
  src/pcre2_auto_possess.c
  ${PROJECT_BINARY_DIR}/src/pcre2_chartables.c
  src/pcre2_chkdint.c
  src/pcre2_compile.c
  src/pcre2_compile_cgroup.c
  src/pcre2_compile_class.c
  src/pcre2_config.c
  src/pcre2_context.c
  src/pcre2_convert.c
  src/pcre2_dfa_match.c
  src/pcre2_error.c
  src/pcre2_extuni.c
  src/pcre2_find_bracket.c
  src/pcre2_jit_compile.c
  src/pcre2_maketables.c
  src/pcre2_match.c
  src/pcre2_match_data.c
  src/pcre2_match_next.c
  src/pcre2_newline.c
  src/pcre2_ord2utf.c
  src/pcre2_pattern_info.c
  src/pcre2_script_run.c
  src/pcre2_serialize.c
  src/pcre2_string_utils.c
  src/pcre2_study.c
  src/pcre2_substitute.c
  src/pcre2_substring.c
  src/pcre2_tables.c
  src/pcre2_ucd.c
  src/pcre2_valid_utf.c
  src/pcre2_xclass.c
)

set(PCRE2_SHARED_SOURCES "")

set(PCRE2POSIX_HEADERS ${PROJECT_BINARY_DIR}/interface/pcre2posix.h)
set(PCRE2POSIX_SOURCES src/pcre2posix.c)
set(PCRE2POSIX_SHARED_SOURCES "")

# It's possible that some users may still make use of the facility to place
# their own resource files in the PCRE2 source directory to customize the DLLs.

if(WIN32)
  if(EXISTS "${PROJECT_SOURCE_DIR}/pcre2.rc")
    list(APPEND PCRE2_SHARED_SOURCES "${PROJECT_SOURCE_DIR}/pcre2.rc")
  endif()

  if(EXISTS "${PROJECT_SOURCE_DIR}/pcre2posix.rc")
    list(APPEND PCRE2POSIX_SHARED_SOURCES "${PROJECT_SOURCE_DIR}/pcre2posix.rc")
  endif()
endif()

# -----------------------------------------------------------------------------
# Libraries
# -----------------------------------------------------------------------------

# Make sure to not link debug libs against release libs and vice versa.
if(WIN32 AND NOT DEFINED CMAKE_DEBUG_POSTFIX)
  set(CMAKE_DEBUG_POSTFIX "d")
endif()

# Detect whether pcre2-*.lib collides (same filename would be produced by both
# static and shared build). In this case, we budge the static library filename to
# avoid this. This seems preferable to altering the filename conditionally; or
# to placing the outputs in different directories (which would prevent clients
# copying all outputs to a common location).
set(STATIC_LIB_POSTFIX "")
if(PCRE2_HAS_IMPORT_LIBRARY)
  if("${CMAKE_STATIC_LIBRARY_PREFIX}" STREQUAL "${CMAKE_IMPORT_LIBRARY_PREFIX}" AND
     "${PCRE2_STATIC_LIBRARY_POSTFIX}${CMAKE_STATIC_LIBRARY_SUFFIX}" STREQUAL "${CMAKE_IMPORT_LIBRARY_SUFFIX}" AND
     BUILD_STATIC_LIBS AND BUILD_SHARED_LIBS)
    message(FATAL_ERROR "Static and shared libraries are being built with colliding suffix \"${CMAKE_IMPORT_LIBRARY_SUFFIX}\"; PCRE2_STATIC_LIBRARY_POSTFIX must be used to avoid this.")
  endif()
  set(STATIC_LIB_POSTFIX "${PCRE2_STATIC_LIBRARY_POSTFIX}")
endif()

set(EXPORT_INSTALL_TARGETS "") # Registered for installation and exported for CMake consumers
set(PRIVATE_INSTALL_TARGETS "") # Registered for installation but not exported for CMake consumers
set(INSTALL_DLL_PDB_FILES "")

# 8-bit library

if(PCRE2_BUILD_PCRE2_8)
  if(BUILD_STATIC_LIBS)
    # Static 8-bit library

    add_library(pcre2-8-static STATIC ${PCRE2_HEADERS} ${PCRE2_SOURCES})
    list(APPEND EXPORT_INSTALL_TARGETS pcre2-8-static)

    target_compile_definitions(
      pcre2-8-static
      PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=8
      PUBLIC PCRE2_STATIC
    )
    target_include_directories(
      pcre2-8-static
      PRIVATE ${ALL_INCLUDE_DIRECTORIES}
      PUBLIC "$<BUILD_INTERFACE:${PROJECT_BINARY_DIR}/interface>" "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
    )
    set_target_properties(
      pcre2-8-static
      PROPERTIES
        MACHO_COMPATIBILITY_VERSION "${LIBPCRE2_8_MACHO_COMPATIBILITY_VERSION}"
        MACHO_CURRENT_VERSION "${LIBPCRE2_8_MACHO_CURRENT_VERSION}"
        VERSION ${LIBPCRE2_8_VERSION}
        SOVERSION ${LIBPCRE2_8_SOVERSION}
        OUTPUT_NAME "pcre2-8${STATIC_LIB_POSTFIX}"
    )
    if(REQUIRE_PTHREAD)
      target_link_libraries(pcre2-8-static Threads::Threads)
    endif()
    if(PCRE2_STATIC_PIC)
      set_target_properties(pcre2-8-static PROPERTIES POSITION_INDEPENDENT_CODE 1)
    endif()

    # Static POSIX library

    add_library(pcre2-posix-static STATIC ${PCRE2POSIX_HEADERS} ${PCRE2POSIX_SOURCES})
    list(APPEND EXPORT_INSTALL_TARGETS pcre2-posix-static)

    target_compile_definitions(pcre2-posix-static PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=8)
    target_include_directories(
      pcre2-posix-static
      PRIVATE ${ALL_INCLUDE_DIRECTORIES}
      PUBLIC "$<BUILD_INTERFACE:${PROJECT_BINARY_DIR}/interface>" "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
    )
    set_target_properties(
      pcre2-posix-static
      PROPERTIES
        MACHO_COMPATIBILITY_VERSION "${LIBPCRE2_POSIX_MACHO_COMPATIBILITY_VERSION}"
        MACHO_CURRENT_VERSION "${LIBPCRE2_POSIX_MACHO_CURRENT_VERSION}"
        VERSION ${LIBPCRE2_POSIX_VERSION}
        SOVERSION ${LIBPCRE2_POSIX_SOVERSION}
        OUTPUT_NAME "pcre2-posix${STATIC_LIB_POSTFIX}"
    )
    target_link_libraries(pcre2-posix-static pcre2-8-static)
    if(PCRE2_STATIC_PIC)
      set_target_properties(pcre2-posix-static PROPERTIES POSITION_INDEPENDENT_CODE 1)
    endif()
  endif()

  if(BUILD_SHARED_LIBS)
    # Shared 8-bit library

    add_library(pcre2-8-shared SHARED ${PCRE2_HEADERS} ${PCRE2_SOURCES} ${PCRE2_SHARED_SOURCES})
    list(APPEND EXPORT_INSTALL_TARGETS pcre2-8-shared)
    list(APPEND INSTALL_DLL_PDB_FILES "$<TARGET_PDB_FILE:pcre2-8-shared>")

    target_compile_definitions(pcre2-8-shared PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=8)
    target_include_directories(
      pcre2-8-shared
      PRIVATE ${ALL_INCLUDE_DIRECTORIES}
      PUBLIC "$<BUILD_INTERFACE:${PROJECT_BINARY_DIR}/interface>" "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
    )
    set_target_properties(
      pcre2-8-shared
      PROPERTIES
        MACHO_COMPATIBILITY_VERSION "${LIBPCRE2_8_MACHO_COMPATIBILITY_VERSION}"
        MACHO_CURRENT_VERSION "${LIBPCRE2_8_MACHO_CURRENT_VERSION}"
        VERSION ${LIBPCRE2_8_VERSION}
        SOVERSION ${LIBPCRE2_8_SOVERSION}
        OUTPUT_NAME pcre2-8
    )
    if(REQUIRE_PTHREAD)
      target_link_libraries(pcre2-8-shared Threads::Threads)
    endif()
    if(HAVE_VSCRIPT AND PCRE2_SYMVERS)
      target_link_options(pcre2-8-shared PRIVATE LINKER:${VSCRIPT_FLAG},${PROJECT_BINARY_DIR}/src/libpcre2-8.sym)
      set_target_properties(pcre2-8-shared PROPERTIES LINK_DEPENDS ${PROJECT_BINARY_DIR}/src/libpcre2-8.sym)
    endif()

    # Shared POSIX library

    add_library(pcre2-posix-shared SHARED ${PCRE2POSIX_HEADERS} ${PCRE2POSIX_SOURCES} ${PCRE2POSIX_SHARED_SOURCES})
    list(APPEND EXPORT_INSTALL_TARGETS pcre2-posix-shared)
    list(APPEND INSTALL_DLL_PDB_FILES "$<TARGET_PDB_FILE:pcre2-posix-shared>")

    target_compile_definitions(
      pcre2-posix-shared
      PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=8
      PUBLIC PCRE2POSIX_SHARED
    )
    target_include_directories(
      pcre2-posix-shared
      PRIVATE ${ALL_INCLUDE_DIRECTORIES}
      PUBLIC "$<BUILD_INTERFACE:${PROJECT_BINARY_DIR}/interface>" "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
    )
    target_link_libraries(pcre2-posix-shared pcre2-8-shared)
    set_target_properties(
      pcre2-posix-shared
      PROPERTIES
        MACHO_COMPATIBILITY_VERSION "${LIBPCRE2_POSIX_MACHO_COMPATIBILITY_VERSION}"
        MACHO_CURRENT_VERSION "${LIBPCRE2_POSIX_MACHO_CURRENT_VERSION}"
        VERSION ${LIBPCRE2_POSIX_VERSION}
        SOVERSION ${LIBPCRE2_POSIX_SOVERSION}
        OUTPUT_NAME pcre2-posix
    )
    if(HAVE_VSCRIPT AND PCRE2_SYMVERS)
      target_link_options(pcre2-posix-shared PRIVATE LINKER:${VSCRIPT_FLAG},${PROJECT_BINARY_DIR}/src/libpcre2-posix.sym)
      set_target_properties(pcre2-posix-shared PROPERTIES LINK_DEPENDS ${PROJECT_BINARY_DIR}/src/libpcre2-posix.sym)
    endif()
  endif()

  if(BUILD_STATIC_LIBS)
    add_library(pcre2-8 ALIAS pcre2-8-static)
    add_library(pcre2-posix ALIAS pcre2-posix-static)
  else()
    add_library(pcre2-8 ALIAS pcre2-8-shared)
    add_library(pcre2-posix ALIAS pcre2-posix-shared)
  endif()
endif()

# 16-bit library

if(PCRE2_BUILD_PCRE2_16)
  if(BUILD_STATIC_LIBS)
    # Static 16-bit library

    add_library(pcre2-16-static STATIC ${PCRE2_HEADERS} ${PCRE2_SOURCES})
    list(APPEND EXPORT_INSTALL_TARGETS pcre2-16-static)

    target_compile_definitions(
      pcre2-16-static
      PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=16
      PUBLIC PCRE2_STATIC
    )
    target_include_directories(
      pcre2-16-static
      PRIVATE ${ALL_INCLUDE_DIRECTORIES}
      PUBLIC "$<BUILD_INTERFACE:${PROJECT_BINARY_DIR}/interface>" "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
    )
    set_target_properties(
      pcre2-16-static
      PROPERTIES
        MACHO_COMPATIBILITY_VERSION "${LIBPCRE2_16_MACHO_COMPATIBILITY_VERSION}"
        MACHO_CURRENT_VERSION "${LIBPCRE2_16_MACHO_CURRENT_VERSION}"
        VERSION ${LIBPCRE2_16_VERSION}
        SOVERSION ${LIBPCRE2_16_SOVERSION}
        OUTPUT_NAME "pcre2-16${STATIC_LIB_POSTFIX}"
    )
    if(REQUIRE_PTHREAD)
      target_link_libraries(pcre2-16-static Threads::Threads)
    endif()
    if(PCRE2_STATIC_PIC)
      set_target_properties(pcre2-16-static PROPERTIES POSITION_INDEPENDENT_CODE 1)
    endif()
  endif()

  if(BUILD_SHARED_LIBS)
    # Shared 16-bit library

    add_library(pcre2-16-shared SHARED ${PCRE2_HEADERS} ${PCRE2_SOURCES} ${PCRE2_SHARED_SOURCES})
    list(APPEND EXPORT_INSTALL_TARGETS pcre2-16-shared)
    list(APPEND INSTALL_DLL_PDB_FILES "$<TARGET_PDB_FILE:pcre2-16-shared>")

    target_compile_definitions(pcre2-16-shared PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=16)
    target_include_directories(
      pcre2-16-shared
      PRIVATE ${ALL_INCLUDE_DIRECTORIES}
      PUBLIC "$<BUILD_INTERFACE:${PROJECT_BINARY_DIR}/interface>" "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
    )
    set_target_properties(
      pcre2-16-shared
      PROPERTIES
        MACHO_COMPATIBILITY_VERSION "${LIBPCRE2_16_MACHO_COMPATIBILITY_VERSION}"
        MACHO_CURRENT_VERSION "${LIBPCRE2_16_MACHO_CURRENT_VERSION}"
        VERSION ${LIBPCRE2_16_VERSION}
        SOVERSION ${LIBPCRE2_16_SOVERSION}
        OUTPUT_NAME pcre2-16
    )
    if(REQUIRE_PTHREAD)
      target_link_libraries(pcre2-16-shared Threads::Threads)
    endif()
    if(HAVE_VSCRIPT AND PCRE2_SYMVERS)
      target_link_options(pcre2-16-shared PRIVATE LINKER:${VSCRIPT_FLAG},${PROJECT_BINARY_DIR}/src/libpcre2-16.sym)
      set_target_properties(pcre2-16-shared PROPERTIES LINK_DEPENDS ${PROJECT_BINARY_DIR}/src/libpcre2-16.sym)
    endif()
  endif()

  if(BUILD_STATIC_LIBS)
    add_library(pcre2-16 ALIAS pcre2-16-static)
  else()
    add_library(pcre2-16 ALIAS pcre2-16-shared)
  endif()
endif()

# 32-bit library

if(PCRE2_BUILD_PCRE2_32)
  if(BUILD_STATIC_LIBS)
    # Static 32-bit library

    add_library(pcre2-32-static STATIC ${PCRE2_HEADERS} ${PCRE2_SOURCES})
    list(APPEND EXPORT_INSTALL_TARGETS pcre2-32-static)

    target_compile_definitions(
      pcre2-32-static
      PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=32
      PUBLIC PCRE2_STATIC
    )
    target_include_directories(
      pcre2-32-static
      PRIVATE ${ALL_INCLUDE_DIRECTORIES}
      PUBLIC "$<BUILD_INTERFACE:${PROJECT_BINARY_DIR}/interface>" "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
    )
    set_target_properties(
      pcre2-32-static
      PROPERTIES
        MACHO_COMPATIBILITY_VERSION "${LIBPCRE2_32_MACHO_COMPATIBILITY_VERSION}"
        MACHO_CURRENT_VERSION "${LIBPCRE2_32_MACHO_CURRENT_VERSION}"
        VERSION ${LIBPCRE2_32_VERSION}
        SOVERSION ${LIBPCRE2_32_SOVERSION}
        OUTPUT_NAME "pcre2-32${STATIC_LIB_POSTFIX}"
    )
    if(REQUIRE_PTHREAD)
      target_link_libraries(pcre2-32-static Threads::Threads)
    endif()
    if(PCRE2_STATIC_PIC)
      set_target_properties(pcre2-32-static PROPERTIES POSITION_INDEPENDENT_CODE 1)
    endif()
  endif()

  if(BUILD_SHARED_LIBS)
    # Shared 32-bit library

    add_library(pcre2-32-shared SHARED ${PCRE2_HEADERS} ${PCRE2_SOURCES} ${PCRE2_SHARED_SOURCES})
    list(APPEND EXPORT_INSTALL_TARGETS pcre2-32-shared)
    list(APPEND INSTALL_DLL_PDB_FILES "$<TARGET_PDB_FILE:pcre2-32-shared>")

    target_compile_definitions(pcre2-32-shared PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=32)
    target_include_directories(
      pcre2-32-shared
      PRIVATE ${ALL_INCLUDE_DIRECTORIES}
      PUBLIC "$<BUILD_INTERFACE:${PROJECT_BINARY_DIR}/interface>" "$<INSTALL_INTERFACE:${CMAKE_INSTALL_INCLUDEDIR}>"
    )
    set_target_properties(
      pcre2-32-shared
      PROPERTIES
        MACHO_COMPATIBILITY_VERSION "${LIBPCRE2_32_MACHO_COMPATIBILITY_VERSION}"
        MACHO_CURRENT_VERSION "${LIBPCRE2_32_MACHO_CURRENT_VERSION}"
        VERSION ${LIBPCRE2_32_VERSION}
        SOVERSION ${LIBPCRE2_32_SOVERSION}
        OUTPUT_NAME pcre2-32
    )
    if(REQUIRE_PTHREAD)
      target_link_libraries(pcre2-32-shared Threads::Threads)
    endif()
    if(HAVE_VSCRIPT AND PCRE2_SYMVERS)
      target_link_options(pcre2-32-shared PRIVATE LINKER:${VSCRIPT_FLAG},${PROJECT_BINARY_DIR}/src/libpcre2-32.sym)
      set_target_properties(pcre2-32-shared PROPERTIES LINK_DEPENDS ${PROJECT_BINARY_DIR}/src/libpcre2-32.sym)
    endif()
  endif()

  if(BUILD_STATIC_LIBS)
    add_library(pcre2-32 ALIAS pcre2-32-static)
  else()
    add_library(pcre2-32 ALIAS pcre2-32-shared)
  endif()
endif()

# -----------------------------------------------------------------------------
# Package metadata
# -----------------------------------------------------------------------------

set(PACKAGE_VERSION "${PCRE2_MAJOR}.${PCRE2_MINOR}${PCRE2_PRERELEASE}")
# In pkg-config versions, a tilde sorts prereleases before the final release.
string(REPLACE "-" "~" PCRE2_PKGCONFIG_VERSION "${PCRE2_MAJOR}.${PCRE2_MINOR}${PCRE2_PRERELEASE}")
set(prefix ${CMAKE_INSTALL_PREFIX})
set(exec_prefix "\${prefix}")
if(IS_ABSOLUTE "${CMAKE_INSTALL_LIBDIR}")
  set(libdir "${CMAKE_INSTALL_LIBDIR}")
else()
  set(libdir "\${exec_prefix}/${CMAKE_INSTALL_LIBDIR}")
endif()
if(IS_ABSOLUTE "${CMAKE_INSTALL_INCLUDEDIR}")
  set(includedir "${CMAKE_INSTALL_INCLUDEDIR}")
else()
  set(includedir "\${prefix}/${CMAKE_INSTALL_INCLUDEDIR}")
endif()

set(CONFIG_BINARY_DIR "${PROJECT_BINARY_DIR}")
if(PCRE2_MULTI_CONFIG)
  string(APPEND CONFIG_BINARY_DIR "/$<CONFIG>")
endif()

# There is no singular value for LIB_POSTFIX, because we made the postfix
# dependent on whether it's a Release/Debug build on Windows. Set it to a
# generator expression which is the conditional concatenation of all the
# possible postfixes, so that it expands to the active configuration's suffix.
set(LIB_POSTFIX "")
foreach(config IN LISTS PCRE2_CONFIGURATION_TYPES)
  string(TOUPPER "${config}" config_upper)
  if(DEFINED CMAKE_${config_upper}_POSTFIX)
    string(APPEND LIB_POSTFIX "$<$<CONFIG:${config}>:${CMAKE_${config_upper}_POSTFIX}>")
  endif()
endforeach()

# For pkg-config, there simply isn't a strong way to support builds with
# shared + static output. We follow the model of shared taking priority. The
# pcre2-config script (deprecated) reports the same as pkg-config.
set(PCRE2_STATIC_CFLAG "")
if(NOT BUILD_SHARED_LIBS)
  set(PCRE2_STATIC_CFLAG "-DPCRE2_STATIC")
  set(LIB_POSTFIX "${STATIC_LIB_POSTFIX}${LIB_POSTFIX}")
endif()

set(PCRE2POSIX_CFLAG "")
if(BUILD_SHARED_LIBS)
  set(PCRE2POSIX_CFLAG "-DPCRE2POSIX_SHARED")
endif()

set(PTHREAD_CFLAGS "")
set(PTHREAD_LIBS "")
if(REQUIRE_PTHREAD)
  set(PTHREAD_CFLAGS "$<TARGET_PROPERTY:Threads::Threads,INTERFACE_COMPILE_OPTIONS>")
  set(PTHREAD_LIBS "$<TARGET_PROPERTY:Threads::Threads,INTERFACE_LINK_LIBRARIES>")
endif()

if(PCRE2_BUILD_PCRE2_8)
  configure_file(libpcre2-posix.pc.in libpcre2-posix.pc.generator @ONLY)
  file(
    GENERATE OUTPUT "${CONFIG_BINARY_DIR}/libpcre2-posix.pc"
    INPUT "${PROJECT_BINARY_DIR}/libpcre2-posix.pc.generator"
  )
  list(APPEND pkg_config_files "${CONFIG_BINARY_DIR}/libpcre2-posix.pc")
  configure_file(libpcre2-8.pc.in libpcre2-8.pc.generator @ONLY)
  file(GENERATE OUTPUT "${CONFIG_BINARY_DIR}/libpcre2-8.pc" INPUT "${PROJECT_BINARY_DIR}/libpcre2-8.pc.generator")
  list(APPEND pkg_config_files "${CONFIG_BINARY_DIR}/libpcre2-8.pc")
  set(enable_pcre2_8 "yes")
else()
  set(enable_pcre2_8 "no")
endif()

if(PCRE2_BUILD_PCRE2_16)
  configure_file(libpcre2-16.pc.in libpcre2-16.pc.generator @ONLY)
  file(GENERATE OUTPUT "${CONFIG_BINARY_DIR}/libpcre2-16.pc" INPUT "${PROJECT_BINARY_DIR}/libpcre2-16.pc.generator")
  list(APPEND pkg_config_files "${CONFIG_BINARY_DIR}/libpcre2-16.pc")
  set(enable_pcre2_16 "yes")
else()
  set(enable_pcre2_16 "no")
endif()

if(PCRE2_BUILD_PCRE2_32)
  configure_file(libpcre2-32.pc.in libpcre2-32.pc.generator @ONLY)
  file(GENERATE OUTPUT "${CONFIG_BINARY_DIR}/libpcre2-32.pc" INPUT "${PROJECT_BINARY_DIR}/libpcre2-32.pc.generator")
  list(APPEND pkg_config_files "${CONFIG_BINARY_DIR}/libpcre2-32.pc")
  set(enable_pcre2_32 "yes")
else()
  set(enable_pcre2_32 "no")
endif()

configure_file(pcre2-config.in pcre2-config.generator @ONLY NEWLINE_STYLE LF)
file(GENERATE OUTPUT "${CONFIG_BINARY_DIR}/pcre2-config" INPUT "${PROJECT_BINARY_DIR}/pcre2-config.generator")

# -----------------------------------------------------------------------------
# Executables
# -----------------------------------------------------------------------------

if(PCRE2_BUILD_PCRE2GREP)
  # pcre2grep executable

  add_executable(pcre2grep src/pcre2grep.c)
  list(APPEND PRIVATE_INSTALL_TARGETS pcre2grep)

  target_compile_definitions(pcre2grep PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=8)
  target_include_directories(pcre2grep PRIVATE ${ALL_INCLUDE_DIRECTORIES} ${PCRE2GREP_INCLUDE_DIRECTORIES})
  target_link_libraries(pcre2grep pcre2-posix ${PCRE2GREP_LIBS})
endif()

# -----------------------------------------------------------------------------
# Testing
# -----------------------------------------------------------------------------

if(PCRE2_BUILD_TESTS)
  enable_testing()

  # pcre2test executable

  set(PCRE2TEST_SOURCES src/pcre2test.c)

  add_executable(pcre2test ${PCRE2TEST_SOURCES})
  list(APPEND PRIVATE_INSTALL_TARGETS pcre2test)

  target_compile_definitions(pcre2test PRIVATE ${ALL_COMPILE_DEFINITIONS})
  target_include_directories(pcre2test PRIVATE ${ALL_INCLUDE_DIRECTORIES} ${PCRE2TEST_INCLUDE_DIRECTORIES})
  if(PCRE2_BUILD_PCRE2_8)
    list(APPEND PCRE2TEST_LIBS pcre2-posix pcre2-8)
  endif()
  if(PCRE2_BUILD_PCRE2_16)
    list(APPEND PCRE2TEST_LIBS pcre2-16)
  endif()
  if(PCRE2_BUILD_PCRE2_32)
    list(APPEND PCRE2TEST_LIBS pcre2-32)
  endif()
  target_link_libraries(pcre2test ${PCRE2TEST_LIBS})
  if(PCRE2_MSVC_ABI)
    # This is needed to avoid a stack overflow error in the standard tests.
    target_link_options(pcre2test PRIVATE LINKER:/STACK:2500000)
  endif()

  if(PCRE2_BUILD_PCRE2_8)
    # pcre2posix_test executable
    add_executable(pcre2posix_test src/pcre2posix_test.c)
    target_compile_definitions(pcre2posix_test PRIVATE ${ALL_COMPILE_DEFINITIONS})
    target_include_directories(pcre2posix_test PRIVATE ${ALL_INCLUDE_DIRECTORIES})
    target_link_libraries(pcre2posix_test pcre2-posix pcre2-8)
  endif()

  if(PCRE2_SUPPORT_JIT_DETECTED)
    # pcre2_jit_test executable
    add_executable(pcre2_jit_test src/pcre2_jit_test.c)
    target_compile_definitions(pcre2_jit_test PRIVATE ${ALL_COMPILE_DEFINITIONS})
    target_include_directories(pcre2_jit_test PRIVATE ${ALL_INCLUDE_DIRECTORIES})
    set(PCRE2_JIT_TEST_LIBS "")
    if(PCRE2_BUILD_PCRE2_8)
      list(APPEND PCRE2_JIT_TEST_LIBS pcre2-8)
    endif()
    if(PCRE2_BUILD_PCRE2_16)
      list(APPEND PCRE2_JIT_TEST_LIBS pcre2-16)
    endif()
    if(PCRE2_BUILD_PCRE2_32)
      list(APPEND PCRE2_JIT_TEST_LIBS pcre2-32)
    endif()
    target_link_libraries(pcre2_jit_test ${PCRE2_JIT_TEST_LIBS})
  endif()

  # ---------------------------------------------------------------------------
  # Register CTest targets for all the test scripts/executables
  # ---------------------------------------------------------------------------

  file(
    WRITE ${PROJECT_BINARY_DIR}/CTestCustom.cmake
    "# This is a generated file.
MESSAGE(\"When testing is complete, review test output in the
\\\"${PROJECT_BINARY_DIR}/Testing/Temporary\\\" folder.\")
MESSAGE(\" \")
"
  )

  find_package(Python3 3.7 COMPONENTS Interpreter)

  set(pcre2_test_sim_args "")
  if(CMAKE_CROSSCOMPILING AND CMAKE_CROSSCOMPILING_EMULATOR)
    list(JOIN CMAKE_CROSSCOMPILING_EMULATOR " " pcre2_test_sim)
    set(pcre2_test_sim_args --sim "${pcre2_test_sim}")
  endif()

  if(Python3_FOUND)
    # Invoke host Python by path so CTest does not apply the target emulator.
    add_test(
      NAME pcre2_test
      COMMAND
        "${Python3_EXECUTABLE}" "${PROJECT_SOURCE_DIR}/RunTest.py" --srcdir "${PROJECT_SOURCE_DIR}" --pcre2test
        "$<TARGET_FILE:pcre2test>" ${pcre2_test_sim_args}
      WORKING_DIRECTORY "${PROJECT_BINARY_DIR}"
    )
  elseif(UNIX)
    add_test(
      NAME pcre2_test
      COMMAND sh "${PROJECT_SOURCE_DIR}/RunTest" --srcdir "${PROJECT_SOURCE_DIR}" --pcre2test "$<TARGET_FILE:pcre2test>"
              ${pcre2_test_sim_args}
      WORKING_DIRECTORY "${PROJECT_BINARY_DIR}"
    )
  else()
    message(FATAL_ERROR "Neither Python nor shell support found for pcre2_test")
  endif()

  if(PCRE2_BUILD_PCRE2GREP)
    if(Python3_FOUND)
      add_test(
        NAME pcre2_grep_test
        COMMAND
          "${Python3_EXECUTABLE}" "${PROJECT_SOURCE_DIR}/RunGrepTest.py" --srcdir "${PROJECT_SOURCE_DIR}" --pcre2test
          "$<TARGET_FILE:pcre2test>" --pcre2grep "$<TARGET_FILE:pcre2grep>" ${pcre2_test_sim_args}
        WORKING_DIRECTORY "${PROJECT_BINARY_DIR}"
      )
    elseif(UNIX)
      add_test(
        NAME pcre2_grep_test
        COMMAND
          sh "${PROJECT_SOURCE_DIR}/RunGrepTest" --srcdir "${PROJECT_SOURCE_DIR}" --pcre2test "$<TARGET_FILE:pcre2test>"
          --pcre2grep "$<TARGET_FILE:pcre2grep>" ${pcre2_test_sim_args}
        WORKING_DIRECTORY "${PROJECT_BINARY_DIR}"
      )
    else()
      message(FATAL_ERROR "Neither Python nor shell support found for pcre2_grep_test")
    endif()

    if(PCRE2_EBCDIC)
      # The grep tests currently fail in EBCDIC mode because the test data
      # files are in ASCII. This could be fixed properly, but for now, we
      # have very few EBCDIC users and the pcre2grep utility is hardly even
      # part of the official project artifacts.
      set_property(TEST pcre2_grep_test PROPERTY WILL_FAIL TRUE)
    endif()
  endif()

  if(PCRE2_SUPPORT_JIT_DETECTED)
    add_test(pcre2_jit_test pcre2_jit_test)
  endif()

  if(PCRE2_BUILD_PCRE2_8)
    add_test(pcre2posix_test pcre2posix_test)
  endif()
endif()

# -----------------------------------------------------------------------------
# Fuzzer support
# -----------------------------------------------------------------------------

if(PCRE2_FUZZ_SUPPORT)
  if(PCRE2_BUILD_PCRE2_8)
    # Random naming mismatch: no "-8" suffix on the library.
    add_library(pcre2-fuzzsupport STATIC src/pcre2_fuzzsupport.c)
    target_compile_definitions(pcre2-fuzzsupport PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=8)
    target_include_directories(pcre2-fuzzsupport PRIVATE ${ALL_INCLUDE_DIRECTORIES})

    add_executable(pcre2fuzzcheck-8 src/pcre2_fuzzsupport.c)
    target_compile_definitions(pcre2fuzzcheck-8 PRIVATE ${ALL_COMPILE_DEFINITIONS} STANDALONE PCRE2_CODE_UNIT_WIDTH=8)
    target_include_directories(pcre2fuzzcheck-8 PRIVATE ${ALL_INCLUDE_DIRECTORIES})
    target_link_libraries(pcre2fuzzcheck-8 pcre2-8)
  endif()
  if(PCRE2_BUILD_PCRE2_16)
    add_library(pcre2-fuzzsupport-16 STATIC src/pcre2_fuzzsupport.c)
    target_compile_definitions(pcre2-fuzzsupport-16 PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=16)
    target_include_directories(pcre2-fuzzsupport-16 PRIVATE ${ALL_INCLUDE_DIRECTORIES})

    add_executable(pcre2fuzzcheck-16 src/pcre2_fuzzsupport.c)
    target_compile_definitions(pcre2fuzzcheck-16 PRIVATE ${ALL_COMPILE_DEFINITIONS} STANDALONE PCRE2_CODE_UNIT_WIDTH=16)
    target_include_directories(pcre2fuzzcheck-16 PRIVATE ${ALL_INCLUDE_DIRECTORIES})
    target_link_libraries(pcre2fuzzcheck-16 pcre2-16)
  endif()
  if(PCRE2_BUILD_PCRE2_32)
    add_library(pcre2-fuzzsupport-32 STATIC src/pcre2_fuzzsupport.c)
    target_compile_definitions(pcre2-fuzzsupport-32 PRIVATE ${ALL_COMPILE_DEFINITIONS} PCRE2_CODE_UNIT_WIDTH=32)
    target_include_directories(pcre2-fuzzsupport-32 PRIVATE ${ALL_INCLUDE_DIRECTORIES})

    add_executable(pcre2fuzzcheck-32 src/pcre2_fuzzsupport.c)
    target_compile_definitions(pcre2fuzzcheck-32 PRIVATE ${ALL_COMPILE_DEFINITIONS} STANDALONE PCRE2_CODE_UNIT_WIDTH=32)
    target_include_directories(pcre2fuzzcheck-32 PRIVATE ${ALL_INCLUDE_DIRECTORIES})
    target_link_libraries(pcre2fuzzcheck-32 pcre2-32)
  endif()
endif()

# -----------------------------------------------------------------------------
# Installation
# -----------------------------------------------------------------------------

install(
  TARGETS ${EXPORT_INSTALL_TARGETS}
  EXPORT pcre2-targets
  RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
  LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
  ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}
)
if(PRIVATE_INSTALL_TARGETS)
  install(TARGETS ${PRIVATE_INSTALL_TARGETS} RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
endif()
install(EXPORT pcre2-targets DESTINATION ${PCRE2_INSTALL_CMAKEDIR} NAMESPACE pcre2::)

# Beware of CMake's default install behaviour! It is brittle and uses timestamps
# to avoid overwriting files that have not changed. However... this is imprecise.
# Clearly they *should* be hashing the file contents and overwriting whenever the
# new file is different to the existing one.
#
# This can strike when installing the pkg-config files below.
#   * CMake generates BINARY_DIR/Debug/libpcre2-8.pc and .../RelWithDebInfo/...
#     with identical timestamps, as both are created at project-generation time.
#   * If you install the Debug build into a temp directory, and test it, then
#     install the RelWithDebInfo one over the top, then it will not update the
#     libpcre2-8.pc file, because the timestamps are identical. This doesn't
#     affect the binaries, because it's very much less likely the two builds will
#     have generated identical timestamps for those.
#
# Either:
#   1. Use "CMAKE_INSTALL_ALWAYS=ON ninja install"
#   2. Always install into a clean directory

install(FILES ${pkg_config_files} DESTINATION ${CMAKE_INSTALL_LIBDIR}/pkgconfig)
install(
  FILES ${CONFIG_BINARY_DIR}/pcre2-config
  DESTINATION ${CMAKE_INSTALL_BINDIR}
  # Set 0755 permissions
  PERMISSIONS OWNER_WRITE OWNER_READ OWNER_EXECUTE GROUP_READ GROUP_EXECUTE WORLD_READ WORLD_EXECUTE
)

install(FILES ${PCRE2_HEADERS} ${PCRE2POSIX_HEADERS} DESTINATION ${CMAKE_INSTALL_INCLUDEDIR})

# CMake config files. Unfortunately, CMake's version scheme doesn't handle SemVer
# (which allows -DEV, -RC1 suffixes), so we budge the version number in this case.
set(PCRE2_CONFIG_VERSION ${PCRE2_MAJOR}.${PCRE2_MINOR}.0)
if(NOT "${PCRE2_PRERELEASE}" STREQUAL "")
  math(EXPR PCRE2_CONFIG_MINOR "${PCRE2_MINOR} - 1")
  if(PCRE2_CONFIG_MINOR LESS 0)
    message(FATAL_ERROR "PCRE2_CONFIG_MINOR is less than 0, cannot compute version")
  else()
    set(PCRE2_CONFIG_VERSION ${PCRE2_MAJOR}.${PCRE2_CONFIG_MINOR}.99)
  endif()
endif()
set(PCRE2_CONFIG_IN ${PROJECT_SOURCE_DIR}/cmake/pcre2-config.cmake.in)
set(PCRE2_CONFIG_OUT ${PROJECT_BINARY_DIR}/cmake/pcre2-config.cmake)
configure_package_config_file(${PCRE2_CONFIG_IN} ${PCRE2_CONFIG_OUT} INSTALL_DESTINATION ${PCRE2_INSTALL_CMAKEDIR})
set(PCRE2_CONFIG_VERSION_OUT ${PROJECT_BINARY_DIR}/cmake/pcre2-config-version.cmake)
write_basic_package_version_file(
  ${PCRE2_CONFIG_VERSION_OUT}
  VERSION ${PCRE2_CONFIG_VERSION}
  COMPATIBILITY SameMajorVersion
)
install(FILES ${PCRE2_CONFIG_OUT} ${PCRE2_CONFIG_VERSION_OUT} DESTINATION ${PCRE2_INSTALL_CMAKEDIR})

file(GLOB html ${PROJECT_SOURCE_DIR}/doc/html/*.html ${PROJECT_SOURCE_DIR}/doc/html/*.txt)
file(
  GLOB txts
  ${PROJECT_SOURCE_DIR}/doc/*.txt
  AUTHORS.md
  ChangeLog
  LICENCE.md
  NEWS
  README.md
  SECURITY.md
  SUPPORT-LIFECYCLE.md
)
file(GLOB man1 ${PROJECT_SOURCE_DIR}/doc/man/*.1)
file(GLOB man3 ${PROJECT_SOURCE_DIR}/doc/man/*.3)

install(FILES ${man1} DESTINATION ${CMAKE_INSTALL_MANDIR}/man1)
install(FILES ${man3} DESTINATION ${CMAKE_INSTALL_MANDIR}/man3)
install(FILES ${txts} DESTINATION ${CMAKE_INSTALL_DATAROOTDIR}/doc/pcre2)
install(FILES ${html} DESTINATION ${CMAKE_INSTALL_DATAROOTDIR}/doc/pcre2/html)
install(FILES ${PROJECT_SOURCE_DIR}/doc/html/css/document.css
              ${PROJECT_SOURCE_DIR}/doc/html/css/standalone.css
        DESTINATION ${CMAKE_INSTALL_DATAROOTDIR}/doc/pcre2/html/css)
install(DIRECTORY ${PROJECT_SOURCE_DIR}/doc/html/images
        DESTINATION ${CMAKE_INSTALL_DATAROOTDIR}/doc/pcre2/html)

if(CMAKE_C_LINKER_SUPPORTS_PDB AND INSTALL_MSVC_PDB)
  install(FILES ${INSTALL_DLL_PDB_FILES} DESTINATION ${CMAKE_INSTALL_BINDIR} CONFIGURATIONS Debug RelWithDebInfo)
endif()

# -----------------------------------------------------------------------------
# Configuration summary
# -----------------------------------------------------------------------------

# Help, only for nice output
if(BUILD_STATIC_LIBS)
  set(BUILD_STATIC_LIBS ON)
else()
  set(BUILD_STATIC_LIBS OFF)
endif()

if(PCRE2_HEAP_MATCH_RECURSE)
  message(WARNING "HEAP_MATCH_RECURSE is obsolete and does nothing.")
endif()

if(PCRE2_SHOW_REPORT)
  message(STATUS "")
  message(STATUS "")
  message(STATUS "PCRE2 ${PACKAGE_VERSION} configuration summary:")
  message(STATUS "")
  message(STATUS "  Install prefix .................... : ${CMAKE_INSTALL_PREFIX}")
  message(STATUS "  C compiler ........................ : ${CMAKE_C_COMPILER}")

  set(CFSP "")
  if(CMAKE_C_FLAGS)
    set(CFSP " ")
  endif()
  if(PCRE2_MULTI_CONFIG)
    foreach(config IN LISTS CMAKE_CONFIGURATION_TYPES)
      string(TOUPPER "${config}" buildtype)
      string(LENGTH " (${config})" buildtypelen)
      math(EXPR dotslen "18 - ${buildtypelen}")
      string(REPEAT "." ${dotslen} dots)
      message(STATUS "  C compiler flags (${config}) ${dots} : ${CMAKE_C_FLAGS}${CFSP}${CMAKE_C_FLAGS_${buildtype}}")
    endforeach()
  else()
    string(TOUPPER "${CMAKE_BUILD_TYPE}" buildtype)
    if(buildtype STREQUAL "")
      set(CFBLD "")
    else()
      set(CFBLD "${CMAKE_C_FLAGS_${buildtype}}")
    endif()
    message(STATUS "  C compiler flags .................. : ${CMAKE_C_FLAGS}${CFSP}${CFBLD}")
  endif()

  message(STATUS "")
  if(PCRE2_MULTI_CONFIG)
    message(STATUS "  Build configurations .............. : ${CMAKE_CONFIGURATION_TYPES}")
  else()
    message(STATUS "  Build type ........................ : ${CMAKE_BUILD_TYPE}")
  endif()
  message(STATUS "  Build 8 bit pcre2 library ......... : ${PCRE2_BUILD_PCRE2_8}")
  message(STATUS "  Build 16 bit pcre2 library ........ : ${PCRE2_BUILD_PCRE2_16}")
  message(STATUS "  Build 32 bit pcre2 library ........ : ${PCRE2_BUILD_PCRE2_32}")
  message(STATUS "  Include debugging code ............ : ${PCRE2_DEBUG}")
  if(PCRE2_SUPPORT_JIT STREQUAL "AUTO")
    message(
      STATUS
      "  Enable JIT compiling support ...... : ${PCRE2_SUPPORT_JIT} (detected: ${PCRE2_SUPPORT_JIT_DETECTED})"
    )
  else()
    message(STATUS "  Enable JIT compiling support ...... : ${PCRE2_SUPPORT_JIT}")
  endif()
  message(STATUS "  Use SELinux allocator in JIT ...... : ${PCRE2_SUPPORT_JIT_SEALLOC}")
  message(STATUS "  Enable Unicode support ............ : ${PCRE2_SUPPORT_UNICODE}")
  message(STATUS "  Newline char/sequence ............. : ${PCRE2_NEWLINE}")
  message(STATUS "  \\R matches only ANYCRLF ........... : ${PCRE2_SUPPORT_BSR_ANYCRLF}")
  message(STATUS "  \\C is disabled .................... : ${PCRE2_NEVER_BACKSLASH_C}")

  if(NOT EBCDIC)
    set(EBCDIC_NL_CODE "n/a")
  elseif(EBCDIC_NL25)
    set(EBCDIC_NL_CODE "0x25")
  else()
    set(EBCDIC_NL_CODE "0x15")
  endif()
  message(STATUS "  EBCDIC coding ..................... : ${EBCDIC}")
  message(STATUS "  EBCDIC code for NL ................ : ${EBCDIC_NL_CODE}")
  message(STATUS "  EBCDIC coding ignoring compiler ... : ${PCRE2_EBCDIC_IGNORING_COMPILER}")
  message(STATUS "  Rebuild char tables ............... : ${REBUILD_CHARTABLES}")

  message(STATUS "  Internal link size ................ : ${PCRE2_LINK_SIZE}")
  message(STATUS "  Maximum variable lookbehind ....... : ${PCRE2_MAX_VARLOOKBEHIND}")
  message(STATUS "  Nested parentheses limit .......... : ${PCRE2_PARENS_NEST_LIMIT}")
  message(STATUS "  Heap limit ........................ : ${PCRE2_HEAP_LIMIT}")
  message(STATUS "  Match limit ....................... : ${PCRE2_MATCH_LIMIT}")
  message(STATUS "  Match depth limit ................. : ${PCRE2_MATCH_LIMIT_DEPTH}")
  message(STATUS "  Build shared libs ................. : ${BUILD_SHARED_LIBS}")
  if(NOT HAVE_VSCRIPT)
    message(STATUS "      with symbol versioning ........ : n/a")
  else()
    message(STATUS "      with symbol versioning ........ : ${PCRE2_SYMVERS}")
  endif()
  message(STATUS "  Build static libs ................. : ${BUILD_STATIC_LIBS}")
  message(STATUS "      with PIC enabled .............. : ${PCRE2_STATIC_PIC}")
  message(STATUS "  Build pcre2grep ................... : ${PCRE2_BUILD_PCRE2GREP}")
  message(STATUS "  Enable JIT in pcre2grep ........... : ${PCRE2GREP_SUPPORT_JIT}")
  message(STATUS "  Enable callouts in pcre2grep ...... : ${PCRE2GREP_SUPPORT_CALLOUT}")
  message(STATUS "  Enable callout fork in pcre2grep .. : ${PCRE2GREP_SUPPORT_CALLOUT_FORK}")
  message(STATUS "  Initial buffer size for pcre2grep . : ${PCRE2GREP_BUFSIZE}")
  message(STATUS "  Maximum buffer size for pcre2grep . : ${PCRE2GREP_MAX_BUFSIZE}")
  message(STATUS "  Build tests (implies pcre2test .... : ${PCRE2_BUILD_TESTS}")
  message(STATUS "               and pcre2grep)")
  if(ZLIB_FOUND)
    message(STATUS "  Link pcre2grep with libz .......... : ${PCRE2_SUPPORT_LIBZ}")
  else()
    message(STATUS "  Link pcre2grep with libz .......... : Library not found")
  endif()
  if(BZip2_FOUND)
    message(STATUS "  Link pcre2grep with libbz2 ........ : ${PCRE2_SUPPORT_LIBBZ2}")
  else()
    message(STATUS "  Link pcre2grep with libbz2 ........ : Library not found")
  endif()
  if(Editline_FOUND)
    message(STATUS "  Link pcre2test with libeditline ... : ${PCRE2_SUPPORT_LIBEDIT}")
  else()
    message(STATUS "  Link pcre2test with libeditline ... : Library not found")
  endif()
  if(Readline_FOUND)
    message(STATUS "  Link pcre2test with libreadline ... : ${PCRE2_SUPPORT_LIBREADLINE}")
  else()
    message(STATUS "  Link pcre2test with libreadline ... : Library not found")
  endif()
  message(STATUS "  Enable Valgrind support ........... : ${PCRE2_SUPPORT_VALGRIND}")
  message(STATUS "  Fuzzer support .................... : ${PCRE2_FUZZ_SUPPORT}")
  message(STATUS "  Differential fuzzer support ....... : ${PCRE2_DIFF_FUZZ_SUPPORT}")
  if(PCRE2_DISABLE_PERCENT_ZT)
    message(STATUS "  Use %zu and %td ................... : OFF")
  else()
    message(STATUS "  Use %zu and %td ................... : AUTO")
  endif()

  if(CMAKE_C_LINKER_SUPPORTS_PDB)
    message(STATUS "  Install linker .pdb files ......... : ${INSTALL_MSVC_PDB}")
  endif()

  message(STATUS "")
endif()
