"""Reject head measurements whose traffic disagrees with the advertised firmware."""
import copy
import unittest

from tools.board_head import validate_result


class HeadResultTests(unittest.TestCase):
    fixtures = [{'selected_token': 17, 'selected_logit': 0x4620}]

    def result(self, capabilities):
        return dict(passed=True, errors=0, compared_logits=128256,
                    capabilities=capabilities, records=[
            dict(fixture=0, capture=capture, status=2, errors=0,
                 selected_token=17, selected_logit=0x4620, cycles=20000000,
                 read_beats=41042560 if capabilities & 16384 else 41042240,
                 write_beats=16032 if capture else 0)
            for capture in (True, False)])

    def test_single_and_parallel_traffic(self):
        for capabilities in (0x1fff, 0x3fff, 0x7fff):
            with self.subTest(capabilities=capabilities):
                result = self.result(capabilities)
                self.assertTrue(validate_result(result, self.fixtures))
                result['records'][1]['read_beats'] += 320
                self.assertFalse(validate_result(result, self.fixtures))

    def test_capability_must_match_traffic(self):
        result = self.result(0x7fff)
        result['capabilities'] = 0x3fff
        self.assertFalse(validate_result(result, self.fixtures))
        for capabilities in (None, '32767', -1, 0, True):
            result['capabilities'] = capabilities
            self.assertFalse(validate_result(result, self.fixtures))

    def test_explicit_wider_head_contract(self):
        for ports in (3, 4):
            result = self.result(0x7fff)
            for record in result['records']:
                record['read_beats'] = (128256 + ports) * 320
            self.assertTrue(validate_result(result, self.fixtures, head_ports=ports))
            self.assertFalse(validate_result(result, self.fixtures))
            self.assertFalse(validate_result(result, self.fixtures, head_ports=5-ports))
            result['records'][0]['write_beats'] -= 1
            self.assertFalse(validate_result(result, self.fixtures, head_ports=ports))
        for ports in (True, 0, 5, '3'):
            self.assertFalse(validate_result(self.result(0x7fff), self.fixtures, head_ports=ports))
        self.assertFalse(validate_result(self.result(0x3fff), self.fixtures, head_ports=3))

    def test_fault_selection_and_capture_are_still_checked(self):
        result = self.result(0x7fff)
        for field, value in [('selected_token', 18), ('errors', 2),
                             ('status', 10), ('write_beats', 0)]:
            bad = copy.deepcopy(result)
            bad['records'][0][field] = value
            self.assertFalse(validate_result(bad, self.fixtures))

    def test_decoder_prefix_and_cycles(self):
        result = self.result(0x7fff)
        for record in result['records']:
            record.update(kv_prefix=5, decoder_cycles=10000000)
        self.assertTrue(validate_result(result, self.fixtures, 5))
        result['records'][1]['kv_prefix'] = 4
        self.assertFalse(validate_result(result, self.fixtures, 5))


if __name__ == '__main__':
    unittest.main()
