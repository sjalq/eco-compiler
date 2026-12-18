// RUN: %ecoc %s -emit=llvm 2>&1 | %FileCheck %s --check-prefix=IR
// RUN: %ecoc %s -emit=jit 2>&1 | %FileCheck %s
//
// The entry test guards a single length load. A collection on the back
// edge feeds the relocated array into the next iteration (HEAP_030).
//
// The array argument is %0. A relocated value has a new SSA number,
// and a join of fast and slow paths is a pointer phi.
// IR-LABEL: define {{.*}} @sum(
// IR: icmp sgt i64
// IR: br i1
// IR-NOT: @eco_follow_forward(
// IR: getelementptr i8, ptr addrspace(1) %0, i64 8
// IR: load i32
// IR: phi i64
// IR: icmp slt i64
// IR: icmp ult i64
// IR: getelementptr i8, ptr addrspace(1) %0, i64 %
// IR: load i64
// IR: gc.statepoint{{.*}}@eco_minor_gc
// IR: ret i64
// IR-LABEL: define {{.*}} @backedge(
// IR: getelementptr i8, ptr addrspace(1) %0, i64 8
// IR: %{{[.][0-9]+}} = phi ptr addrspace(1) [ %0, {{%.*}} ], [ %{{[1-9][0-9]*}},
// IR: icmp slt i64
// IR: getelementptr i8, ptr addrspace(1) %{{[.][0-9]+}}, i64 %
// IR: gc.statepoint{{.*}}@eco_minor_gc
// IR: %{{[1-9][0-9]*}} = call {{.*}}@llvm.experimental.gc.relocate
// IR-LABEL: define {{.*}} @one_step(
//
// CHECK: [eco.dbg] 40
// CHECK: [eco.dbg] 0
// CHECK: [eco.dbg] 42
// CHECK: [eco.dbg] 2

module {
  llvm.func @eco_minor_gc()

  func.func @sum(%array: !eco.value, %end: i64) -> i64 {
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %miss = arith.constant -1 : i64
    %true = arith.constant true
    %false = arith.constant false
    %r:3 = scf.while (%i = %zero, %acc = %zero, %done = %false) : (i64, i64, i1) -> (i64, i64, i1) {
      %again = arith.xori %done, %true : i1
      scf.condition(%again) %i, %acc, %done : i64, i64, i1
    } do {
    ^bb0(%i: i64, %acc: i64, %done: i1):
      %lt = eco.int.lt %i, %end : i64
      %exit = arith.xori %lt, %true : i1
      %s:3 = scf.if %exit -> (i64, i64, i1) {
        llvm.call @eco_minor_gc() : () -> ()
        scf.yield %i, %acc, %true : i64, i64, i1
      } else {
        %len = eco.span.length array %array published : !eco.value -> i64
        %ok = arith.cmpi ult, %i, %len : i64
        %x = scf.if %ok -> (i64) {
          %cur = eco.span.cursor %array published : !eco.value -> !eco.span.cursor<array, int>
          %item = eco.span.load %array, %cur, %i published : !eco.span.cursor<array, int> -> i64
          scf.yield %item : i64
        } else {
          scf.yield %miss : i64
        }
        %next = eco.int.add %i, %one : i64
        %total = eco.int.add %acc, %x : i64
        scf.yield %next, %total, %false : i64, i64, i1
      }
      scf.yield %s#0, %s#1, %s#2 : i64, i64, i1
    }
    return %r#1 : i64
  }

  func.func @backedge(%array: !eco.value) -> i64 {
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %len = eco.span.length array %array published : !eco.value -> i64
    %r:2 = scf.while (%i = %zero, %acc = %zero) : (i64, i64) -> (i64, i64) {
      %more = eco.int.lt %i, %len : i64
      scf.condition(%more) %i, %acc : i64, i64
    } do {
    ^bb0(%i: i64, %acc: i64):
      %cur = eco.span.cursor %array published : !eco.value -> !eco.span.cursor<array, int>
      %x = eco.span.load %array, %cur, %i published : !eco.span.cursor<array, int> -> i64
      llvm.call @eco_minor_gc() : () -> ()
      %next = eco.int.add %i, %one : i64
      %total = eco.int.add %acc, %x : i64
      scf.yield %next, %total : i64, i64
    }
    return %r#1 : i64
  }

  // This loop finishes in either arm. It must not turn into a scan.
  func.func @one_step(%array: !eco.value, %end: i64) -> i64 {
    %zero = arith.constant 0 : i64
    %true = arith.constant true
    %false = arith.constant false
    %r:2 = scf.while (%i = %zero, %done = %false) : (i64, i1) -> (i64, i1) {
      %again = arith.xori %done, %true : i1
      scf.condition(%again) %i, %done : i64, i1
    } do {
    ^bb0(%i: i64, %done: i1):
      %lt = eco.int.lt %i, %end : i64
      %exit = arith.xori %lt, %true : i1
      %s:2 = scf.if %exit -> (i64, i1) {
        scf.yield %zero, %true : i64, i1
      } else {
        %len = eco.span.length array %array published : !eco.value -> i64
        %next = eco.int.add %i, %len : i64
        scf.yield %next, %true : i64, i1
      }
      scf.yield %s#0, %s#1 : i64, i1
    }
    return %r#0 : i64
  }

  func.func @main() -> i64 {
    %n = arith.constant 2 : i32
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %four = arith.constant 4 : i64
    %a = arith.constant 19 : i64
    %b = arith.constant 23 : i64
    %array, %c = eco.span.alloc %n : i32 -> !eco.value, !eco.span.cursor<array, int>
    eco.span.store %array, %c, %zero, %a : !eco.span.cursor<array, int>, i64
    eco.span.store %array, %c, %one, %b : !eco.span.cursor<array, int>, i64
    eco.span.finish %array, %c : !eco.value, !eco.span.cursor<array, int>
    %sum = func.call @sum(%array, %four) : (!eco.value, i64) -> i64
    eco.dbg %sum : i64
    %empty = func.call @sum(%array, %zero) : (!eco.value, i64) -> i64
    eco.dbg %empty : i64
    %all = func.call @backedge(%array) : (!eco.value) -> i64
    eco.dbg %all : i64
    %single = func.call @one_step(%array, %four) : (!eco.value, i64) -> i64
    eco.dbg %single : i64
    return %zero : i64
  }
}
