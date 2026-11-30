"""Unit tests for the prescaling logic. Run from the chart directory:

    python3 -m unittest discover -s tests
"""

import sys
import unittest
from datetime import datetime, timedelta, timezone
from datetime import time as dtime
from pathlib import Path
from zoneinfo import ZoneInfo

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "files"))

import exporter as ex  # noqa: E402

LISBON = ZoneInfo("Europe/Lisbon")
ANN = {ex.ANN_MIN: "6", ex.ANN_START: "19:30", ex.ANN_END: "23:30"}


def hpa(name="web", ns="demo", annotations=None):
    return {
        "metadata": {"name": name, "namespace": ns, "annotations": annotations},
        "spec": {"scaleTargetRef": {"kind": "Deployment", "name": name}},
    }


def at(hh, mm, tz=LISBON, day=10):
    return datetime(2026, 12, day, hh, mm, tzinfo=tz)


class Window(unittest.TestCase):
    def test_same_day(self):
        s, e = dtime(19, 30), dtime(23, 30)
        self.assertFalse(ex.in_window(dtime(19, 29), s, e))
        self.assertTrue(ex.in_window(dtime(19, 30), s, e))
        self.assertTrue(ex.in_window(dtime(23, 29, 59), s, e))
        self.assertFalse(ex.in_window(dtime(23, 30), s, e))

    def test_crosses_midnight(self):
        s, e = dtime(22, 0), dtime(1, 0)
        self.assertTrue(ex.in_window(dtime(23, 0), s, e))
        self.assertTrue(ex.in_window(dtime(0, 30), s, e))
        self.assertFalse(ex.in_window(dtime(1, 0), s, e))
        self.assertFalse(ex.in_window(dtime(12, 0), s, e))

    def test_clock_formats(self):
        self.assertEqual(ex.parse_clock("19:30"), dtime(19, 30))
        self.assertEqual(ex.parse_clock("19:30:15"), dtime(19, 30, 15))
        with self.assertRaises(ValueError):
            ex.parse_clock("7pm")


class Annotations(unittest.TestCase):
    def test_not_subscribed(self):
        self.assertIsNone(ex.parse_annotations({}))

    def test_partial_is_error(self):
        with self.assertRaises(ValueError):
            ex.parse_annotations({ex.ANN_MIN: "3"})

    def test_bad_min(self):
        with self.assertRaises(ValueError):
            ex.parse_annotations({**ANN, ex.ANN_MIN: "0"})
        with self.assertRaises(ValueError):
            ex.parse_annotations({**ANN, ex.ANN_MIN: "lots"})


class Required(unittest.TestCase):
    cfg = ex.parse_annotations(ANN)

    def test_outside_window(self):
        self.assertEqual(ex.required_replicas(self.cfg, at(12, 0), None), 0)

    def test_inside_window(self):
        self.assertEqual(ex.required_replicas(self.cfg, at(20, 0), None), 6)

    def test_event_applies_outside_window_and_rounds_up(self):
        self.assertEqual(ex.required_replicas(self.cfg, at(15, 0), 2.5), 15)


class Events(unittest.TestCase):
    RAW = """[
      {"name": "final", "start": "2026-12-10T19:00:00+00:00", "end": "2026-12-10T23:00:00+00:00", "multiplier": 3},
      {"name": "semi",  "start": "2026-12-10T20:00:00+00:00", "end": "2026-12-10T21:00:00+00:00", "multiplier": 2}
    ]"""

    def test_highest_multiplier_wins(self):
        events = ex.parse_events(self.RAW)
        now = datetime(2026, 12, 10, 20, 30, tzinfo=timezone.utc)
        body = ex.render_metrics([hpa(annotations=ANN)], events, now, LISBON, True, True)
        self.assertIn('prescaling_min_replicas{hpa_namespace="demo",hpa_name="web",'
                      'target_kind="Deployment",target_name="web"} 18', body)
        self.assertIn("prescaling_event_multiplier 3", body)
        self.assertIn('prescaling_event_active{event="semi"} 1', body)

    def test_naive_datetime_rejected(self):
        with self.assertRaises(ValueError):
            ex.parse_events('[{"name":"x","start":"2026-12-10T19:00:00","end":"2026-12-10T20:00:00","multiplier":2}]')

    def test_end_before_start_rejected(self):
        with self.assertRaises(ValueError):
            ex.parse_events('[{"name":"x","start":"2026-12-10T20:00:00Z","end":"2026-12-10T19:00:00Z","multiplier":2}]')


class Render(unittest.TestCase):
    def test_uses_configured_timezone(self):
        # 19:45 UTC on 10 Dec is 19:45 in Lisbon (WET), inside the window
        now = datetime(2026, 12, 10, 19, 45, tzinfo=timezone.utc)
        body = ex.render_metrics([hpa(annotations=ANN)], [], now, LISBON, True, True)
        self.assertIn("} 6\n", body)
        # ...but 19:45 UTC is 20:45 in Paris, and 19:45 in Paris is 18:45 UTC
        body = ex.render_metrics([hpa(annotations=ANN)], [], now - timedelta(hours=1),
                                 ZoneInfo("Europe/Paris"), True, True)
        self.assertIn("} 6\n", body)

    def test_unsubscribed_hpa_not_exported_and_bad_one_flagged(self):
        now = datetime(2026, 12, 10, 12, 0, tzinfo=timezone.utc)
        hpas = [hpa("plain", annotations=None), hpa("broken", annotations={ex.ANN_MIN: "x"})]
        body = ex.render_metrics(hpas, [], now, LISBON, True, True)
        self.assertNotIn('hpa_name="plain"', body)
        self.assertIn('prescaling_annotation_error{hpa_namespace="demo",hpa_name="broken"} 1', body)

    def test_label_escaping(self):
        self.assertEqual(ex._labels(a='x"y\\z'), '{a="x\\"y\\\\z"}')


if __name__ == "__main__":
    unittest.main()
