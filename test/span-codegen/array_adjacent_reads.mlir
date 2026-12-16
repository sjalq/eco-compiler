// RUN: %ecoc %s -emit=mlir-llvm 2>&1 | %FileCheck %s --check-prefix=IR
// RUN: %ecoc %s -emit=jit 2>&1 | %FileCheck %s
//
// Check i and i+1 together. The third read has a different lower bound.
// It must keep its own test even when all three slots exist.
//
// IR-LABEL: llvm.func @read(
// IR: llvm.sub
// IR: llvm.icmp "sge"
// IR: llvm.icmp "sle"
// IR: llvm.and
// IR: llvm.cond_br
// IR: llvm.load
// IR: llvm.load
// IR: llvm.br
// IR: llvm.icmp "slt"
// IR: llvm.icmp "slt"
// IR: llvm.icmp "slt"
// IR: llvm.return
//
// CHECK: [eco.dbg] 14
// CHECK: [eco.dbg] -4
// CHECK: [eco.dbg] 16
// CHECK: [eco.dbg] -12
// CHECK: [eco.dbg] -31

module {
  func.func @read(%arr: !eco.value, %i: i64) -> i64 {
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %two = arith.constant 2 : i64
    %three = arith.constant 3 : i64
    %true = arith.constant true
    %false = arith.constant false
    %m10 = arith.constant -10 : i64
    %m20 = arith.constant -20 : i64
    %m1 = arith.constant -1 : i64
    %len = eco.span.length array %arr published : !eco.value -> i64
    %uppera = eco.int.lt %i, %len : i64
    %hia = arith.xori %uppera, %true : i1
    %oka = scf.if %hia -> (i1) {
      scf.yield %false : i1
    } else {
      %low = eco.int.ge %i, %zero : i64
      scf.yield %low : i1
    }
    %missa = arith.xori %oka, %true : i1
    %a = scf.if %missa -> (i64) {
      scf.yield %m10 : i64
    } else {
      %c = eco.span.cursor %arr published : !eco.value -> !eco.span.cursor<array, int>
      %x = eco.span.load %arr, %c, %i published : !eco.span.cursor<array, int> -> i64
      scf.yield %x : i64
    }
    %j = eco.int.add %i, %one : i64
    %upperb = eco.int.lt %j, %len : i64
    %hib = arith.xori %upperb, %true : i1
    %okb = scf.if %hib -> (i1) {
      scf.yield %false : i1
    } else {
      %low = eco.int.ge %j, %zero : i64
      scf.yield %low : i1
    }
    %missb = arith.xori %okb, %true : i1
    %b = scf.if %missb -> (i64) {
      scf.yield %m20 : i64
    } else {
      %c = eco.span.cursor %arr published : !eco.value -> !eco.span.cursor<array, int>
      %x = eco.span.load %arr, %c, %j published : !eco.span.cursor<array, int> -> i64
      scf.yield %x : i64
    }
    %k = eco.int.add %i, %two : i64
    %upperd = eco.int.lt %k, %len : i64
    %hid = arith.xori %upperd, %true : i1
    %okd = scf.if %hid -> (i1) {
      scf.yield %false : i1
    } else {
      %low = eco.int.ge %k, %three : i64
      scf.yield %low : i1
    }
    %missd = arith.xori %okd, %true : i1
    %d = scf.if %missd -> (i64) {
      scf.yield %m1 : i64
    } else {
      %c = eco.span.cursor %arr published : !eco.value -> !eco.span.cursor<array, int>
      %x = eco.span.load %arr, %c, %k published : !eco.span.cursor<array, int> -> i64
      scf.yield %x : i64
    }
    %pair = eco.int.add %a, %b : i64
    %sum = eco.int.add %pair, %d : i64
    return %sum : i64
  }

  func.func @main() -> i64 {
    %len = arith.constant 3 : i32
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %two = arith.constant 2 : i64
    %neg = arith.constant -1 : i64
    %max = arith.constant 9223372036854775807 : i64
    %seven = arith.constant 7 : i64
    %eight = arith.constant 8 : i64
    %nine = arith.constant 9 : i64
    %arr, %c = eco.span.alloc %len : i32 -> !eco.value, !eco.span.cursor<array, int>
    eco.span.store %arr, %c, %zero, %seven : !eco.span.cursor<array, int>, i64
    eco.span.store %arr, %c, %one, %eight : !eco.span.cursor<array, int>, i64
    eco.span.store %arr, %c, %two, %nine : !eco.span.cursor<array, int>, i64
    eco.span.finish %arr, %c : !eco.value, !eco.span.cursor<array, int>
    %v0 = func.call @read(%arr, %zero) : (!eco.value, i64) -> i64
    eco.dbg %v0 : i64
    %v1 = func.call @read(%arr, %neg) : (!eco.value, i64) -> i64
    eco.dbg %v1 : i64
    %v2 = func.call @read(%arr, %one) : (!eco.value, i64) -> i64
    eco.dbg %v2 : i64
    %v3 = func.call @read(%arr, %two) : (!eco.value, i64) -> i64
    eco.dbg %v3 : i64
    %v4 = func.call @read(%arr, %max) : (!eco.value, i64) -> i64
    eco.dbg %v4 : i64
    return %zero : i64
  }
}
