// RUN: %ecoc %s -emit=mlir-eco 2>&1 | %FileCheck %s
//
// Only the private evaluator with one creator can receive the captured
// byte order in place of the partial reader. An escaping parameter, an
// unsaturated use, and another creator must all keep the original closure.

// CHECK-LABEL: func.func private @read$cap(
// CHECK: "eco.call"(%arg0, %arg1, %arg2)
// CHECK-SAME: callee = @Elm_Kernel_Bytes_read_u32
// CHECK-LABEL: func.func private @shared$cap(
// CHECK: "eco.papExtend"
// CHECK-LABEL: func.func private @escapes$cap(
// CHECK: "eco.papExtend"
// CHECK-LABEL: func.func private @under$cap(
// CHECK: "eco.papExtend"
// CHECK-LABEL: func.func @make(
// CHECK: "eco.papCreate"(%arg0)
// CHECK-SAME: function = @Elm_Kernel_Bytes_read_u32
// CHECK: "eco.papCreate"(%arg0)
// CHECK-SAME: function = @read$cap

module {
  func.func private @Elm_Kernel_Bytes_read_u32(!eco.value, !eco.value, i64) -> !eco.value attributes {is_kernel = true}

  func.func private @read$cap(%r: !eco.value, %b: !eco.value, %i: i64) -> !eco.value {
    %v = "eco.papExtend"(%r, %b, %i) {slot_kinds = array<i8: 0, 1>} : (!eco.value, !eco.value, i64) -> !eco.value
    return %v : !eco.value
  }

  func.func private @shared$cap(%r: !eco.value, %b: !eco.value, %i: i64) -> !eco.value {
    %v = "eco.papExtend"(%r, %b, %i) {slot_kinds = array<i8: 0, 1>} : (!eco.value, !eco.value, i64) -> !eco.value
    return %v : !eco.value
  }

  func.func private @escapes$cap(%r: !eco.value, %b: !eco.value, %i: i64) -> !eco.value {
    %v = "eco.papExtend"(%r, %b, %i) {slot_kinds = array<i8: 0, 1>} : (!eco.value, !eco.value, i64) -> !eco.value
    return %r : !eco.value
  }

  func.func private @under$cap(%r: !eco.value, %b: !eco.value) -> !eco.value {
    %v = "eco.papExtend"(%r, %b) {slot_kinds = array<i8: 0>} : (!eco.value, !eco.value) -> !eco.value
    return %v : !eco.value
  }

  func.func @make(%le: !eco.value) -> !eco.value {
    %p = "eco.papCreate"(%le) {function = @Elm_Kernel_Bytes_read_u32, arity = 3 : i64,
      num_captured = 1 : i64, slot_kinds = array<i8: 0>} : (!eco.value) -> !eco.value
    %w = eco.construct.custom(%p) <{slot_kinds = array<i8: 0>, tag = 0 : i64, size = 1 : i64}> : (!eco.value) -> !eco.value
    %r = eco.project.custom %w[0] : !eco.value -> !eco.value
    %a = "eco.papCreate"(%r) {function = @read$cap, _fast_evaluator = @read$cap, arity = 3 : i64,
      num_captured = 1 : i64, slot_kinds = array<i8: 0>} : (!eco.value) -> !eco.value
    %b = "eco.papCreate"(%p) {function = @shared$cap, _fast_evaluator = @shared$cap, arity = 3 : i64,
      num_captured = 1 : i64, slot_kinds = array<i8: 0>} : (!eco.value) -> !eco.value
    %c = "eco.papCreate"(%p) {function = @escapes$cap, _fast_evaluator = @escapes$cap, arity = 3 : i64,
      num_captured = 1 : i64, slot_kinds = array<i8: 0>} : (!eco.value) -> !eco.value
    %d = "eco.papCreate"(%p) {function = @under$cap, _fast_evaluator = @under$cap, arity = 2 : i64,
      num_captured = 1 : i64, slot_kinds = array<i8: 0>} : (!eco.value) -> !eco.value
    %all = eco.construct.custom(%a, %b, %c, %d) <{slot_kinds = array<i8: 0, 0, 0, 0>, tag = 0 : i64, size = 4 : i64}> : (!eco.value, !eco.value, !eco.value, !eco.value) -> !eco.value
    return %all : !eco.value
  }

  func.func @other(%unknown: !eco.value) -> !eco.value {
    %r = "eco.papCreate"(%unknown) {function = @shared$cap, _fast_evaluator = @shared$cap, arity = 3 : i64,
      num_captured = 1 : i64, slot_kinds = array<i8: 0>} : (!eco.value) -> !eco.value
    return %r : !eco.value
  }
}
