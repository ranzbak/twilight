#!/usr/bin/env python3
# Critic's proof of 73303c1d's arithmetic with yices-smt2: h after the clip, before and after, for every product a 19 x 17 bit
# multiplier can give here (|p| <= (2^18-1)(2^16-1): bilinear, so its corners) and every middle tap.
import subprocess
L = (2**18-1) * (2**16-1)
bv = lambda v, n: '(_ bv%d %d)' % (v % 2**n, n)
def clip(x, n):      # as the RTL: sign -> 0, any bit from 18 up -> 3FFFF
    return '(ite (= ((_ extract %d %d) %s) #b1) %s (ite (distinct ((_ extract %d 18) %s) %s) %s ((_ extract 17 0) %s)))' % (
        n-1, n-1, x, bv(0, 18), n-2, x, bv(0, n-19), bv(2**18-1, 18), x)
def ask(rnd, goal, want, name):
    t = '(set-logic QF_BV)(declare-fun a () (_ BitVec 36))(declare-fun b () (_ BitVec 36))(declare-fun s () (_ BitVec 18))'
    for v in 'ab': t += '(assert (and (bvsle %s %s) (bvsge %s %s)))' % (v, bv(L, 36), v, bv(-L, 36))
    X = lambda v: '((_ sign_extend 1) %s)' % v
    t += '(define-fun ot () (_ BitVec 37) (bvadd %s %s %s))' % (X('a'), X('b'), bv(16384, 37))
    t += '(define-fun oy () (_ BitVec 23) (bvadd ((_ zero_extend 5) s) ((_ extract 22 0) (bvashr ot %s))))' % bv(15, 37)
    t += '(define-fun nt () (_ BitVec 37) (bvadd %s (bvadd %s (concat #b0000 s %s))))' % (X('b'), X('a'), bv(rnd, 15))
    t += '(define-fun ny () (_ BitVec 22) ((_ extract 36 15) nt))'
    wide = '(bvadd ((_ sign_extend 8) a) ((_ sign_extend 8) b) (concat %s s %s))' % (bv(0, 11), bv(rnd, 15))
    t += '(assert %s)(check-sat)' % {'same': '(distinct %s %s)' % (clip('oy', 23), clip('ny', 22)), 'ovf': '(distinct %s ((_ sign_extend 7) nt))' % wide}[goal]
    r = subprocess.run(['yices-smt2'], input=t, text=True, capture_output=True); got = (r.stdout + r.stderr).strip()
    print('%s %s: %s' % ('PASS' if got == want else 'FAIL', name, got)); return got == want
ok = [ask(16384, 'same', 'unsat', 'h the same'), ask(16384, 'ovf', 'unsat', '37 bits are enough'), ask(16385, 'same', 'sat', 'planted rounding found')]
raise SystemExit(not all(ok))
