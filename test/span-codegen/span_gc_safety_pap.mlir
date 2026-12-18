// RUN: %ecoc %s -emit=llvm 2>&1 | %FileCheck %s --check-prefix=IR
// RUN: %ecoc %s -emit=jit 2>&1 | %FileCheck %s
//
// C007: eco.papCreate and eco.papCreateGroup are [Pure] but heap-allocate, so
// SpanGCSafety::computeMayCollect must treat them as GC points.
// shareArrayResolutions must not carry a resolved array base across them, and
// SpanGCSafety must rebase a live bytes cursor across them.

// The array argument is %0. A relocated value has a new SSA number,
// and a join of fast and slow paths is a pointer phi.
// IR-LABEL: define {{.*}} @checked_pap(
// IR: gc.statepoint{{.*}}@eco_alloc_inline_slow
// IR: %{{[1-9][0-9]*}} = call {{.*}}@llvm.experimental.gc.relocate
// IR: %{{[.][0-9]+}} = phi ptr addrspace(1) {{.*}}%{{[1-9][0-9]*}},
// IR: getelementptr i8, ptr addrspace(1) %{{[.][0-9]+}}, i64 %
// IR: ret i64
// IR-LABEL: define {{.*}} @checked_pap_group(
// IR: gc.statepoint{{.*}}@eco_alloc_closure_group_l
// IR: %{{[1-9][0-9]*}} = call {{.*}}@llvm.experimental.gc.relocate
// IR: getelementptr i8, ptr addrspace(1) %{{[1-9][0-9]*}}, i64 %
// IR: ret i64
// IR-LABEL: define {{.*}} @cursor_across_pap(
// IR: call ptr @elm_bytebuffer_data(
// IR: gc.statepoint{{.*}}@eco_alloc_inline_slow
// IR: %{{[1-9][0-9]*}} = call {{.*}}@llvm.experimental.gc.relocate
// IR: %{{[.][0-9]+}} = phi ptr addrspace(1) {{.*}}%{{[1-9][0-9]*}},
// IR: call ptr @elm_bytebuffer_data(ptr addrspace(1) %{{[.][0-9]+}})
// IR: ret i64
// IR-LABEL: define {{.*}} @cursor_across_pap_group(
// IR: call ptr @elm_bytebuffer_data(
// IR: gc.statepoint{{.*}}@eco_alloc_closure_group_l
// IR: %{{[1-9][0-9]*}} = call {{.*}}@llvm.experimental.gc.relocate
// IR: call ptr @elm_bytebuffer_data(ptr addrspace(1) %{{[1-9][0-9]*}})
// IR: ret i64
// IR-LABEL: define {{.*}} @main(

// CHECK: [eco.dbg] 42
// CHECK: [eco.dbg] 42
// CHECK: [eco.dbg] 51
// CHECK: [eco.dbg] 51

module {
  func.func @"callee$cap"(%cap: i64, %arg: i64) -> i64 {
    %s = arith.addi %cap, %arg : i64
    eco.return %s : i64
  }

  func.func @"sib0$cap"(%cap: !eco.value, %arg: !eco.value) -> !eco.value {
    eco.return %cap : !eco.value
  }

  func.func @"sib1$cap"(%cap: !eco.value, %arg: !eco.value) -> !eco.value {
    eco.return %arg : !eco.value
  }

  func.func @checked_pap(%arr: !eco.value, %i: i64) -> i64 {
    %n = eco.span.length array %arr published : !eco.value -> i64
    %ok = arith.cmpi ult, %i, %n : i64
    %result = scf.if %ok -> (i64) {
      %pap = "eco.papCreate"(%i) {
        arity = 2 : i64,
        function = @"callee$cap",
        num_captured = 1 : i64,
        slot_kinds = array<i8: 1>,
        _fast_evaluator = @"callee$cap",
        _closure_kind = 1 : i64,
        _result_kind = 1 : i8
      } : (i64) -> !eco.value
      %cur = eco.span.cursor %arr published : !eco.value -> !eco.span.cursor<array, int>
      %x = eco.span.load %arr, %cur, %i published : !eco.span.cursor<array, int> -> i64
      %tag = eco.get_tag %pap : !eco.value -> i32
      %tag64 = arith.extui %tag : i32 to i64
      %z = arith.subi %tag64, %tag64 : i64
      %out = arith.addi %x, %z : i64
      scf.yield %out : i64
    } else {
      %miss = arith.constant -1 : i64
      scf.yield %miss : i64
    }
    return %result : i64
  }

  func.func @checked_pap_group(%arr: !eco.value, %i: i64, %v: !eco.value) -> i64 {
    %n = eco.span.length array %arr published : !eco.value -> i64
    %ok = arith.cmpi ult, %i, %n : i64
    %result = scf.if %ok -> (i64) {
      %c:2 = "eco.papCreateGroup"(%v, %v) {
        functions = [@"sib0$cap", @"sib1$cap"],
        fast_evaluators = [@"sib0$cap", @"sib1$cap"],
        arities = [2, 2],
        num_captured = [1, 1],
        slot_kinds = [array<i8: 0>, array<i8: 0>],
        capture_counts = [1, 1],
        cross_edges = []
      } : (!eco.value, !eco.value) -> (!eco.value, !eco.value)
      %cur = eco.span.cursor %arr published : !eco.value -> !eco.span.cursor<array, int>
      %x = eco.span.load %arr, %cur, %i published : !eco.span.cursor<array, int> -> i64
      %tag = eco.get_tag %c#0 : !eco.value -> i32
      %tag64 = arith.extui %tag : i32 to i64
      %z = arith.subi %tag64, %tag64 : i64
      %out = arith.addi %x, %z : i64
      scf.yield %out : i64
    } else {
      %miss = arith.constant -1 : i64
      scf.yield %miss : i64
    }
    return %result : i64
  }

  func.func @cursor_across_pap(%buf: !eco.value, %i: i64) -> i64 {
    %c0 = eco.span.cursor %buf : !eco.value -> !eco.span.cursor<bytes, u8>
    %b0, %c1 = eco.span.read %buf, %c0 : i64, !eco.span.cursor<bytes, u8>
    %pap = "eco.papCreate"(%i) {
      arity = 2 : i64,
      function = @"callee$cap",
      num_captured = 1 : i64,
      slot_kinds = array<i8: 1>,
      _fast_evaluator = @"callee$cap",
      _closure_kind = 1 : i64,
      _result_kind = 1 : i8
    } : (i64) -> !eco.value
    %b1, %c2 = eco.span.read %buf, %c1 : i64, !eco.span.cursor<bytes, u8>
    %tag = eco.get_tag %pap : !eco.value -> i32
    %tag64 = arith.extui %tag : i32 to i64
    %z = arith.subi %tag64, %tag64 : i64
    %s = arith.addi %b0, %b1 : i64
    %out = arith.addi %s, %z : i64
    return %out : i64
  }

  func.func @cursor_across_pap_group(%buf: !eco.value, %v: !eco.value) -> i64 {
    %c0 = eco.span.cursor %buf : !eco.value -> !eco.span.cursor<bytes, u8>
    %b0, %c1 = eco.span.read %buf, %c0 : i64, !eco.span.cursor<bytes, u8>
    %c:2 = "eco.papCreateGroup"(%v, %v) {
      functions = [@"sib0$cap", @"sib1$cap"],
      fast_evaluators = [@"sib0$cap", @"sib1$cap"],
      arities = [2, 2],
      num_captured = [1, 1],
      slot_kinds = [array<i8: 0>, array<i8: 0>],
      capture_counts = [1, 1],
      cross_edges = []
    } : (!eco.value, !eco.value) -> (!eco.value, !eco.value)
    %b1, %c2 = eco.span.read %buf, %c1 : i64, !eco.span.cursor<bytes, u8>
    %tag = eco.get_tag %c#1 : !eco.value -> i32
    %tag64 = arith.extui %tag : i32 to i64
    %z = arith.subi %tag64, %tag64 : i64
    %s = arith.addi %b0, %b1 : i64
    %out = arith.addi %s, %z : i64
    return %out : i64
  }

  func.func @main() -> i64 {
    %n1 = arith.constant 1 : i32
    %n4 = arith.constant 4 : i32
    %zero = arith.constant 0 : i64
    %v42 = arith.constant 42 : i64
    %v17 = arith.constant 17 : i64
    %v34 = arith.constant 34 : i64

    %arr, %ac = eco.span.alloc %n1 : i32 -> !eco.value, !eco.span.cursor<array, int>
    eco.span.store %arr, %ac, %zero, %v42 : !eco.span.cursor<array, int>, i64
    eco.span.finish %arr, %ac : !eco.value, !eco.span.cursor<array, int>

    %buf, %bc0 = eco.span.alloc %n4 : i32 -> !eco.value, !eco.span.cursor<bytes, u8>
    %bc1 = eco.span.write %buf, %bc0, %v17 : i64, !eco.span.cursor<bytes, u8>
    %bc2 = eco.span.write %buf, %bc1, %v34 : i64, !eco.span.cursor<bytes, u8>

    %b0 = eco.box %v42 : i64 -> !eco.value

    %r1 = func.call @checked_pap(%arr, %zero) : (!eco.value, i64) -> i64
    eco.dbg %r1 : i64
    %r2 = func.call @checked_pap_group(%arr, %zero, %b0) : (!eco.value, i64, !eco.value) -> i64
    eco.dbg %r2 : i64
    %r3 = func.call @cursor_across_pap(%buf, %zero) : (!eco.value, i64) -> i64
    eco.dbg %r3 : i64
    %r4 = func.call @cursor_across_pap_group(%buf, %b0) : (!eco.value, !eco.value) -> i64
    eco.dbg %r4 : i64
    return %zero : i64
  }
}
