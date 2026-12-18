// RUN: env ECO_ALLOC_HOIST=1 %ecoc %s -emit=llvm 2>&1 | %FileCheck %s
// RUN: env ECO_ALLOC_HOIST=1 %ecoc %s -emit=jit 2>&1 | %FileCheck %s --check-prefix=JIT
//
// HEAP_030 resolves directly. GC-capable calls must still get a
// statepoint, including guards inserted by capacity hoisting.
// CHECK-LABEL: define {{.*}} @across_covered(
// CHECK-NOT: call {{.*}}@eco_follow_forward(
// CHECK: gc.statepoint{{.*}}@eco_ensure_nursery_slow
// CHECK-NOT: call {{.*}}@eco_follow_forward(
// CHECK: ret
// JIT: [eco.dbg] 42

module {
  func.func private @wrap_covered(%x: !eco.value) -> !eco.value attributes {llvm.linkage = #llvm.linkage<internal>} {
    %w = eco.construct.custom(%x) <{slot_kinds = array<i8: 0>, tag = 0 : i64, size = 1 : i64}> : (!eco.value) -> !eco.value
    return %w : !eco.value
  }

  func.func @across_covered(%a: !eco.value) -> i64 {
    %x = eco.project.record %a[0] : !eco.value -> !eco.value
    %w = func.call @wrap_covered(%x) : (!eco.value) -> !eco.value
    %y = eco.project.record %a[1] : !eco.value -> i64
    %xv = eco.unbox %x : !eco.value -> i64
    %wv = eco.project.custom %w[0] : !eco.value -> !eco.value
    %wvi = eco.unbox %wv : !eco.value -> i64
    %diff = arith.subi %xv, %wvi : i64
    %sum = arith.addi %diff, %y : i64
    return %sum : i64
  }

  func.func @main() -> i64 {
    %c20 = arith.constant 20 : i64
    %c42 = arith.constant 42 : i64
    %b20 = eco.box %c20 : i64 -> !eco.value
    %r = eco.construct.record(%b20, %c42) <{field_count = 2 : i64, slot_kinds = array<i8: 0, 1>}> : (!eco.value, i64) -> !eco.value
    %ans = func.call @across_covered(%r) : (!eco.value) -> i64
    eco.dbg %ans : i64
    %zero = arith.constant 0 : i64
    return %zero : i64
  }
}
