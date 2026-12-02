"""Prescaling exporter.

Publishes, for every HorizontalPodAutoscaler carrying the prescaling
annotations, the minimum number of replicas it must run *right now*:

    prescaling_min_replicas{hpa_namespace, hpa_name, target_kind, target_name}

The value is 0 outside the HPA's daily window, the annotated minimum inside
it, and the minimum times the highest active event multiplier while a
special event is running. Prometheus scrapes this, prometheus-adapter serves
it on external.metrics.k8s.io, and the HPA consumes it as an External metric
with `target: {type: AverageValue, averageValue: "1"}`, which makes
desiredReplicas equal the metric value. The HPA takes the max across its
metrics, so 0 never scales anything down; CPU and other metrics still apply.

HPA annotations (times are HH:MM or HH:MM:SS in PRESCALING_TIMEZONE; a window
whose end is before its start crosses midnight):

    prescaling.platform-lab.io/min-replicas: "6"
    prescaling.platform-lab.io/start: "19:30"
    prescaling.platform-lab.io/end: "23:30"

Special events come from a JSON file (a mounted ConfigMap, re-read on every
scrape):

    [{"name": "cup-final", "start": "2026-12-18T19:00:00+01:00",
      "end": "2026-12-18T23:30:00+01:00", "multiplier": 3}]

While an event is active, every prescaling HPA gets
ceil(min-replicas * multiplier), whether or not it is inside its daily window.

Standard library only; the container image adds tzdata for zoneinfo.
"""

from __future__ import annotations

import json
import logging
import math
import os
import ssl
import sys
import threading
import time
import urllib.parse
import urllib.request
from dataclasses import dataclass
from datetime import datetime, timezone
from datetime import time as dtime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from zoneinfo import ZoneInfo

ANNOTATION_PREFIX = os.environ.get("PRESCALING_ANNOTATION_PREFIX", "prescaling.platform-lab.io")
ANN_MIN = f"{ANNOTATION_PREFIX}/min-replicas"
ANN_START = f"{ANNOTATION_PREFIX}/start"
ANN_END = f"{ANNOTATION_PREFIX}/end"

SA_DIR = "/var/run/secrets/kubernetes.io/serviceaccount"
# Serve the last good HPA list for this long if the API server is unreachable,
# so a short API blip doesn't drop the metric (and stall prescaling).
HPA_CACHE_MAX_AGE = float(os.environ.get("PRESCALING_HPA_CACHE_MAX_AGE", "300"))

log = logging.getLogger("prescaling-exporter")


# ---------------------------------------------------------------------------
# Pure logic (unit-tested)
# ---------------------------------------------------------------------------

def parse_clock(value: str) -> dtime:
    for fmt in ("%H:%M:%S", "%H:%M"):
        try:
            return datetime.strptime(value.strip(), fmt).time()
        except ValueError:
            pass
    raise ValueError(f"invalid time {value!r}, expected HH:MM or HH:MM:SS")


def in_window(now: dtime, start: dtime, end: dtime) -> bool:
    """[start, end) on a 24h clock; end < start means the window crosses midnight."""
    if start == end:
        raise ValueError("start and end must differ")
    if start < end:
        return start <= now < end
    return now >= start or now < end


@dataclass(frozen=True)
class Event:
    name: str
    start: datetime
    end: datetime
    multiplier: float

    def active(self, now: datetime) -> bool:
        return self.start <= now < self.end


def parse_events(raw: str) -> list[Event]:
    events = []
    for item in json.loads(raw or "[]"):
        start = datetime.fromisoformat(item["start"])
        end = datetime.fromisoformat(item["end"])
        if start.tzinfo is None or end.tzinfo is None:
            raise ValueError(f"event {item.get('name')!r}: start/end need a UTC offset")
        if end <= start:
            raise ValueError(f"event {item.get('name')!r}: end must be after start")
        multiplier = float(item["multiplier"])
        if multiplier <= 0:
            raise ValueError(f"event {item.get('name')!r}: multiplier must be > 0")
        events.append(Event(str(item["name"]), start, end, multiplier))
    return events


def active_events(events: list[Event], now: datetime) -> list[Event]:
    return [e for e in events if e.active(now)]


@dataclass(frozen=True)
class Prescaling:
    min_replicas: int
    start: dtime
    end: dtime


def parse_annotations(annotations: dict[str, str]) -> Prescaling | None:
    """None if the HPA isn't subscribed; ValueError if it is but misconfigured."""
    keys = (ANN_MIN, ANN_START, ANN_END)
    present = [k for k in keys if k in annotations]
    if not present:
        return None
    if len(present) != len(keys):
        missing = sorted(set(keys) - set(present))
        raise ValueError(f"missing annotations: {', '.join(missing)}")
    min_replicas = int(annotations[ANN_MIN])
    if min_replicas < 1:
        raise ValueError(f"{ANN_MIN} must be >= 1")
    start, end = parse_clock(annotations[ANN_START]), parse_clock(annotations[ANN_END])
    if start == end:
        raise ValueError("start and end must differ")
    return Prescaling(min_replicas, start, end)


def required_replicas(cfg: Prescaling, now_local: datetime, multiplier: float | None) -> int:
    """multiplier is None when no special event is active."""
    if multiplier is not None:
        return math.ceil(cfg.min_replicas * multiplier)
    if in_window(now_local.time(), cfg.start, cfg.end):
        return cfg.min_replicas
    return 0


def _escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace("\n", "\\n").replace('"', '\\"')


def _labels(**labels: str) -> str:
    return "{" + ",".join(f'{k}="{_escape(v)}"' for k, v in labels.items()) + "}"


def render_metrics(hpas: list[dict], events: list[Event], now: datetime, tz,
                   api_up: bool, events_ok: bool) -> str:
    now_local = now.astimezone(tz)
    running = active_events(events, now)
    multiplier = max((e.multiplier for e in running), default=None)

    out = [
        "# HELP prescaling_min_replicas Replicas an HPA must run now because of prescaling (0 = none).",
        "# TYPE prescaling_min_replicas gauge",
    ]
    errors = []
    for hpa in hpas:
        meta, spec = hpa.get("metadata", {}), hpa.get("spec", {})
        ns, name = meta.get("namespace", ""), meta.get("name", "")
        try:
            cfg = parse_annotations(meta.get("annotations") or {})
        except ValueError as exc:
            log.warning("hpa %s/%s: %s", ns, name, exc)
            errors.append((ns, name))
            continue
        if cfg is None:
            continue
        target = spec.get("scaleTargetRef", {})
        value = required_replicas(cfg, now_local, multiplier)
        out.append("prescaling_min_replicas" + _labels(
            hpa_namespace=ns, hpa_name=name,
            target_kind=target.get("kind", ""), target_name=target.get("name", ""),
        ) + f" {value}")

    out += [
        "# HELP prescaling_annotation_error 1 if an HPA has invalid prescaling annotations.",
        "# TYPE prescaling_annotation_error gauge",
    ]
    out += ["prescaling_annotation_error" + _labels(hpa_namespace=ns, hpa_name=n) + " 1"
            for ns, n in errors]

    out += [
        "# HELP prescaling_event_multiplier Highest multiplier among active special events (1 = none).",
        "# TYPE prescaling_event_multiplier gauge",
        f"prescaling_event_multiplier {multiplier if multiplier is not None else 1}",
        "# HELP prescaling_event_active 1 for each special event running now.",
        "# TYPE prescaling_event_active gauge",
    ]
    out += ["prescaling_event_active" + _labels(event=e.name) + " 1" for e in running]

    out += [
        "# HELP prescaling_kubernetes_api_up 1 if the last HPA list from the API server succeeded.",
        "# TYPE prescaling_kubernetes_api_up gauge",
        f"prescaling_kubernetes_api_up {int(api_up)}",
        "# HELP prescaling_events_file_valid 1 if the special events file parsed.",
        "# TYPE prescaling_events_file_valid gauge",
        f"prescaling_events_file_valid {int(events_ok)}",
    ]
    return "\n".join(out) + "\n"


# ---------------------------------------------------------------------------
# I/O: Kubernetes API, events file, HTTP server
# ---------------------------------------------------------------------------

class KubeClient:
    def __init__(self) -> None:
        host = os.environ["KUBERNETES_SERVICE_HOST"]
        port = os.environ.get("KUBERNETES_SERVICE_PORT", "443")
        self.base = f"https://{host}:{port}"
        self.ssl = ssl.create_default_context(cafile=f"{SA_DIR}/ca.crt")

    def _get(self, path: str) -> dict:
        # Re-read the token each call: projected tokens are rotated on disk.
        with open(f"{SA_DIR}/token") as f:
            token = f.read().strip()
        req = urllib.request.Request(self.base + path, headers={
            "Authorization": f"Bearer {token}", "Accept": "application/json"})
        with urllib.request.urlopen(req, context=self.ssl, timeout=10) as resp:
            return json.load(resp)

    def list_hpas(self) -> list[dict]:
        items, cont = [], ""
        while True:
            query = urllib.parse.urlencode({"limit": 500, **({"continue": cont} if cont else {})})
            page = self._get(f"/apis/autoscaling/v2/horizontalpodautoscalers?{query}")
            items += page.get("items", [])
            cont = page.get("metadata", {}).get("continue", "")
            if not cont:
                return items


class State:
    def __init__(self, kube: KubeClient, events_file: str, tz) -> None:
        self.kube, self.events_file, self.tz = kube, events_file, tz
        self.lock = threading.Lock()
        self.hpas: list[dict] = []
        self.hpas_at = 0.0

    def _hpas(self) -> tuple[list[dict], bool]:
        try:
            hpas = self.kube.list_hpas()
        except Exception as exc:  # noqa: BLE001 - any failure falls back to cache
            log.error("listing HPAs failed: %s", exc)
            with self.lock:
                if time.monotonic() - self.hpas_at > HPA_CACHE_MAX_AGE:
                    raise RuntimeError("HPA list unavailable and cache expired") from exc
                return self.hpas, False
        with self.lock:
            self.hpas, self.hpas_at = hpas, time.monotonic()
        return hpas, True

    def _events(self) -> tuple[list[Event], bool]:
        try:
            with open(self.events_file) as f:
                return parse_events(f.read()), True
        except FileNotFoundError:
            return [], True
        except (ValueError, KeyError, TypeError) as exc:
            # Fail open: a typo in the events file must not disable daily prescaling.
            log.error("events file %s invalid, ignoring it: %s", self.events_file, exc)
            return [], False

    def metrics(self) -> str:
        hpas, api_up = self._hpas()
        events, events_ok = self._events()
        return render_metrics(hpas, events, datetime.now(timezone.utc), self.tz, api_up, events_ok)


def make_handler(state: State):
    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):  # noqa: N802 - http.server API
            if self.path == "/healthz":
                return self._send(200, "ok\n", "text/plain")
            if self.path != "/metrics":
                return self._send(404, "not found\n", "text/plain")
            try:
                body = state.metrics()
            except Exception as exc:  # noqa: BLE001
                log.error("scrape failed: %s", exc)
                return self._send(503, f"{exc}\n", "text/plain")
            self._send(200, body, "text/plain; version=0.0.4")

        def _send(self, code: int, body: str, ctype: str) -> None:
            data = body.encode()
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, fmt, *args):  # quiet access logs
            log.debug(fmt, *args)

    return Handler


def load_timezone(name: str):
    if name.upper() == "UTC":
        return timezone.utc
    return ZoneInfo(name)


def main() -> None:
    logging.basicConfig(level=os.environ.get("LOG_LEVEL", "INFO"),
                        format="%(asctime)s %(levelname)s %(message)s", stream=sys.stdout)
    tz_name = os.environ.get("PRESCALING_TIMEZONE", "UTC")
    tz = load_timezone(tz_name)
    port = int(os.environ.get("PORT", "9100"))
    events_file = os.environ.get("PRESCALING_EVENTS_FILE", "/etc/prescaling/events.json")
    state = State(KubeClient(), events_file, tz)
    log.info("listening on :%d, timezone %s, annotation prefix %s", port, tz_name, ANNOTATION_PREFIX)
    ThreadingHTTPServer(("", port), make_handler(state)).serve_forever()


if __name__ == "__main__":
    main()
