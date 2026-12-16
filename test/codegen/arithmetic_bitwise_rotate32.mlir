// RUN: %ecoc %s -emit=mlir-llvm 2>&1 | %FileCheck %s --check-prefix=IR
// RUN: %ecoc %s -emit=jit 2>&1 | %FileCheck %s
//
// Compare the rotate with the literal modulo-64 shifts for every count
// from -128 through 127. Vary the high bits too: without the first mask
// they can enter the result and the rotate is no longer valid.

// IR-LABEL: llvm.func @rotate(
// IR: llvm.intr.fshr
// IR: llvm.select
// IR-LABEL: llvm.func @unmasked(
// IR: llvm.lshr
// IR: llvm.shl
// CHECK: [eco.dbg] 0
// CHECK: [eco.dbg] 2147483648

module {
  func.func @rotate(%x: i64, %n: i64) -> i64 {
    %mask = arith.constant 4294967295 : i64
    %width = arith.constant 32 : i64
    %word = eco.int.and %mask, %x : i64
    %r = eco.int.shru %n, %word : i64
    %count = eco.int.sub %width, %n : i64
    %l = eco.int.shl %count, %word : i64
    %joined = eco.int.or %l, %r : i64
    %result = eco.int.and %joined, %mask : i64
    return %result : i64
  }

  func.func @unmasked(%x: i64, %n: i64) -> i64 {
    %mask = arith.constant 4294967295 : i64
    %width = arith.constant 32 : i64
    %r = eco.int.shru %n, %x : i64
    %count = eco.int.sub %width, %n : i64
    %l = eco.int.shl %count, %x : i64
    %joined = eco.int.or %r, %l : i64
    %result = eco.int.and %mask, %joined : i64
    return %result : i64
  }

  func.func @main() -> i64 {
    %start = arith.constant -128 : i64
    %end = arith.constant 128 : i64
    %one = arith.constant 1 : i64
    %zero = arith.constant 0 : i64
    %mask = arith.constant 4294967295 : i64
    %width = arith.constant 32 : i64
    %counts = arith.constant 63 : i64
    %mix = arith.constant 6364136223846793005 : i64
    %diff = scf.for %n = %start to %end step %one iter_args(%acc = %zero) -> (i64) : i64 {
      %bits = arith.muli %n, %mix : i64
      %x = arith.addi %bits, %one : i64
      %word = arith.andi %x, %mask : i64
      %rc = arith.andi %n, %counts : i64
      %sub = arith.subi %width, %n : i64
      %lc = arith.andi %sub, %counts : i64
      %r = arith.shrui %word, %rc : i64
      %l = arith.shli %word, %lc : i64
      %joined = arith.ori %r, %l : i64
      %expected = arith.andi %joined, %mask : i64
      %actual = func.call @rotate(%x, %n) : (i64, i64) -> i64
      %mismatch = arith.xori %actual, %expected : i64
      %total = arith.ori %acc, %mismatch : i64
      scf.yield %total : i64
    }
    eco.dbg %diff : i64
    %high = arith.constant 4294967296 : i64
    %other = func.call @unmasked(%high, %one) : (i64, i64) -> i64
    eco.dbg %other : i64
    return %zero : i64
  }
}
