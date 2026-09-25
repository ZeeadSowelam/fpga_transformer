"""Exercise the actual C transport parser/output protocol against a mock UIO."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class TokenTransportTest(unittest.TestCase):
    def test_irq_timeout_override_is_finite_and_strict(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / 'transport'
            subprocess.run(['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-o', str(binary),
                            str(ROOT/'ps/token_transport.c'), str(ROOT/'tests/token_transport_mock.c')], check=True)
            import os
            environment = dict(os.environ, MOCK_IRQ_TIMEOUT_MS='28800000')
            result = subprocess.run([str(binary), '--irq-timeout-ms', '28800000'],
                                    input='generate 1 1 10\nquit\n', env=environment,
                                    text=True, capture_output=True, timeout=5, check=True)
            self.assertEqual(json.loads(result.stdout.splitlines()[0])['event'], 'ready')
            for value in ('0', '999', '+1000', '1000x', '86400001'):
                rejected = subprocess.run([str(binary), '--irq-timeout-ms', value], input='',
                                          text=True, capture_output=True, timeout=5)
                self.assertNotEqual(rejected.returncode, 0, value)

    def test_protocol_and_rejected_inputs(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / 'transport'
            subprocess.run(['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-o', str(binary),
                            str(ROOT/'ps/token_transport.c'), str(ROOT/'tests/token_transport_mock.c')], check=True)
            commands = ['clear', 'generate 0 1 10', 'generate 2 1 128256', 'generate 2 2 10',
                        'generate 2 1 10 garbage', 'generate -1 1 10', 'generate 4294967296 1 10',
                        'generate 2 3 10 11 12', 'generate 1 0', 'quit']
            result = subprocess.run([str(binary)], input='\n'.join(commands)+'\n', text=True,
                                    capture_output=True, timeout=5, check=True)
            events = [json.loads(line) for line in result.stdout.splitlines()]
            self.assertEqual(events[0]['event'], 'ready')
            self.assertEqual(len([e for e in events if e['event']=='error']), 6)
            self.assertEqual([e['id'] for e in events if e['event']=='token'], [1000, 1001, 1002])
            completed = [e for e in events if e['event']=='done']
            self.assertEqual([e['append_position'] for e in completed], [5, 6])
            self.assertEqual([e['kv_prefix'] for e in completed], [4, 5])
            self.assertTrue(all(e['clock_hz'] == 100000000 and e['last_head_cycles'] == 22500000 for e in completed))
            self.assertEqual(events[-1]['event'], 'cleared')

    def test_full_context_stops_and_requires_clear(self):
        with tempfile.TemporaryDirectory() as directory:
            binary = Path(directory) / 'transport'
            subprocess.run(['cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-o', str(binary),
                            str(ROOT/'ps/token_transport.c'), str(ROOT/'tests/token_transport_mock.c')], check=True)
            commands = ['clear',
                        'generate 1 4096 '+ ' '.join(['10']*4096),
                        'generate 2 4095 '+ ' '.join(['10']*4095),
                        'generate 1 0', 'generate 1 1 10',
                        'clear', 'generate 1 1 10', 'quit']
            result = subprocess.run([str(binary)], input='\n'.join(commands)+'\n', text=True,
                                    capture_output=True, timeout=5, check=True)
            events = [json.loads(line) for line in result.stdout.splitlines()]
            self.assertEqual(len([e for e in events if e['event']=='error']), 3)
            completed = [e for e in events if e['event']=='done']
            self.assertEqual(len(completed), 2)
            full, recovered = completed
            self.assertEqual((full['reason'], full['generated_count'], full['append_position'],
                              full['processing_position'], full['kv_prefix']), (3, 1, 4096, 4095, 4095))
            self.assertEqual((recovered['reason'], recovered['append_position'],
                              recovered['processing_position'], recovered['kv_prefix']), (2, 2, 1, 1))
            self.assertEqual([e['id'] for e in events if e['event']=='token'], [1000, 1001])
            self.assertEqual(events[-1]['event'], 'cleared')


if __name__ == '__main__':
    unittest.main()
