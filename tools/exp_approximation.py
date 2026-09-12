"""Bit-accurate host model of the RTL Q48 negative exponential."""
import numpy as np
from tools.exp_constants import constants

LN2,LOG2E,COEFFICIENTS=constants()


def approximate(bits):
    bits=int(bits); mag=bits&0x7fffffff
    if mag>0x7f800000 or (not bits>>31 and mag): return 0x7fc00000,1
    if mag==0: return 0x3f800000,0
    if mag>=0x42d00000: return 0,0
    exponent=mag>>23; mantissa=(mag&0x7fffff)|0x800000
    shift=exponent-102
    x=mantissa<<shift if shift>=0 else mantissa>>-shift
    power=(x*LOG2E)>>96
    residual=x-power*LN2
    polynomial=COEFFICIENTS[-1]
    for coefficient in reversed(COEFFICIENTS[:-1]):
        polynomial=((polynomial*residual)>>48)+coefficient
    # The Q48 significand is exactly representable in binary64; ldexp scales
    # it exactly. Conversion to FP32 is the final nearest-even rounding.
    result=np.float32(np.ldexp(float(polynomial),-48-power))
    return int(result.view(np.uint32)),0

