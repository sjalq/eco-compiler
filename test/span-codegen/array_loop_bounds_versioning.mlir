// RUN: %ecoc %s -emit=llvm 2>&1 | %FileCheck %s --check-prefix=IR
// RUN: %ecoc %s -emit=jit 2>&1 | %FileCheck %s
//
// Version counted published-array loops behind an overflow-free i128 range
// guard so the fast loop runs without per-iteration bounds checks while
// short arrays, negative bases, and near-INT64_MAX bounds keep exact fallback
// behaviour.
//
// IR-LABEL: define {{.*}} @dot_step2(
// IR: sext i64 {{.*}} to i128
// IR: icmp slt i128
// IR: icmp sle i128
// IR: br i1
// IR: fmul double
// IR: fadd double
// IR: ret double
//
// IR-LABEL: define {{.*}} @sum_ge_step1(
// IR: sext i64 {{.*}} to i128
// IR: icmp slt i128
// IR: ret i64
//
// CHECK: [eco.dbg] 70
// CHECK: [eco.dbg] 56
// CHECK: [eco.dbg] 6
// CHECK: [eco.dbg] 10
// CHECK: [eco.dbg] 0
// CHECK: [eco.dbg] 5
// CHECK: [eco.dbg] 101
// CHECK: [eco.dbg] 100

module {
  func.func @dot_step2(%a: !eco.value, %base: i64, %b: !eco.value, %end: i64) -> f64 {
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %two = arith.constant 2 : i64
    %fzero = arith.constant 0.0 : f64
    %true = arith.constant true
    %false = arith.constant false
    %r:4 = scf.while (%i = %zero, %s0 = %fzero, %s1 = %fzero, %done = %false) : (i64, f64, f64, i1) -> (i64, f64, f64, i1) {
      %again = arith.xori %done, %true : i1
      scf.condition(%again) %i, %s0, %s1, %done : i64, f64, f64, i1
    } do {
    ^bb0(%i: i64, %s0: f64, %s1: f64, %done: i1):
      %lt = eco.int.lt %i, %end : i64
      %exit = arith.xori %lt, %true : i1
      %s:4 = scf.if %exit -> (i64, f64, f64, i1) {
        scf.yield %i, %s0, %s1, %true : i64, f64, f64, i1
      } else {
        %lenA = eco.span.length array %a published : !eco.value -> i64
        %o0 = eco.int.add %base, %i : i64
        %ua0 = eco.int.lt %o0, %lenA : i64
        %ha0 = arith.xori %ua0, %true : i1
        %oka0 = scf.if %ha0 -> (i1) {
          scf.yield %false : i1
        } else {
          %la0 = eco.int.ge %o0, %zero : i64
          scf.yield %la0 : i1
        }
        %ma0 = arith.xori %oka0, %true : i1
        %a0 = scf.if %ma0 -> (f64) {
          scf.yield %fzero : f64
        } else {
          %c = eco.span.cursor %a published : !eco.value -> !eco.span.cursor<array, float>
          %x = eco.span.load %a, %c, %o0 published : !eco.span.cursor<array, float> -> f64
          scf.yield %x : f64
        }
        %o1 = eco.int.add %o0, %one : i64
        %ua1 = eco.int.lt %o1, %lenA : i64
        %ha1 = arith.xori %ua1, %true : i1
        %oka1 = scf.if %ha1 -> (i1) {
          scf.yield %false : i1
        } else {
          %la1 = eco.int.ge %o1, %zero : i64
          scf.yield %la1 : i1
        }
        %ma1 = arith.xori %oka1, %true : i1
        %a1 = scf.if %ma1 -> (f64) {
          scf.yield %fzero : f64
        } else {
          %c = eco.span.cursor %a published : !eco.value -> !eco.span.cursor<array, float>
          %x = eco.span.load %a, %c, %o1 published : !eco.span.cursor<array, float> -> f64
          scf.yield %x : f64
        }

        %lenB = eco.span.length array %b published : !eco.value -> i64
        %ub0 = eco.int.lt %i, %lenB : i64
        %hb0 = arith.xori %ub0, %true : i1
        %okb0 = scf.if %hb0 -> (i1) {
          scf.yield %false : i1
        } else {
          %lb0 = eco.int.ge %i, %zero : i64
          scf.yield %lb0 : i1
        }
        %mb0 = arith.xori %okb0, %true : i1
        %b0 = scf.if %mb0 -> (f64) {
          scf.yield %fzero : f64
        } else {
          %c = eco.span.cursor %b published : !eco.value -> !eco.span.cursor<array, float>
          %x = eco.span.load %b, %c, %i published : !eco.span.cursor<array, float> -> f64
          scf.yield %x : f64
        }
        %i1 = eco.int.add %i, %one : i64
        %ub1 = eco.int.lt %i1, %lenB : i64
        %hb1 = arith.xori %ub1, %true : i1
        %okb1 = scf.if %hb1 -> (i1) {
          scf.yield %false : i1
        } else {
          %lb1 = eco.int.ge %i1, %zero : i64
          scf.yield %lb1 : i1
        }
        %mb1 = arith.xori %okb1, %true : i1
        %b1 = scf.if %mb1 -> (f64) {
          scf.yield %fzero : f64
        } else {
          %c = eco.span.cursor %b published : !eco.value -> !eco.span.cursor<array, float>
          %x = eco.span.load %b, %c, %i1 published : !eco.span.cursor<array, float> -> f64
          scf.yield %x : f64
        }

        %p0 = eco.float.mul %a0, %b0 : f64
        %p1 = eco.float.mul %a1, %b1 : f64
        %ns0 = eco.float.add %s0, %p0 : f64
        %ns1 = eco.float.add %s1, %p1 : f64
        %ni = eco.int.add %i, %two : i64
        scf.yield %ni, %ns0, %ns1, %false : i64, f64, f64, i1
      }
      scf.yield %s#0, %s#1, %s#2, %s#3 : i64, f64, f64, i1
    }
    %sum = eco.float.add %r#1, %r#2 : f64
    return %sum : f64
  }

  func.func @sum_ge_step1(%arr: !eco.value, %init: i64, %end: i64) -> i64 {
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %miss = arith.constant 100 : i64
    %true = arith.constant true
    %false = arith.constant false
    %r:3 = scf.while (%i = %init, %acc = %zero, %done = %false) : (i64, i64, i1) -> (i64, i64, i1) {
      %again = arith.xori %done, %true : i1
      scf.condition(%again) %i, %acc, %done : i64, i64, i1
    } do {
    ^bb0(%i: i64, %acc: i64, %done: i1):
      %exit = eco.int.ge %i, %end : i64
      %s:3 = scf.if %exit -> (i64, i64, i1) {
        scf.yield %i, %acc, %true : i64, i64, i1
      } else {
        %len = eco.span.length array %arr published : !eco.value -> i64
        %u = eco.int.lt %i, %len : i64
        %h = arith.xori %u, %true : i1
        %ok = scf.if %h -> (i1) {
          scf.yield %false : i1
        } else {
          %l = eco.int.ge %i, %zero : i64
          scf.yield %l : i1
        }
        %m = arith.xori %ok, %true : i1
        %x = scf.if %m -> (i64) {
          scf.yield %miss : i64
        } else {
          %c = eco.span.cursor %arr published : !eco.value -> !eco.span.cursor<array, int>
          %v = eco.span.load %arr, %c, %i published : !eco.span.cursor<array, int> -> i64
          scf.yield %v : i64
        }
        %ni = eco.int.add %i, %one : i64
        %na = eco.int.add %acc, %x : i64
        scf.yield %ni, %na, %false : i64, i64, i1
      }
      scf.yield %s#0, %s#1, %s#2 : i64, i64, i1
    }
    return %r#1 : i64
  }

  func.func @main() -> i64 {
    %n4 = arith.constant 4 : i32
    %zero = arith.constant 0 : i64
    %one = arith.constant 1 : i64
    %two = arith.constant 2 : i64
    %three = arith.constant 3 : i64
    %four = arith.constant 4 : i64
    %neg1 = arith.constant -1 : i64
    %max64 = arith.constant 9223372036854775807 : i64
    %maxm1 = arith.constant 9223372036854775806 : i64
    %f1 = arith.constant 1.0 : f64
    %f2 = arith.constant 2.0 : f64
    %f3 = arith.constant 3.0 : f64
    %f4 = arith.constant 4.0 : f64
    %f5 = arith.constant 5.0 : f64
    %f6 = arith.constant 6.0 : f64
    %f7 = arith.constant 7.0 : f64
    %f8 = arith.constant 8.0 : f64

    %a, %ca = eco.span.alloc %n4 : i32 -> !eco.value, !eco.span.cursor<array, float>
    eco.span.store %a, %ca, %zero, %f1 : !eco.span.cursor<array, float>, f64
    eco.span.store %a, %ca, %one, %f2 : !eco.span.cursor<array, float>, f64
    eco.span.store %a, %ca, %two, %f3 : !eco.span.cursor<array, float>, f64
    eco.span.store %a, %ca, %three, %f4 : !eco.span.cursor<array, float>, f64
    eco.span.finish %a, %ca : !eco.value, !eco.span.cursor<array, float>

    %b, %cb = eco.span.alloc %n4 : i32 -> !eco.value, !eco.span.cursor<array, float>
    eco.span.store %b, %cb, %zero, %f5 : !eco.span.cursor<array, float>, f64
    eco.span.store %b, %cb, %one, %f6 : !eco.span.cursor<array, float>, f64
    eco.span.store %b, %cb, %two, %f7 : !eco.span.cursor<array, float>, f64
    eco.span.store %b, %cb, %three, %f8 : !eco.span.cursor<array, float>, f64
    eco.span.finish %b, %cb : !eco.value, !eco.span.cursor<array, float>

    // Fast path: 1*5 + 2*6 + 3*7 + 4*8 = 70
    %d0 = func.call @dot_step2(%a, %zero, %b, %three) : (!eco.value, i64, !eco.value, i64) -> f64
    eco.dbg %d0 : f64
    // Fallback (partial out-of-bounds): base=1, end=3 -> (2*5 + 3*6) + (4*7 + 0*8) = 56
    %d1 = func.call @dot_step2(%a, %one, %b, %three) : (!eco.value, i64, !eco.value, i64) -> f64
    eco.dbg %d1 : f64
    // Fallback (negative base): base=-1, end=2 -> 0*5 + 1*6 = 6
    %d2 = func.call @dot_step2(%a, %neg1, %b, %two) : (!eco.value, i64, !eco.value, i64) -> f64
    eco.dbg %d2 : f64
    %ints, %ci = eco.span.alloc %n4 : i32 -> !eco.value, !eco.span.cursor<array, int>
    eco.span.store %ints, %ci, %zero, %one : !eco.span.cursor<array, int>, i64
    eco.span.store %ints, %ci, %one, %two : !eco.span.cursor<array, int>, i64
    eco.span.store %ints, %ci, %two, %three : !eco.span.cursor<array, int>, i64
    eco.span.store %ints, %ci, %three, %four : !eco.span.cursor<array, int>, i64
    eco.span.finish %ints, %ci : !eco.value, !eco.span.cursor<array, int>

    %s0 = func.call @sum_ge_step1(%ints, %zero, %four) : (!eco.value, i64, i64) -> i64
    eco.dbg %s0 : i64
    %s1 = func.call @sum_ge_step1(%ints, %zero, %zero) : (!eco.value, i64, i64) -> i64
    eco.dbg %s1 : i64
    %s2 = func.call @sum_ge_step1(%ints, %one, %three) : (!eco.value, i64, i64) -> i64
    eco.dbg %s2 : i64
    %s3 = func.call @sum_ge_step1(%ints, %neg1, %one) : (!eco.value, i64, i64) -> i64
    eco.dbg %s3 : i64
    %s4 = func.call @sum_ge_step1(%ints, %maxm1, %max64) : (!eco.value, i64, i64) -> i64
    eco.dbg %s4 : i64
    return %zero : i64
  }
}
