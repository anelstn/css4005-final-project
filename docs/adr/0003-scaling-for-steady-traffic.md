# ADR-0003: scaling policy for a steady traffic pattern

**Status:** accepted · **Variant:** `traffic_pattern = steady`, `hpa_cpu_target = 70`, `alert_cpu_pct = 70`

## Context
Steady traffic means a predictable baseline with slow changes; flapping is the main risk.

## Decision
* **Pods:** HPA `campus-jobs`, CPU target **70 %**, min 2 / max 8, scale-up ≤ 2 pods/min,
  scale-down 1 pod/min after a **300 s** stabilisation window.
* **Nodes:** one ASG **target-tracking** policy on `ASGAverageCPUUtilization` = **60 %** (a modest
  target just below the 70 % alarm, so nodes are added before the alarm fires), min 2 / max 4.
  No scheduled actions (those are for `scheduled-peaks`), no step scaling (for `spiky`).
* Pod requests 100m/128Mi make the HPA percentage meaningful and let the scheduler fill nodes.

## Consequences
* (+) Calm behaviour, no oscillation; the CPU alarm at 70 % means "scaling is not keeping up".
* (−) Slower reaction to sudden spikes (accepted for this pattern); node scale-out takes ~3–4
  min (boot + k3s join).