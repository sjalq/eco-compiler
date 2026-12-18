// RUN: %ecoc %s -emit=llvm 2>&1 | %FileCheck %s --check-prefix=IR
// RUN: %ecoc %s -emit=jit 2>&1 | %FileCheck %s
//
// The length and guarded load use the same managed pointer. After a GC
// the load must instead use the relocated pointer (HEAP_030).

// The array argument is %0. A relocated value has a new SSA number,
// and a join of fast and slow paths is a pointer phi.
// IR-LABEL: define {{.*}} @checked(
// IR-NOT: @eco_follow_forward(
// IR: getelementptr i8, ptr addrspace(1) %0, i64 8
// IR: br i1
// IR: getelementptr i8, ptr addrspace(1) %0, i64 %
// IR: ret i64
// IR-LABEL: define {{.*}} @checked_gc(
// IR: getelementptr i8, ptr addrspace(1) {{%.*}}, i64 8
// IR: gc.statepoint{{.*}}@eco_minor_gc
// IR: %{{[1-9][0-9]*}} = call {{.*}}@llvm.experimental.gc.relocate
// IR: getelementptr i8, ptr addrspace(1) %{{[1-9][0-9]*}}, i64 %
// IR: ret i64
// IR-LABEL: define {{.*}} @main(

// CHECK: [eco.dbg] 42
// CHECK: [eco.dbg] -1
// CHECK: [eco.dbg] -1
// CHECK: [eco.dbg] 42

module {
  llvm.func @eco_minor_gc()

  func.func @checked(%arr: !eco.value, %i: i64) -> i64 {
    %n = eco.span.length array %arr published : !eco.value -> i64
    %ok = arith.cmpi ult, %i, %n : i64
    %result = scf.if %ok -> (i64) {
      %cur = eco.span.cursor %arr published : !eco.value -> !eco.span.cursor<array, int>
      %x = eco.span.load %arr, %cur, %i published : !eco.span.cursor<array, int> -> i64
      scf.yield %x : i64
    } else {
      %miss = arith.constant -1 : i64
      scf.yield %miss : i64
    }
    return %result : i64
  }

  func.func @checked_gc(%arr: !eco.value, %i: i64) -> i64 {
    %n = eco.span.length array %arr published : !eco.value -> i64
    %ok = arith.cmpi ult, %i, %n : i64
    %result = scf.if %ok -> (i64) {
      llvm.call @eco_minor_gc() : () -> ()
      %cur = eco.span.cursor %arr published : !eco.value -> !eco.span.cursor<array, int>
      %x = eco.span.load %arr, %cur, %i published : !eco.span.cursor<array, int> -> i64
      scf.yield %x : i64
    } else {
      %miss = arith.constant -1 : i64
      scf.yield %miss : i64
    }
    return %result : i64
  }

  func.func @main() -> i64 {
    %n = arith.constant 1 : i32
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %negative = arith.constant -1 : i64
    %value = arith.constant 42 : i64
    %a, %c = eco.span.alloc %n : i32 -> !eco.value, !eco.span.cursor<array, int>
    eco.span.store %a, %c, %zero, %value : !eco.span.cursor<array, int>, i64
    eco.span.finish %a, %c : !eco.value, !eco.span.cursor<array, int>
    %v = func.call @checked(%a, %zero) : (!eco.value, i64) -> i64
    eco.dbg %v : i64
    %hi = func.call @checked(%a, %one) : (!eco.value, i64) -> i64
    eco.dbg %hi : i64
    %lo = func.call @checked(%a, %negative) : (!eco.value, i64) -> i64
    eco.dbg %lo : i64
    %after = func.call @checked_gc(%a, %zero) : (!eco.value, i64) -> i64
    eco.dbg %after : i64
    return %zero : i64
  }
}
