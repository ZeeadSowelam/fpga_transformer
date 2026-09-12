"""Exercise the actual C transport parser/output protocol against a mock UIO."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class TokenTransportTest(unittest.TestCase):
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


if __name__ == '__main__':
    unittest.main()
