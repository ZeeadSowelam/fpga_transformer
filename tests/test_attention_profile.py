"""Validate counter units and reject results unsuitable for performance claims."""
import unittest
from tools.attention_profile import summarize


class AttentionProfileTest(unittest.TestCase):
    def result(self):
        return dict(passed=True,boot_id='test-only',clock_hz=100000000,records=[
            dict(fixture='fixture.bin',tokens=1,position=0,in_place=False,errors=0,
                 cycles=1000,read_beats=48,write_beats=16,read_wait=100)])

    def test_units(self):
        row=summarize(self.result())['records'][0]
        self.assertAlmostEqual(row['accelerator_seconds'],.00001)
        self.assertEqual(row['read_bytes'],768)
        self.assertEqual(row['write_bytes'],256)
        self.assertAlmostEqual(row['read_MB_per_second'],76.8)
        self.assertAlmostEqual(row['read_transfer_cycle_fraction'],.048)
        self.assertAlmostEqual(row['outstanding_without_rvalid_cycle_fraction'],.1)

    def test_expected_error_cases_excluded(self):
        result=self.result()
        result['records'].append(dict(fixture='nonfinite.bin',errors=4))
        report=summarize(result)
        self.assertEqual(report['excluded_error_fixtures'],['nonfinite.bin'])
        self.assertEqual(len(report['records']),1)

    def test_incomplete_or_inconsistent_results_rejected(self):
        result=self.result();result['passed']=False
        with self.assertRaises(ValueError):summarize(result)
        for field,value in [('cycles',0),('read_beats',47),('read_wait',1001),('position',1)]:
            result=self.result();result['records'][0][field]=value
            with self.subTest(field=field),self.assertRaises(ValueError):summarize(result)


if __name__=='__main__':unittest.main()
