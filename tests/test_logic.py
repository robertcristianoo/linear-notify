import datetime as dt
import importlib.machinery
import importlib.util
import os
import unittest

_path = os.path.join(os.path.dirname(__file__), "..", "linear-notify")
_loader = importlib.machinery.SourceFileLoader("linear_notify", _path)
_spec = importlib.util.spec_from_loader("linear_notify", _loader)
ln = importlib.util.module_from_spec(_spec)
_loader.exec_module(ln)

CFG = {"extra_off_days": ["2026-12-24"]}


class HolidayTests(unittest.TestCase):
    def test_easter(self):
        self.assertEqual(ln.easter(2025), dt.date(2025, 4, 20))
        self.assertEqual(ln.easter(2026), dt.date(2026, 4, 5))

    def test_good_friday_is_holiday(self):
        self.assertIn(dt.date(2026, 4, 3), ln.national_holidays(2026))

    def test_fixed_holidays(self):
        h = ln.national_holidays(2026)
        for d in [(1, 1), (4, 21), (5, 1), (9, 7), (10, 12), (11, 2), (11, 15), (11, 20), (12, 25)]:
            self.assertIn(dt.date(2026, *d), h)

    def test_carnival_is_not_holiday(self):
        self.assertNotIn(ln.easter(2026) - dt.timedelta(days=47), ln.national_holidays(2026))


class OffDayTests(unittest.TestCase):
    def test_weekend(self):
        self.assertEqual(ln.is_off_day(dt.date(2026, 12, 12), CFG), "fim de semana")

    def test_holiday(self):
        self.assertEqual(ln.is_off_day(dt.date(2026, 12, 25), CFG), "feriado nacional")

    def test_extra_off_day(self):
        self.assertEqual(ln.is_off_day(dt.date(2026, 12, 24), CFG), "dia off (config)")

    def test_business_day(self):
        self.assertIsNone(ln.is_off_day(dt.date(2026, 12, 9), CFG))


class HelperTests(unittest.TestCase):
    def test_parse_hm(self):
        self.assertEqual(ln.parse_hm("17:30"), dt.time(17, 30))

    def test_is_review_by_type_and_url(self):
        self.assertTrue(ln.is_review({"type": "pullRequestReviewRequested", "url": ""}))
        self.assertTrue(ln.is_review({"type": "x", "url": "https://linear.app/acme/review/abc"}))
        self.assertFalse(ln.is_review({"type": "issueNewComment", "url": "https://linear.app/acme/issue/A-1"}))

    def test_describe_and_summary(self):
        n = {"type": "issueNewComment", "title": "Fix A-1", "subtitle": "Ana commented",
             "url": "https://linear.app/acme/issue/A-1", "inboxUrl": ""}
        title, body, url = ln.describe(n)
        self.assertIn("Fix A-1", title)
        self.assertEqual(body, "Ana commented")
        self.assertEqual(url, "https://linear.app/acme/issue/A-1")
        r = {"type": "pullRequestReviewRequested", "url": ""}
        self.assertEqual(ln.summary([n, r, r]), "2 review(s), 1 no inbox")


if __name__ == "__main__":
    unittest.main()
