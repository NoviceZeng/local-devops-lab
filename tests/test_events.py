import importlib.util
import pathlib
import unittest

path = pathlib.Path(__file__).resolve().parents[1] / "cloud/lambda/common.py"
spec = importlib.util.spec_from_file_location("common", path)
common = importlib.util.module_from_spec(spec)
spec.loader.exec_module(common)


class EventTests(unittest.TestCase):
    def test_digest_and_utc_date_are_stable(self):
        raw = '{"domain":"local-devops-lab.local","client_ip":"192.0.2.1","occurred_at":"2026-01-01T01:00:00+02:00"}'
        event, digest, date = common.parse_event(raw)

        self.assertEqual(event["domain"], "local-devops-lab.local")
        self.assertEqual(digest, common.parse_event(raw)[1])
        self.assertEqual(date, "2025/12/31")

    def test_rejects_invalid_events(self):
        invalid_events = (
            "[]",
            "{}",
            '{"domain":"local-devops-lab.local","client_ip":"invalid","occurred_at":"2026-01-01T00:00:00Z"}',
            '{"domain":"local-devops-lab.local","client_ip":"192.0.2.1","occurred_at":"2026-01-01T00:00:00"}',
        )

        for raw in invalid_events:
            with self.subTest(raw=raw), self.assertRaises((TypeError, ValueError)):
                common.parse_event(raw)
