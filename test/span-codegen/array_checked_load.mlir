// RUN: %ecoc %s -emit=llvm 2>&1 | %FileCheck %s --check-prefix=IR
// RUN: %ecoc %s -emit=jit 2>&1 | %FileCheck %s
//
// A length and its guarded load can use one forwarding check. If a GC
// occurs in the successful arm the element must be resolved afresh.

// IR-LABEL: define {{.*}} @checked(
// IR: call {{.*}}@eco_follow_forward(
// IR: %eco.base = phi
// IR: getelementptr {{.*}} %eco.base,
// IR: br i1
// IR: getelementptr {{.*}} %eco.base,
// IR: ret i64
// IR-LABEL: define {{.*}} @checked_gc(
// IR: call {{.*}}@eco_follow_forward(
// IR: gc.statepoint{{.*}}@eco_minor_gc
// IR: call {{.*}}@eco_follow_forward(
// IR: ret i64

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
