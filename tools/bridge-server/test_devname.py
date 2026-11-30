import unittest

import bridge_server as server


class DeviceNameClean(unittest.TestCase):
    def test_accepts_plain_names(self):
        self.assertEqual(server.device_name_clean('DELL-ORIENTOS'), 'DELL-ORIENTOS')
        self.assertEqual(server.device_name_clean('USB-1a2b3c4d'), 'USB-1a2b3c4d')

    def test_rejects_bad_names(self):
        for bad in ('', ' ', '-x', 'x-', 'a b', 'a;b', 'a=b', 'x' * 32, 'ä'):
            self.assertEqual(server.device_name_clean(bad), '', bad)


if __name__ == '__main__':
    unittest.main()
