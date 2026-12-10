#!/usr/bin/env python3

# Run in the PCRE2 source directory. Build and test a representative set of
# configurations from clean worktrees at HEAD, including out-of-tree builds.
#
# -noasan         skip the tests that use -fsanitize=address
# -nousan         skip the tests that use -fsanitize=undefined
# -nodebug        skip the test that uses --enable-debug
# -nojit          skip all JIT tests
# -nojitmain      skip non-Valgrind JIT tests
# -nojitvalgrind  skip JIT tests with Valgrind
# -nomain         skip all the main (non-JIT) set of tests
# -nomainvalgrind skip the main (non-JIT) Valgrind tests
# -notmp          skip the tests in a temporary directory
# -notmpjit       skip the JIT test in a temporary directory
# -noebcdic       skip the EBCDIC tests
# -noebcdicjit    skip the EBCDIC JIT test
# -novalgrind     skip all the Valgrind tests
#
# Use +group to select only specific groups. -dummy prints the configurations
# without building or testing. -v runs pcre2test -C for each configuration.

import argparse
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
import json
import os
from pathlib import Path
from queue import Queue
import shutil
import signal
import subprocess
import sys
import tempfile
from threading import Lock, local
from time import monotonic


GCC_WARNINGS = (
    "-Wall -Wextra -Wno-overlength-strings -Wpointer-arith -Wwrite-strings "
    "-Wundef -Wshadow -Wmissing-field-initializers -Wunused-parameter -Wformat "
    "-Wbad-function-cast -Wmissing-declarations -Wnested-externs -pedantic "
    "-Wuninitialized -Wmaybe-uninitialized -Wmissing-prototypes "
    "-Wstrict-prototypes -Warray-bounds -Wformat-overflow=2 -Wformat-truncation=1"
)

# Weights are single-CPU GCC/Valgrind wall times rounded to 10 seconds, including
# worktree setup and cleanup. They are only used to prioritize queued work.
MAIN_CONFIGS = (
    ("", 10),
    ("--disable-static", 10),
    ("--disable-shared", 10),
    ("--disable-unicode --disable-shared --enable-never-backslash-C", 10),
    ("--with-link-size=3 --disable-shared --disable-pcre2grep-callout", 10),
    ("--disable-unicode --enable-rebuild-chartables --disable-shared", 10),
    ("--disable-unicode --enable-newline-is-any --disable-shared", 10),
    ("--disable-unicode --enable-newline-is-cr --disable-shared", 10),
    ("--disable-unicode --enable-newline-is-crlf --disable-shared", 10),
    ("--disable-unicode --enable-newline-is-anycrlf --enable-bsr-anycrlf --disable-shared", 10),
    ("--enable-newline-is-any --disable-static", 10),
    ("--disable-unicode --enable-pcre2-16 --enable-debug", 20),
    ("--enable-pcre2-16 --disable-shared", 10),
    ("--disable-unicode --enable-pcre2-32", 20),
    ("--enable-pcre2-32 --disable-shared", 10),
    ("--disable-unicode --enable-pcre2-32 --enable-pcre2-16 --disable-shared", 10),
    ("--disable-unicode --enable-pcre2-32 --enable-pcre2-16 --disable-pcre2-8 --disable-shared", 10),
)

JIT_CONFIGS = (
    ("--disable-unicode --enable-jit --disable-shared", 20),
    ("--enable-jit --disable-shared", 20),
    ("--enable-jit --with-link-size=3 --disable-shared", 20),
    ("--enable-jit --enable-pcre2-16 --disable-shared", 30),
    ("--disable-unicode --enable-jit --enable-pcre2-16 --disable-pcre2-8 --disable-shared", 10),
    ("--enable-jit --enable-pcre2-16 --disable-pcre2-8 --disable-shared", 20),
    ("--enable-jit --enable-pcre2-16 --with-link-size=3 --disable-shared", 30),
    ("--enable-jit --enable-pcre2-16 --with-link-size=4 --disable-shared", 30),
    ("--enable-jit --enable-pcre2-32 --disable-shared", 30),
    ("--disable-unicode --enable-jit --enable-pcre2-32 --disable-pcre2-8 --disable-shared", 10),
    ("--enable-jit --enable-pcre2-32 --disable-pcre2-8 --disable-shared", 20),
    ("--enable-jit --enable-pcre2-32 --with-link-size=4 --disable-shared", 30),
    ("--enable-jit --enable-pcre2-32 --enable-pcre2-16 --disable-pcre2-8 "
     "--enable-newline-is-anycrlf --enable-bsr-anycrlf --disable-shared", 30),
)

EBCDIC_CONFIGS = (
    ("--disable-unicode --enable-ebcdic --enable-ebcdic-ignoring-compiler --disable-shared", 10),
    ("--disable-unicode --enable-ebcdic --enable-ebcdic-ignoring-compiler --enable-ebcdic-nl25", 10),
)
EBCDIC_JIT = "--disable-unicode --enable-jit --enable-ebcdic --enable-ebcdic-ignoring-compiler"

VALGRIND_MAIN = (
    ("--disable-shared", 170),
    ("--with-link-size=3 --enable-pcre2-16 --enable-pcre2-32 --disable-shared", 210),
)
VALGRIND_JIT = (
    ("--enable-jit --disable-shared", 750),
    ("--enable-jit --enable-pcre2-16 --enable-pcre2-32", 530),
)

PLUS = {
    **{g: (g,) for g in ("asan", "usan", "debug", "jitvalgrind", "mainvalgrind",
                         "tmp", "tmpjit", "ebcdic", "ebcdicjit")},
    "jit": ("jit", "jitvalgrind", "tmpjit", "ebcdicjit"),
    "jitmain": ("jit",),
    "main": ("main", "mainvalgrind"),
    "valgrind": ("valgrind", "jitvalgrind", "mainvalgrind"),
}
MINUS = dict(PLUS, tmp=("tmp", "tmpjit"), ebcdic=("ebcdic", "ebcdicjit"), valgrind=("valgrind",))
INTERRUPT_SIGNALS = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)


class TestFailed(Exception):
    pass


@dataclass(frozen=True)
class Configuration:
    options: str
    flags: str
    estimated_seconds: int
    out_of_tree: bool = False
    ebcdic: bool = False
    valgrind: bool = False
    malloc: bool = False
    jit_valgrind: bool = False


class Commands:
    def __init__(self):
        self.lock = Lock()
        self.active = set()
        self.cancelled = False

    def cancel(self):
        with self.lock:
            self.cancelled = True
            for process in self.active:
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass

    def run(self, argv, *, cwd, env=None, stdout=None, stderr=None, input=None,
            protect=False, cleanup=False):
        with self.lock:
            if self.cancelled and not cleanup:
                raise TestFailed
            process = subprocess.Popen(
                argv, cwd=cwd, env=env, stdout=stdout, stderr=stderr,
                stdin=subprocess.PIPE if input is not None else subprocess.DEVNULL,
                start_new_session=True,
            )
            # Finish Git registration/removal before the task attempts cleanup.
            if not protect:
                self.active.add(process)
        try:
            out, err = process.communicate(input)
        except KeyboardInterrupt:
            self.cancel()
            process.wait()
            raise
        finally:
            with self.lock:
                self.active.discard(process)
        return subprocess.CompletedProcess(argv, process.returncode, out, err)


def say(message):
    print(message, flush=True)


def heading(message):
    say(f"---------- {message} ----------")


def parse_options(args):
    groups = {g for subset in PLUS.values() for g in subset}
    dummy = verbose = seen_plus = False
    for arg in args:
        if arg == "-dummy":
            dummy = True
        elif arg == "-v":
            verbose = True
        elif arg.startswith("+") and arg[1:] in PLUS:
            if not seen_plus:
                groups.clear()
                seen_plus = True
            groups.update(PLUS[arg[1:]])
        elif arg.startswith("-no") and arg[3:] in MINUS:
            groups.difference_update(MINUS[arg[3:]])
        else:
            say(f"Unknown option '{arg}'")
            raise TestFailed
    if not groups.intersection(("jitvalgrind", "mainvalgrind")):
        groups.discard("valgrind")
    return groups, dummy, verbose


def build_and_test(config, work, env, cc, verbose, jobs, run, emit):
    srcdir = env["srcdir"]
    stderr_path = work / "teststderrM"
    stdout_path = work / "teststdoutM"
    valgrind_cmd = ["valgrind"] if config.valgrind else []
    with_valgrind = "with valgrind" if config.valgrind else ""
    with_malloc = "with -malloc" if config.malloc else ""

    def say(message):
        emit(os.fsencode(message + "\n"))

    def show_log(path):
        emit(path.read_bytes())

    def invoke(cmd, **kwargs):
        if "stderr" not in kwargs:
            discard_stdout = kwargs.get("stdout") == subprocess.DEVNULL
            result = run(cmd, cwd=work, env=env,
                         stdout=subprocess.DEVNULL if discard_stdout else subprocess.PIPE,
                         stderr=subprocess.PIPE if discard_stdout else subprocess.STDOUT)
            emit(result.stderr if discard_stdout else result.stdout)
            return result.returncode
        return run(cmd, cwd=work, env=env, **kwargs).returncode

    def test(cmd):
        with stdout_path.open("wb") as out, stderr_path.open("wb") as err:
            return invoke(cmd, stdout=out, stderr=err)

    def test_failed(*logs):
        say(" ")
        say("**** Test failed ****")
        for log in logs:
            show_log(log)
        raise TestFailed

    with stderr_path.open("wb") as err:
        status = run([f"{srcdir}/configure", *config.options.split()], cwd=work,
                     env=dict(env, CC=cc, CFLAGS=config.flags), stdout=subprocess.DEVNULL,
                     stderr=err).returncode
    if status:
        say(" ")
        say("******** Error while configuring ********")
        show_log(stderr_path)
        raise TestFailed

    say("Making")
    with stderr_path.open("wb") as err:
        status = invoke(["make", f"-j{jobs}"], stdout=subprocess.DEVNULL, stderr=err)
    # Ignore the legacy GNU ar diagnostic, but report any other build output.
    ignored = b"ar: `u' modifier ignored since `D' is the default"
    if shutil.which("sed", path=env.get("PATH")):
        filtered = work / "teststderrMM"
        with stderr_path.open("rb") as err, filtered.open("wb") as out:
            out.writelines(line for line in err if ignored not in line)
        filtered.replace(stderr_path)
    if status or stderr_path.stat().st_size:
        say(" ")
        say("******** Errors or warnings while making ********")
        say(" ")
        show_log(stderr_path)
        raise TestFailed

    if verbose:
        invoke(["./pcre2test", "-C"])
    # pcre2test -C <feature> returns the feature value, not a success code.
    jit = invoke(["./pcre2test", "-C", "jit"], stdout=subprocess.DEVNULL)
    pcre2_8 = invoke(["./pcre2test", "-C", "pcre2-8"], stdout=subprocess.DEVNULL)

    say(f"Running PCRE2 library tests {with_valgrind} {with_malloc}")
    status = test([f"{srcdir}/RunTest", *valgrind_cmd, *(["-malloc"] if config.malloc else [])])
    if status or stderr_path.stat().st_size:
        test_failed(stderr_path if stderr_path.stat().st_size else stdout_path)

    if not pcre2_8:
        say("Skipping pcre2grep and pcre2posix tests: 8-bit library not compiled")
    elif config.ebcdic:
        say("Skipping pcre2grep and pcre2posix tests: tests not supported on EBCDIC")
    else:
        say(f"Running pcre2grep tests {with_valgrind}")
        if test([f"{srcdir}/RunGrepTest", *valgrind_cmd]) or stderr_path.stat().st_size:
            test_failed(stderr_path, stdout_path)
        say(f"Running pcre2posix test {with_valgrind}")
        if test([*valgrind_cmd, "./pcre2posix_test"]):
            test_failed()

    if not jit:
        say("Skipping JIT regression tests: JIT is not enabled")
    elif config.ebcdic:
        say("Skipping JIT regression tests: tests not supported on EBCDIC")
    else:
        say(f"Running JIT regression tests {with_valgrind}")
        jit_cmd = ["valgrind", "--tool=memcheck", "-q", "--smc-check=all-non-file",
                   f"--suppressions={srcdir}/testdata/valgrind-jit.supp"] if config.jit_valgrind else []
        if test([*jit_cmd, "./pcre2_jit_test"]):
            test_failed(stderr_path, stdout_path)


def plan_configurations(groups, gcc, base_flags):
    plan = []
    messages = []

    def config(options, flags, estimated_seconds, **tests):
        plan.append((tuple(messages), Configuration(options, flags, estimated_seconds, **tests)))
        messages.clear()

    def heading(message):
        messages.append(f"---------- {message} ----------")

    def set_flags(flags):
        messages.append(f"CFLAGS={flags}")
        return flags

    enable_jit = "--enable-jit" if "jit" in groups else ""
    maximal = f"--disable-shared {enable_jit} --enable-pcre2-16 --enable-pcre2-32"
    if gcc and "main" in groups:
        # Optimisation and the sanitizers exercise additional compiler diagnostics.
        heading("Maximally configured test with -O2")
        config(maximal, set_flags(f"-O2 {base_flags}"), 50)
        sanitizer_flags = f"-O0 {base_flags} -no-pie -fno-PIE"
        if "asan" in groups:
            heading("Maximally configured test with -fsanitize=address")
            flags = set_flags(f"{sanitizer_flags} -fsanitize=address")
            for link_size in (2, 4):
                config(f"{maximal} --with-link-size={link_size}", flags, 60)
        if "usan" in groups:
            sanitizer = "-fsanitize=undefined -fno-sanitize=alignment -std=gnu99"
            messages.append(f"------- Maximally configured test with {sanitizer} -------")
            flags = set_flags(f"{sanitizer_flags} {sanitizer}")
            for link_size, seconds in ((2, 50), (4, 60)):
                config(f"{maximal} --with-link-size={link_size}", flags, seconds)

    heading("CFLAGS for the remaining tests")
    flags = set_flags(f"-O0 {base_flags}")
    if "main" in groups:
        if "debug" in groups:
            heading("Maximally configured test with --enable-debug")
            config(f"{maximal} --enable-debug", flags, 40)
        heading("Non-JIT tests in the current directory")
        for options, seconds in MAIN_CONFIGS:
            config(options, flags, seconds)
    if "jit" in groups:
        heading("JIT tests in the current directory")
        for options, seconds in JIT_CONFIGS:
            config(options, flags, seconds)
    if groups.intersection(("ebcdic", "ebcdicjit")):
        heading("EBCDIC tests in the current directory")
        if "ebcdic" in groups:
            for options, seconds in EBCDIC_CONFIGS:
                config(options, flags, seconds, ebcdic=True)
        if "ebcdicjit" in groups:
            config(EBCDIC_JIT, flags, 10, ebcdic=True)
    if "valgrind" in groups:
        heading("Tests in the current directory using valgrind")
        for group, configs in (("mainvalgrind", VALGRIND_MAIN), ("jitvalgrind", VALGRIND_JIT)):
            if group in groups:
                for index, (options, seconds) in enumerate(configs):
                    config(f"--enable-valgrind {options}", flags, seconds, valgrind=True,
                           malloc=index == 0, jit_valgrind=group == "jitvalgrind")

    if "tmp" in groups:
        heading("Tests in an out-of-tree build directory")
        config("--disable-shared", flags, 10, out_of_tree=True)
    if "tmpjit" in groups:
        heading("JIT tests in an out-of-tree build directory")
        config("--enable-jit --disable-shared", flags, 20, out_of_tree=True)
    return plan


def checked(run, argv, cwd, emit, **kwargs):
    result = run(argv, cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **kwargs)
    if result.returncode:
        emit(os.fsencode(f"** {' '.join(argv)} failed (status {result.returncode})\n"))
        emit(result.stdout)
        raise TestFailed
    return result.stdout


def run_configuration(config, repo, revision, directory, env, cc, verbose, jobs, run, emit):
    with tempfile.TemporaryDirectory(prefix="config-", dir=directory) as tmp:
        source = Path(tmp) / "source"
        git = ["git", "worktree"]
        added = False
        try:
            checked(run, [*git, "add", "--quiet", "--detach", str(source), revision],
                    repo, emit, protect=True)
            added = True
            sljit = repo / "deps/sljit"
            if (sljit / ".git").exists():
                # The caller already has the submodule locally; do not clone it
                # from the network once per configuration.
                submodule = ["git", "-c", "protocol.file.allow=always",
                             "-c", f"submodule.deps/sljit.url={sljit}"]
            else:
                submodule = ["git"]
            checked(run, [*submodule, "submodule", "update", "--init", "--checkout", "--", "deps/sljit"],
                    source, emit)
            checked(run, ["./autogen.sh"], source, emit)
            work = source
            if config.out_of_tree:
                work = Path(tmp) / "build"
                work.mkdir()
            task_env = dict(env, srcdir=str(source) if config.out_of_tree else ".", PWD=str(work))
            if "CFLAGS" in task_env:
                task_env["CFLAGS"] = config.flags
            build_and_test(config, work, task_env, cc, verbose, jobs, run, emit)
        finally:
            if added:
                try:
                    checked(run, [*git, "remove", "--force", str(source)], repo,
                            sys.stderr.buffer.write, protect=True, cleanup=True)
                finally:
                    sys.stderr.buffer.flush()


def progress(index, total, config, messages):
    for message in messages:
        say(message)
    if config.options:
        say(f"[{index}/{total}] Configuring with:")
        say(f"  {config.options}")
    else:
        say(f"[{index}/{total}] Configuring with: default settings")


def run_suite(groups, dummy, verbose, jobs, build_jobs, commands, *, fifo=False, timings=False):
    repo = Path.cwd()
    env = os.environ.copy()
    cc = env.get("CC") or "cc"
    if "CC" in env:
        env["CC"] = cc
    if "CFLAGS" in env:
        env["CFLAGS"] = "-g"
    probe = commands.run([*cc.split(), "-E", "-"], cwd=repo, env=env, stdout=subprocess.PIPE,
                         input=b"#if defined(__GNUC__) && !defined(__clang__)\nGCC=yes\n#endif\n")
    gcc = probe.returncode == 0 and b"GCC=yes" in probe.stdout
    if gcc:
        say(f"Treating {cc} as GCC")
    plan = plan_configurations(groups, gcc, f"-g {GCC_WARNINGS}" if gcc else "-g")
    if not plan:
        say("** No tests selected")
        raise TestFailed
    if dummy:
        for index, (messages, config) in enumerate(plan, 1):
            progress(index, len(plan), config, messages)
    else:
        root = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], cwd=repo, text=True)
        if Path(root.rstrip("\n")).resolve() != repo or not (repo / "autogen.sh").is_file():
            say("** Run from the root of a PCRE2 Git checkout")
            raise TestFailed
        revision = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=repo, text=True).strip()
        stdout_lock = Lock()
        worker = local()
        worker_ids = iter(range(1, jobs + 1))

        def initialize_worker():
            with stdout_lock:
                worker.number = next(worker_ids)

        def run_task(index, config, output):
            started = monotonic()
            passed = False
            try:
                run_configuration(config, repo, revision, directory, env, cc, verbose,
                                  build_jobs, commands.run, output.put)
                passed = True
            finally:
                stopped = monotonic()
                if timings:
                    record = dict(job=index + 1, worker=worker.number, start=started - epoch,
                                  stop=stopped - epoch, passed=passed, options=config.options)
                    with stdout_lock:
                        say("MANYCONFIG_TIMING " + json.dumps(record))

        with tempfile.TemporaryDirectory(prefix="pcre2-manyconfig-") as directory:
            epoch = monotonic()
            if timings:
                say("MANYCONFIG_RUN " + json.dumps(dict(
                    schedule="fifo" if fifo or jobs == 1 else "longest-first",
                    workers=jobs, build_jobs=build_jobs, configurations=len(plan),
                    cpus=len(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else os.cpu_count(),
                    revision=revision)))
            with ThreadPoolExecutor(max_workers=jobs, initializer=initialize_worker) as pool:
                scheduled = range(len(plan))
                if jobs > 1 and not fifo:
                    scheduled = sorted(scheduled, key=lambda i: -plan[i][1].estimated_seconds)
                tasks = {}
                try:
                    for index in scheduled:
                        _, config = plan[index]
                        output = Queue()
                        future = pool.submit(run_task, index, config, output)
                        future.add_done_callback(lambda _, queue=output: queue.put(None))
                        tasks[index] = (future, output)
                    for index, (messages, config) in enumerate(plan):
                        future, output = tasks[index]
                        with stdout_lock:
                            progress(index + 1, len(plan), config, messages)
                        for chunk in iter(output.get, None):
                            with stdout_lock:
                                sys.stdout.buffer.write(chunk)
                                sys.stdout.buffer.flush()
                        future.result()
                except BaseException:
                    for signum in INTERRUPT_SIGNALS:
                        signal.signal(signum, signal.SIG_IGN)
                    commands.cancel()
                    for future, _ in tasks.values():
                        future.cancel()
                    raise
    heading("All done")


def positive_int(value):
    try:
        count = int(value)
    except ValueError:
        count = 0
    if count < 1:
        raise argparse.ArgumentTypeError("must be a positive integer")
    return count


def interrupted(signum, frame):
    raise KeyboardInterrupt


def main():
    parser = argparse.ArgumentParser(description="Build and test configurations from clean worktrees at HEAD.",
                                     allow_abbrev=False)
    parser.add_argument("-j", "--jobs", type=positive_int, default=1,
                        help="number of configurations to run concurrently (default: 1)")
    parser.add_argument("--build-jobs", type=positive_int,
                        help="make jobs per configuration (default: CPUs divided by --jobs, at least 1)")
    parser.add_argument("--fifo", action="store_true", help="queue configurations in their original order")
    parser.add_argument("--timings", action="store_true",
                        help="print per-worker configuration timings as JSON records on stdout")
    parser.epilog = "Use +group or -nogroup to select configurations, -dummy to list them, or -v for details."
    args, selectors = parser.parse_known_args()
    cpus = len(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else os.cpu_count() or 1
    build_jobs = args.build_jobs or max(1, cpus // args.jobs)
    for signum in INTERRUPT_SIGNALS[1:]:
        signal.signal(signum, interrupted)
    commands = Commands()
    try:
        run_suite(*parse_options(selectors), args.jobs, build_jobs, commands,
                  fifo=args.fifo, timings=args.timings)
    except KeyboardInterrupt:
        print("RunManyConfigTest.py: interrupted", file=sys.stderr)
        return 130
    except TestFailed:
        return 1
    except (OSError, subprocess.CalledProcessError) as error:
        print(f"RunManyConfigTest.py: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
