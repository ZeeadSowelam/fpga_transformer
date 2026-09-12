import copy
import itertools
import json
import unittest

import numpy as np

from tools.model_spec import ROOT, config, layout, validate_header, layer_constants, LAYER_TENSORS
from tools.pack_model import repack_ternary, unpack_hardware


class ModelContractTest(unittest.TestCase):
    def test_layer_addresses_match_every_manifest_tensor(self):
        cfg=config(); memory=layout(); constants=layer_constants(cfg,memory)
        tensors={t['name']:t for t in memory['tensors']}
        for layer in range(30):
            for label,suffix in LAYER_TENSORS.items():
                address=constants['LAYER0_OFFSET']+layer*constants['LAYER_STRIDE_BYTES']+constants[label+'_OFFSET']
                self.assertEqual(address,tensors[f'model.layers.{layer}.'+suffix]['offset'])
        self.assertEqual(constants['EMBEDDING_OFFSET'],tensors['model.embed_tokens.weight']['offset'])
        self.assertEqual(constants['FINAL_NORM_OFFSET'],tensors['model.norm.weight']['offset'])

    def test_layer_layout_rejects_offset_shape_or_format_drift(self):
        for field,value in [('offset',1),('shape',[1]),('format','int8'),('bytes',16)]:
            bad=layout()
            tensor=next(t for t in bad['tensors'] if t['name']=='model.layers.29.self_attn.q_proj.weight')
            tensor[field]=value
            with self.subTest(field=field),self.assertRaises(ValueError):
                layer_constants(config(),bad)

    def test_actual_checkpoint_inventory(self):
        header = json.loads((ROOT / 'model/checkpoint_header.json').read_text())
        self.assertEqual(validate_header(header, config()), 1178562980)
        for mutation in ['shape', 'dtype', 'data_offsets']:
            bad = copy.deepcopy(header)
            bad['model.embed_tokens.weight'][mutation] = None
            with self.assertRaises((ValueError, TypeError)):
                validate_header(bad, config())

    def test_memory_capacity_and_kv(self):
        mem = layout()
        self.assertEqual(len(mem['tensors']), 542)
        self.assertEqual(mem['kv_cache']['bytes'], 314572800)
        self.assertLess(mem['used_bytes'], 2**31)
        previous_end = 4096
        for tensor in mem['tensors']:
            self.assertEqual(tensor['offset'] % 4096, 0)
            self.assertGreaterEqual(tensor['offset'], previous_end)
            previous_end = tensor['offset'] + tensor['bytes']
        self.assertLessEqual(previous_end, mem['kv_cache']['offset'])
        # Tied LM head must not consume a second 656 MB tensor.
        self.assertEqual(mem['aliases']['lm_head.weight'], 'model.embed_tokens.weight')

    def test_all_ternary_byte_encodings_and_row_order(self):
        # Independent scalar encoder, including all 3**4 legal lane patterns.
        groups = list(itertools.product(range(3), repeat=4))
        original = np.array(groups * 4, dtype=np.uint8)
        quarter = len(original) // 4
        source = np.zeros((quarter, 4), dtype=np.uint8)
        for row in range(len(original)):
            for col in range(4):
                source[row % quarter, col] |= int(original[row, col]) << (2 * (row // quarter))
        packed = repack_ternary(source)
        for row, group in enumerate(original):
            self.assertEqual(int(packed[row, 0]), sum(int(v) << (2*i) for i, v in enumerate(group)))
        np.testing.assert_array_equal(unpack_hardware(packed), original.astype(np.int8) - 1)

    def test_bad_ternary_code(self):
        for plane in range(4):
            data = np.zeros((1, 4), dtype=np.uint8)
            data[0, 2] = 3 << (2 * plane)
            with self.assertRaisesRegex(ValueError, 'Reserved'):
                repack_ternary(data)


if __name__ == '__main__':
    unittest.main()
