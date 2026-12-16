// k6 load test for the "steady" traffic pattern: a long flat baseline, one sustained
// plateau (scale-out of pods, then nodes) and back to baseline (slow scale-in).
//   docker run --rm -i -e BASE_URL=https://<alb-dns> grafana/k6 run - < loadtest/steady.js
import http from "k6/http";
import { check } from "k6";

const BASE = __ENV.BASE_URL;

export const options = {
  insecureSkipTLSVerify: true, // self-signed ALB certificate (ADR-0004)
  scenarios: {
    steady: {
      executor: "ramping-arrival-rate",
      startRate: 20, timeUnit: "1s", preAllocatedVUs: 50, maxVUs: 300,
      stages: [
        { target: 20, duration: "5m" },   // baseline
        { target: 150, duration: "2m" },  // ramp to plateau
        { target: 150, duration: "12m" }, // sustained plateau -> HPA (70%) + ASG (60%)
        { target: 20, duration: "2m" },
        { target: 20, duration: "10m" },  // back to baseline -> scale-in
      ],
    },
  },
  thresholds: { http_req_failed: ["rate<0.01"], http_req_duration: ["p(95)<1000"] },
};

export default function () {
  const r = Math.random();
  let res;
  if (r < 0.7) res = http.get(`${BASE}/api/items?limit=20`, { tags: { name: "list" } });
  else if (r < 0.9) res = http.get(`${BASE}/`, { tags: { name: "home" } });
  else res = http.post(`${BASE}/api/items`,
    JSON.stringify({ title: `Campus job #${__ITER}`, description: "Library assistant, 10 h/week" }),
    { headers: { "content-type": "application/json" }, tags: { name: "create" } });
  check(res, { "2xx": (x) => x.status >= 200 && x.status < 300 });
}