// RUN: env ECO_MLIR_CSE=0 %ecoc %s -emit=mlir-opt 2>&1 | %FileCheck %s
//
// Reuse only the same immutable field of the same SSA value in the
// same block. The general CSE pass is off, as in a default build.

// CHECK-LABEL: func.func @fields(
// CHECK: eco.project.custom {{.*}}[0]
// CHECK-NEXT: eco.project.record {{.*}}[0]
// CHECK-NEXT: eco.project.tuple2 {{.*}}[0]
// CHECK-NEXT: eco.project.tuple3 {{.*}}[1]
// CHECK-NEXT: arith.addi
// CHECK: return

// CHECK-LABEL: func.func @distinct(
// CHECK: eco.project.custom {{.*}}[0]
// CHECK: eco.project.custom {{.*}}[1]
// CHECK: eco.project.custom {{.*}}[0]
// CHECK: scf.if
// CHECK: eco.project.custom {{.*}}[0]
// CHECK: } else {
// CHECK: eco.project.custom {{.*}}[0]
// CHECK: return

// CHECK-LABEL: func.func @lengths(
// CHECK: eco.span.length array {{.*}} published : !eco.value -> i64
// CHECK-NEXT: eco.span.length array {{.*}} published : !eco.value -> i32
// CHECK-NEXT: eco.span.length array {{.*}} : !eco.value -> i64
// CHECK-NEXT: eco.span.length array {{.*}} : !eco.value -> i64
// CHECK: return

module {
  func.func @fields(%a: !eco.value, %b: !eco.value, %c: !eco.value, %d: !eco.value) -> i64 {
    %a0 = eco.project.custom %a[0] : !eco.value -> i64
    %a1 = eco.project.custom %a[0] : !eco.value -> i64
    %b0 = eco.project.record %b[0] : !eco.value -> i64
    %b1 = eco.project.record %b[0] : !eco.value -> i64
    %c0 = eco.project.tuple2 %c[0] : !eco.value -> i64
    %c1 = eco.project.tuple2 %c[0] : !eco.value -> i64
    %d0 = eco.project.tuple3 %d[1] : !eco.value -> i64
    %d1 = eco.project.tuple3 %d[1] : !eco.value -> i64
    %p = arith.addi %a0, %b0 : i64
    %q = arith.addi %c0, %d0 : i64
    %r = arith.addi %a1, %b1 : i64
    %s = arith.addi %c1, %d1 : i64
    %u = arith.addi %p, %q : i64
    %v = arith.addi %r, %s : i64
    %w = arith.addi %u, %v : i64
    return %w : i64
  }

  func.func @distinct(%a: !eco.value, %b: !eco.value, %c: !eco.value, %cond: i1) -> i64 {
    %x = eco.project.custom %a[0] : !eco.value -> i64
    %y = eco.project.custom %a[1] : !eco.value -> i64
    %z = eco.project.custom %b[0] : !eco.value -> i64
    %r = scf.if %cond -> (i64) {
      %v = eco.project.custom %c[0] : !eco.value -> i64
      %t = arith.addi %x, %v : i64
      scf.yield %t : i64
    } else {
      %v = eco.project.custom %c[0] : !eco.value -> i64
      %t = arith.addi %y, %v : i64
      scf.yield %t : i64
    }
    %s = arith.addi %r, %z : i64
    return %s : i64
  }

  func.func @lengths(%arr: !eco.value, %builder: !eco.value) -> i64 {
    %a = eco.span.length array %arr published : !eco.value -> i64
    %b = eco.span.length array %arr published : !eco.value -> i64
    %c = eco.span.length array %arr published : !eco.value -> i32
    %d = eco.span.length array %builder : !eco.value -> i64
    %e = eco.span.length array %builder : !eco.value -> i64
    %c64 = arith.extui %c : i32 to i64
    %p = arith.addi %a, %d : i64
    %q = arith.addi %b, %e : i64
    %r = arith.addi %p, %q : i64
    %s = arith.addi %r, %c64 : i64
    return %s : i64
  }
}
