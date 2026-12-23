"""The generators' account guard approves nothing without a local name."""
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from tools import ultra_accounts


class UltraAccountTests(unittest.TestCase):
    def test_only_a_local_name_is_approved(self):
        with tempfile.TemporaryDirectory(prefix='abrams accounts ') as folder:
            file = Path(folder) / 'accounts.json'
            with patch.object(ultra_accounts, 'FILE', file):
                self.assertEqual(ultra_accounts.approved('api'), ultra_accounts.NONE)
                for text in ('', '[]', '"api"', '{}', '{"api": " "}', '{"api": 1}', '{"vertex": "two"}'):
                    file.write_text(text, encoding='utf-8')
                    with self.subTest(text=text):
                        self.assertEqual(ultra_accounts.approved('api'), ultra_accounts.NONE)
                file.write_text(json.dumps({'api': 'one', 'vertex': 'two'}), encoding='utf-8')
                self.assertEqual([ultra_accounts.approved(k) for k in ('api', 'vertex')], ['one', 'two'])
        # No Keychain entry or gcloud login is named like this.
        self.assertIn(' ', ultra_accounts.NONE)


if __name__ == '__main__':
    unittest.main()
