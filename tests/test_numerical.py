import importlib.util
import unittest
import numpy as np
from tools.numerical import activation_quant,bf16,bf16_bits,bf16_float,shared_exponent


class NumericalTests(unittest.TestCase):
    def test_bf16_boundaries(self):
        raw=np.array([0,0x80000000,1,0x007fffff,0x00800000,0x3f808000,0x3f818000,
                      0x7f7fffff,0x7f800000,0xff800000,0x7fc00001],dtype=np.uint32)
        expected=[0,0x8000,0,0x80,0x80,0x3f80,0x3f82,0x7f80,0x7f80,0xff80,0x7fc0]
        np.testing.assert_array_equal(bf16_bits(raw.view(np.float32)),expected)

    def test_quantization_ties_and_floor(self):
        a=np.array([.5,1.5,2.5,3.5,-.5,-1.5,-2.5,-3.5,127],dtype=np.float32)
        q,scale,_=activation_quant(a)
        self.assertEqual(scale,1)
        np.testing.assert_array_equal(q,[0,2,2,4,0,-2,-2,-4,127])
        q,_,dequant=activation_quant(np.array([1e-8,-1e-8,0],dtype=np.float32))
        np.testing.assert_array_equal(q,[0,0,0])
        coeff,shift=shared_exponent(dequant)
        np.testing.assert_array_equal(coeff,[0,0,0]); self.assertEqual(shift,0)
        with self.assertRaises(ValueError): activation_quant([np.inf,0])
        with self.assertRaises(ValueError): shared_exponent(bf16([1,2**-9]))

    def test_shared_exponent_across_bf16_scales(self):
        q=np.arange(-128,128,dtype=np.float32)
        for exponent in range(110,255):
            for fraction in range(128):
                maximum=bf16_float(np.uint16(exponent*128+fraction))
                scale=(np.float32(1)/np.maximum(maximum,np.float32(1e-5)))*np.float32(127)
                with np.errstate(over='ignore'): values=bf16(q/scale)
                finite=values[np.isfinite(values)]
                coeff,shift=shared_exponent(finite)
                np.testing.assert_array_equal(np.ldexp(coeff.astype(np.float32),shift),finite)

    @unittest.skipUnless(importlib.util.find_spec('torch'),'Install reference requirements for the PyTorch oracle')
    def test_pinned_activation_oracle(self):
        import torch
        from tools.reference_oracle import definitions
        ns=definitions()
        rng=np.random.default_rng(127)
        for exponent in [-20,-3,0,3,20]:
            a=bf16(np.ldexp(rng.normal(size=2560).astype(np.float32),exponent))
            reference=ns['ActQuant'].apply(torch.from_numpy(a).to(torch.bfloat16)).float().numpy()
            _,_,actual=activation_quant(a)
            np.testing.assert_array_equal(bf16_bits(actual),bf16_bits(reference))


if __name__=='__main__':
    unittest.main()
