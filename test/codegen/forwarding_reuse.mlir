// RUN: env ECO_ALLOC_HOIST=0 %ecoc %s -emit=llvm 2>&1 | %FileCheck %s
// RUN: %ecoc %s -emit=jit 2>&1 | %FileCheck %s --check-prefix=JIT
//
// Different fields of one object share a forwarding check. Another
// object, an explicit collection, or even an inline allocation whose
// slow path can collect must get its own check.

// CHECK-LABEL: define {{.*}} @fields(
// CHECK: call {{.*}}@eco_follow_forward(
// CHECK: %eco.base = phi
// CHECK: getelementptr {{.*}} %eco.base,
// CHECK: getelementptr {{.*}} %eco.base,
// CHECK: ret i64
// CHECK-LABEL: define {{.*}} @different(
// CHECK: call {{.*}}@eco_follow_forward(
// CHECK: call {{.*}}@eco_follow_forward(
// CHECK: ret i64
// CHECK-LABEL: define {{.*}} @across_gc(
// CHECK: call {{.*}}@eco_follow_forward(
// CHECK: gc.statepoint{{.*}}@eco_minor_gc
// CHECK: call {{.*}}@eco_follow_forward(
// CHECK: ret i64
// CHECK-LABEL: define {{.*}} @across_alloc(
// CHECK: call {{.*}}@eco_follow_forward(
// CHECK: gc.statepoint{{.*}}@eco_alloc_inline_slow
// CHECK: call {{.*}}@eco_follow_forward(
// CHECK: ret
// JIT: [eco.dbg] 42
// JIT: [eco.dbg] 42

module {
  llvm.func @eco_minor_gc()

  func.func @fields(%a: !eco.value) -> i64 {
    %x = eco.project.record %a[0] : !eco.value -> i64
    %y = eco.project.record %a[1] : !eco.value -> i64
    %s = arith.addi %x, %y : i64
    return %s : i64
  }

  func.func @different(%a: !eco.value, %b: !eco.value) -> i64 {
    %x = eco.project.record %a[0] : !eco.value -> i64
    %y = eco.project.record %b[1] : !eco.value -> i64
    %s = arith.addi %x, %y : i64
    return %s : i64
  }

  func.func @across_gc(%a: !eco.value) -> i64 {
    %x = eco.project.record %a[0] : !eco.value -> i64
    llvm.call @eco_minor_gc() : () -> ()
    %y = eco.project.record %a[1] : !eco.value -> i64
    %s = arith.addi %x, %y : i64
    return %s : i64
  }

  func.func @across_alloc(%a: !eco.value) -> !eco.value {
    %x = eco.project.record %a[0] : !eco.value -> !eco.value
    %wrap = eco.construct.custom(%x) <{slot_kinds = array<i8: 0>, tag = 0 : i64, size = 1 : i64}> : (!eco.value) -> !eco.value
    %y = eco.project.record %a[1] : !eco.value -> !eco.value
    %pair = eco.construct.custom(%wrap, %y) <{slot_kinds = array<i8: 0, 0>, tag = 0 : i64, size = 2 : i64}> : (!eco.value, !eco.value) -> !eco.value
    return %pair : !eco.value
  }

  func.func @main() -> i64 {
    %a = arith.constant 20 : i64
    %b = arith.constant 22 : i64
    %r = eco.construct.record(%a, %b) <{field_count = 2 : i64, slot_kinds = array<i8: 1, 1>}> : (i64, i64) -> !eco.value
    %x = func.call @fields(%r) : (!eco.value) -> i64
    eco.dbg %x : i64
    %y = func.call @across_gc(%r) : (!eco.value) -> i64
    eco.dbg %y : i64
    %z = arith.constant 0 : i64
    return %z : i64
  }
}
