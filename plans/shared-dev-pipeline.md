---
status: partial
updated: 2026-12-03
remaining: "Capture baseline timing, implement measured changes and runtime completion, run bootstrap/E2E and comparative benchmarks."
---

# Shared dev pipeline and JIT runtime completion

## Baseline and scope

The reference is perf/fast-compile-v2 at 99ce98d1, built with the pinned Linux toolchain. Package 4 owns EcoPipeline, EcoBackend, EcoJitExec, eco_entry, eco_native_stub and dev/JIT-specific tests. CLI, native options schema, build registrations and EcoSplit remain with their exclusive owners.

The first experiment captures LoweringStats pass/phase timings with the object cache disabled for econaught, examples/system Hello and the frozen compiler MLIR at -O0. JIT timing uses the same LoweringStats instrumentation, including materialization and initialization before guest work. The actual EcoJIT implementation is in runtime/src/jit, not the codegen directory named in the package list; edits there require ownership clarification.

## Hypotheses to measure

1. The existing -O0 pipeline already omits compare/uncons/list optimizations and LLVM optimization. Skip no validation. Change pass ordering or omit another optimization only if measured wall time improves, preserving mandatory representation, capacity and GC checks.
2. Whole-module dead code can dominate -O0 work. Determine the phase cost before considering earlier reachability; current reachability requires LLVM dialect and its symbol graph cannot simply move across Eco lowering.
3. EcoSplit already starts independent per-partition workers at -O0. Its scheduling belongs to Package 2, so report any scheduling finding rather than editing it.
4. The JIT child must receive unchanged guest argv, report the runtime exit status and never intercept AOT argv. Materialize and parse stackmaps before globals can collect. Native Windows dispatch cannot depend on weak-symbol overriding.

## Invariants

Keep the shared runEcoBackend/buildEcoToLLVMPipeline paths and RS4GC-before-optimization ordering. Preserve REP_LLVM_001/002, CGEN_072/074 and mandatory verification. Helpers operate only on IR, never the Elm heap. Spawn the guest child, never fork; initialize exactly one allocator/mutator in it (HEAP_007, SYS_007/008). Diagnostics remain observational and outside deterministic artifact identity. Release -O2 behavior must not regress to obtain a dev compile-speed win.

## Gates and evidence

All heavy commands use locked-build.sh. Capture pass timings, wall/user/system/RSS, output size and produced-program runtime against the frozen reference. Use five comparative benchmark repetitions, with cache-disabled cold self lowering and independent program runtime. Run full E2E and eco bootstrap, observing Stage 4b/8c fixed points. Runtime fixes start with an explicit failing regression. CLI integration is tested only after the Package 3 seam is available; otherwise report that gate blocked, never assumed.

## Observed initial profile, 2026-12-03

Reference Eco backend at 99ce98d1, frozen .mlir inputs from the shared benchmark corpus, object cache disabled, -O0 --parallel-opt=dev. The machine is shared, so these single profiles are phase evidence, not comparative wins. Full logs, including per-pass timing and GNU time, are outside the checkout at ~/git/eco-compiler-speed-notes/logs/dev-pipeline-baseline-{app,hello,self}.log.

* Econaught: wall 1.33 s, MLIR 46.06 ms, backend 348.70 ms, link 899.99 ms; peak RSS 172292 KiB. Largest pass EcoToLLVM 25.19 ms, tail conversions 6.89 ms.
* Hello: wall 0.90 s, MLIR 10.73 ms, translation 4.63 ms, backend 34.29 ms, link 824.06 ms; largest pass EcoToLLVM 6.66 ms.
* Compiler self lowering: wall 41.70 s, user 226.49 s, sys 6.77 s, peak RSS 3658608 KiB; parse 1.54 s, MLIR 8.01 s, backend 22.54 s, link 9.43 s. Worker-summed emit 193.22 s, translate 55.12 s, RS4GC 48.39 s. Largest passes EcoToLLVM 4.40 s, tail conversions 1.28 s, control flow 609.26 ms, capacity plan 538.18 ms, reachability 368.16 ms.

No additional pass skip is justified: every currently omitted optimization is already absent at -O0, while the remaining cheap passes establish representation/control-flow/GC correctness. Moving reachability ahead of tail legality conversion would also need to preserve validation of unreachable malformed bodies, not silently delete errors. The small-program profile makes linking the dominant cost; this evidence was sent to its Package 3 owner.

## Integration seams implemented

The Package 3 schema-only commit is consumed unchanged. EcoBackendJob.options carries immutable typed split/cache policy; chooser thresholds and leaf-cap retention no longer depend on process-global semantic environment. Defaults remain 256 and stable /256 buckets. The current EcoSplit copies the complete base job into each worker; its new owner passes the policy to cache/partition chooser calls.

The JIT dispatcher parses MLIR, numeric opt level and private status path only when its linked runner capability is present; AOT guest argv remains untouched. A plain argv view is available through eco_runtime_get_guest_args. The kernel System.args consumer lies outside the assigned file ownership and is required before CLI guest args can be claimed working end to end. The private ready marker distinguishes launch/compile failure from every valid guest status. Stackmaps are parsed before initializer execution, initialization errors return to the caller, and the runtime exit word is not replaced by main's Elm result. ECO_REPORT_LOWERING enables observational per-pass/phase stats only.

## Initial verification

Stage 4b passed on the first clean bootstrap. Stage 5 trapped inside V8 under the harness Node v26.14.0, so the build directory was reconfigured to /usr/bin/node v26.12.1 with no source change; full eco retry is active. Focused EcoJitRunnerStatic C++ build passed. Seven source guards and actual extracted C++ dispatch tests passed, including non-JIT AOT isolation, empty/space/Unicode arguments, bad option errors and guest status 37. These checks do not replace real JIT/bootstrap/E2E gates.

The self-lowering timeline shows all 16 translation workers start within 10 ms. Translation durations span 2.816 to 4.492 s (median 3.444 s), RS4GC 2.409 to 4.723 s (median 2.955 s), emit 10.592 to 13.162 s (median 12.351 s). This is not evidence of a large straggler or a dispatch bottleneck. EcoSplit already parallelizes -O0 and is owned by Package 2; no scheduling change is retained without paired wall-time evidence.

## JIT phase profile and diagnostic binary provenance

A temporary diagnostic runner relinks the frozen reference Stage9 object with this branch's rebuilt runtime/backend libraries. It is not substituted for production eco and does not count as bootstrap. The exact link argv and input/binary SHA-256s are in notes/logs/dev-pipeline-jit-{link-command.txt,provenance.json}; the runner is /tmp/dev-pipeline-eco. No source input or library output is replaced.

Hello JIT wall 0.18175 s, MLIR passes 15.99 ms, LLVM translation/shared backend 21.52 ms (RS4GC 9.42 ms), object codegen/materialization 44.08 ms, allocator/global startup 2.97 ms and guest 1.39 ms. Econaught startup wall 1.32989 s, parse 30 ms, MLIR 89 ms, translation/shared backend 386 ms (RS4GC 188 ms), codegen/materialization 725 ms, globals 2 ms. Econaught exits via the public process-exit kernel so the report destructor cannot print; timeline boundaries still record startup before guest entry. This app run checks startup only with stdin closed and isolated credential-free HOME, not the extraction workload or guest argv consumer.

The direct exit-status regression first failed with missing eco_set_exit_code. The runner now registers the two runtime exit helpers on its own engine; no unrelated shared runtime-symbol source is modified. This is correctness work, not a measured pipeline speed change. The updated regression also distinguishes a valid guest status 255 with ready marker from compiler failure 255 without marker.

## Authorized argument consumer and measured rejected experiment

The coordinator explicitly granted the System.cpp consumer. It copies the installed plain guest argv before the OS fallback and preserves absence for embedding hosts, using a Windows alternate-name fallback and optional weak declaration elsewhere. The kernel-license audit and --update both pass with no changed pins: no licensed row pins System.cpp. The new native consumer regression covers empty strings, spaces, Unicode, private-looking arguments and return to the original OS fallback. Node workaround is recorded in the external env.txt section 4.

The O0 FastISel-only JIT experiment completed five interleaved baseline/candidate runs for each program. CPU policy was unchanged. Hello wall min/median was 0.1667/0.1976 s before, 0.1587/0.2458 s candidate; app startup 0.9024/1.1922 s before, 0.9905/1.2804 s candidate. App materialization median rose from 545 to 738 ms. Rejected and reverted: no measured win. Raw results and binary provenance are in notes/logs/dev-pipeline-jit-fastisel-paired.json. All 20 samples completed, although the wrapper's subsequent post-processing expected a different JSON filename and exited nonzero; no missing sample is inferred as a result.

A real temporary-runner guest regression passed for status 37, status 255 plus ready marker, and missing MLIR without marker (notes/logs/dev-pipeline-jit-fixed-guest-contract.log). The clean production bootstrap retry passed Stage 8c at line 1029 of dev-pipeline-nodefix-boot.log and finished exit 0. Full E2E plus a fresh production eco build are now running through one consolidated gated job; results are not yet claimed.

## Final gate attempt and environment recovery

The first final full gate failed before its native suites, while compiling examples: a benchmark could not read ~/.eco/0.2.0/packages/eco/system/1.0.0/typed-artifacts.dat. The file existed again by inspection. Shared-cache interference is a hypothesis, not established attribution. Keep the failed full log (notes/logs/dev-pipeline-full-output.log, around line 840); no failing test is removed. The next attempt uses an isolated ECO_HOME seeded from the frozen baseline package cache, so unrelated work cannot replace its artifacts. No shared package data is deleted.
