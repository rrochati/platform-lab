# Prescaling

Reactive autoscaling (HPA + Karpenter) needs 1–6 minutes to add capacity:
metrics lag, HPA sync, node launch, pod startup. That is too slow for a
predictable spike such as an important kick-off. Prescaling raises an HPA's floor
before the spike, the way an app prepares for its predictable peak.

```
HPA annotations ─┐
                 ├─> prescaling-exporter ─> Prometheus ─> prometheus-adapter ─> HPA (External metric)
prescaling_events┘   prescaling_min_replicas              external.metrics.k8s.io
```

- **Daily window** per HPA, as annotations (times in `prescaling_timezone`;
  `end` before `start` crosses midnight):

  ```yaml
  metadata:
    annotations:
      prescaling.platform-lab.io/min-replicas: "6"
      prescaling.platform-lab.io/start: "19:30"
      prescaling.platform-lab.io/end: "23:30"
  ```

- **External metric** on the same HPA. `hpa_name` must be the HPA's own name:

  ```yaml
  - type: External
    external:
      metric:
        name: prescaling_min_replicas
        selector: { matchLabels: { hpa_name: web } }
      target: { type: AverageValue, averageValue: "1" }
  ```

  With `AverageValue: 1`, desiredReplicas equals the metric. The exporter
  publishes 0 outside the window, `min-replicas` inside it. The HPA takes
  the max across metrics, so CPU scaling works as before, and 0 never scales
  anything down. (The media app's original toggles the metric between 10 and 11
  against a target of 10, which grows about 10% per HPA sync; publishing the
  floor directly reaches it in one step.)

- **Special events** multiply every floor, inside or outside the daily
  window, while they run. The highest multiplier wins when events overlap.
  Set them in the cluster's `platform/terragrunt.hcl` and apply that unit.
  The exporter re-reads them from a ConfigMap, so they take effect in 1–2
  minutes without a restart:

  ```hcl
  prescaling_events = [
    { name = "cup-final", start = "2026-12-18T19:00:00Z", end = "2026-12-18T23:30:00Z", multiplier = 3 },
  ]
  ```

**How the floor combines with CPU.** At any moment the HPA runs
`max(CPU recommendation, floor)`, capped at `maxReplicas`. Only the floor
changes:

| Mode | Floor (`web`, `min-replicas: "6"`) |
|---|---|
| Outside the daily window | 0, so CPU decides alone |
| Inside the daily window | `min-replicas` = 6 |
| Special event running | `ceil(min-replicas × multiplier)`, e.g. `ceil(6 × 3)` = 18 |

The multiplier applies to the annotation's `min-replicas`, never to the CPU
recommendation. Multiplying CPU would amplify noise; the floor stays a fixed,
predictable number. CPU keeps working on top of it. During the event above:

| Traffic | CPU wants | Floor | Replicas |
|---|---|---|---|
| Still low | 4 | 18 | 18 |
| Bigger than expected | 20 | 18 | 20 |

If the app already runs above the floor when a window or event starts (say 10
replicas at 19:30), nothing changes: prescaling only raises the floor, it
never scales an app down. `ceil` rounds up (`ceil(6 × 1.2)` = 8) because
missing a replica costs more than an extra one.

**How an event reaches the exporter.**

1. Edit `prescaling_events` in
   `live/lab/us-east-1/dev/clusters/media-app/platform/terragrunt.hcl` and run
   `terragrunt apply` in that directory.
2. Helm updates the `prescaling-events` ConfigMap in `monitoring`. This is the
   only object that changes.
3. The kubelet refreshes the mounted file `/etc/prescaling/events.json`
   (up to ~1 minute). The pod does not restart.
4. The exporter re-reads the file on every scrape. If the file is invalid, it
   ignores the events and keeps the daily windows working.

**Lead time.** Start a window before the expected peak by at least
Prometheus scrape (15 s) + adapter/HPA sync (~30 s) + Karpenter node launch
(~1 min) + pod startup.

**Failure modes.** If the exporter or Prometheus is down, the metric goes
missing; the HPA then keeps scaling up on CPU but never scales down, so
capacity is held, not lost. A bad events file is ignored (daily prescaling
continues). Bad annotations on an HPA show up as
`prescaling_annotation_error{hpa_namespace,hpa_name}` and in the exporter log.

## Try it

```bash
# platform/terragrunt.hcl: enable_karpenter = true, enable_prescaling = true
# cluster.hcl:              dedicated_system_nodes = true
cd live/lab/us-east-1/dev && terragrunt run-all apply
cd - && kubectl apply -k manifests/prescaling-demo

# Open a window that starts now (times in prescaling_timezone)
kubectl -n demo annotate hpa web --overwrite \
  prescaling.platform-lab.io/start="$(TZ=Europe/Lisbon date +%H:%M)" \
  prescaling.platform-lab.io/end="$(TZ=Europe/Lisbon date -v+30M +%H:%M)"

kubectl get --raw "/apis/external.metrics.k8s.io/v1beta1/namespaces/demo/prescaling_min_replicas?labelSelector=hpa_name%3Dweb"
kubectl -n demo get hpa web -w     # replicas 2 -> 6 within ~1 minute
kubectl get nodeclaims             # Karpenter adding capacity
```

Exporter metrics directly:

```bash
kubectl -n monitoring port-forward svc/prescaling-exporter 9100 &
curl -s localhost:9100/metrics | grep -v '^#'
```

Exporter unit tests and a local image build:

```bash
cd apps/prescaling-exporter
python3 -m unittest discover -s tests
docker build -t prescaling-exporter:dev .
```

The exporter's code, tests and Dockerfile live in `apps/prescaling-exporter`;
its Helm chart in `modules/prescaling/charts/prescaling-exporter`. See
[releases.md](releases.md) for how a new image is published.

## Looking back at a window

Kubernetes keeps events (the HPA's `SuccessfulRescale`) for about an hour,
so a window you check later is read from Prometheus and CloudWatch instead.
Prometheus, kube-state-metrics, the adapter and the exporter run on the
on-demand system node (`run_on_system_nodes`), so a Spot interruption or a
Karpenter consolidation doesn't wipe the history. Prometheus keeps 2 days,
but has no volume, so a restart of its pod still does.

**Graph: Prometheus UI.**

```bash
kubectl -n monitoring port-forward svc/prometheus-server 9090:80
# open http://localhost:9090/query, set the range (e.g. 3h), "Graph" tab
```

| Query | Shows |
|---|---|
| `prescaling_min_replicas{hpa_name="web"}` | the floor the exporter asks for (0 outside the window) |
| `kube_horizontalpodautoscaler_status_desired_replicas{horizontalpodautoscaler="web"}` | what the HPA decided |
| `kube_horizontalpodautoscaler_status_current_replicas{horizontalpodautoscaler="web"}` | replicas it had |
| `kube_deployment_status_replicas_available{deployment="web"}` | replicas Ready (lags while nodes launch) |
| `prescaling_event_multiplier` | 1, or the multiplier of the active event |
| `count(kube_node_info)` | nodes in the cluster (Karpenter scaling) |

Put the first two on one graph to see the floor rise and the HPA follow,
and the scale-down stabilization after it drops.

**Logs: CloudWatch Logs** (with `enable_fluent_bit`). Container logs go to
`/aws/eks/<cluster>/containers`, one stream per pod (`pod-...`). Karpenter's
node launches and removals, in Logs Insights:

```
fields @timestamp, message, NodeClaim.name, `instance-type`, `capacity-type`
| filter @logStream like /karpenter/
| filter @message like /launched nodeclaim|registered nodeclaim|disrupting|deleted node/
| sort @timestamp asc
```

Karpenter logs JSON, so Logs Insights gets its fields (`message`, `level`,
`instance-type`...) directly; filtering on `@message` works for any pod.

The exporter's log, for configuration errors (an invalid events file, an
HPA annotation it couldn't parse):

```
fields @timestamp, @message
| filter @logStream like /prescaling-exporter/
| sort @timestamp asc
```
