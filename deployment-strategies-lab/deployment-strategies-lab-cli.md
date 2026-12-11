# Deployment Strategies Lab (CLI only, WSL Ubuntu)

Paste each block into a WSL bash shell. All files are created with heredocs. Multi-region is a local simulation only.

## 0. Setup (run in every new shell)

### What is happening

- `export` saves the paths as variables. They last only for the current shell.
- `mkdir -p` with `{a,b,c}` creates all lab folders at once.
- The last line confirms Docker, kind and kubectl respond.
- `cat > file <<'EOF'` writes text to a file as is. Unquoted `<<EOF` fills in variables such as `$color`.

### Commands

```bash
export REPO="/mnt/c/Users/mimra/Downloads/Managed-Cloud-Infrastructure"
export LAB="$REPO/deployment-strategies-lab"
export EV="$LAB/evidence"
mkdir -p "$LAB"/{blue-green,canary,recreate,feature-flags,multi-region}/app "$EV"

docker info >/dev/null && kind version && kubectl version --client
```

Testing note: `kubectl port-forward service/...` pins to ONE Pod. It will not show a Service selector switch or a canary split. Labs 2, 3 and 5 therefore test from a `client` Pod inside the cluster.

---

## Lab 2: Blue-Green

### What is happening

1. The loop builds two images, blue (v1) and green (v2), and loads them into the kind cluster, which cannot see local Docker images by itself.
2. Each Deployment keeps 2 Pods running, labelled with `app` and `version`.
3. The `production` Service sends traffic only to Pods matching its selector, first `version: blue`. Green runs idle.
4. The `client` Pod runs `curl` from inside the cluster.
5. **Test:** patching the selector moves traffic to green, then back. No rebuild or restart.

```
client -> Service "production" -> blue Pods (2)
                                  green Pods (2)  idle
```

Trade-off: quick cutover and rollback, but double the Pods.

### Commands

```bash
cd "$LAB/blue-green"

cat > app/Dockerfile <<'EOF'
FROM nginx:1.27-alpine
COPY index.html /usr/share/nginx/html/index.html
EOF

kind create cluster --name blue-green-lab

for c in blue:1 green:2; do
  color=${c%:*}; ver=${c#*:}
  echo "<h1>${color^} environment - version $ver</h1>" > app/index.html
  docker build -t blue-green-app:$color ./app
  kind load docker-image blue-green-app:$color --name blue-green-lab

  cat > $color.yaml <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $color
spec:
  replicas: 2
  selector:
    matchLabels: {app: blue-green, version: $color}
  template:
    metadata:
      labels: {app: blue-green, version: $color}
    spec:
      containers:
        - name: web
          image: blue-green-app:$color
          imagePullPolicy: IfNotPresent
          ports:
            - containerPort: 80
EOF
done

cat > service.yaml <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: production
spec:
  selector: {app: blue-green, version: blue}
  ports:
    - port: 80
      targetPort: 80
EOF

kubectl apply -f blue.yaml -f green.yaml -f service.yaml
kubectl rollout status deployment/blue
kubectl rollout status deployment/green
kubectl run client --image=nginx:1.27-alpine
kubectl wait --for=condition=Ready pod/client --timeout=120s
```

Quick test:

```bash
kubectl get pods                                      # all Running, RESTARTS 0
kubectl exec client -- curl -s http://production      # expect Blue, version 1

kubectl patch service production -p '{"spec":{"selector":{"version":"green"}}}'
sleep 3
kubectl exec client -- curl -s http://production      # expect Green, version 2

kubectl patch service production -p '{"spec":{"selector":{"version":"blue"}}}'
sleep 3
kubectl exec client -- curl -s http://production      # expect Blue again
```

Pass: output goes Blue, Green, Blue with no Pod restarts.

Switch and roll back, saving evidence:

```bash
{
  echo "--- before"; kubectl exec client -- curl -s http://production

  kubectl patch service production -p '{"spec":{"selector":{"version":"green"}}}'
  sleep 3
  echo "--- after switch"; kubectl exec client -- curl -s http://production

  kubectl patch service production -p '{"spec":{"selector":{"version":"blue"}}}'
  sleep 3
  echo "--- after rollback"; kubectl exec client -- curl -s http://production

  kubectl get deploy,pods,endpointslices -o wide
} 2>&1 | tee "$EV/blue-green.txt"
```

### In production

**Example:** a payments API release on AKS, or App Service deployment slots (deploy to staging, warm up, swap).

- Smoke-test green on a separate preview Service before switching.
- Both versions share the database, so keep schema changes backward compatible (expand first, remove later).
- Keep blue running until green has proven stable, then scale it down to save cost.
- Plan for in-flight requests, long-lived connections and sessions at cutover.

Cleanup:

```bash
kind delete cluster --name blue-green-lab
```

---

## Lab 3: Canary

### What is happening

1. The loop builds stable (9 replicas) and canary (1 replica).
2. The Service selects only `app: canary-app`, so it includes both sets of Pods.
3. Traffic is spread across all 10 Pods, so about 1 request in 10 reaches the canary.
4. `hit` sends 100 requests and `sort | uniq -c` counts each version.
5. **Test:** changing replica counts changes the share: about 10%, about 25%, 100%, then back to 0%.

Trade-off: simple, but the split is approximate and tied to Pod count.

### Commands

```bash
cd "$LAB/canary"

cat > app/Dockerfile <<'EOF'
FROM nginx:1.27-alpine
COPY index.html /usr/share/nginx/html/index.html
EOF

kind create cluster --name canary-lab

for c in stable:1:9 canary:2:1; do
  IFS=: read -r track ver replicas <<< "$c"
  echo "<h1>${track^} version $ver</h1>" > app/index.html
  docker build -t canary-app:$track ./app
  kind load docker-image canary-app:$track --name canary-lab

  cat > $track.yaml <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $track
spec:
  replicas: $replicas
  selector:
    matchLabels: {app: canary-app, track: $track}
  template:
    metadata:
      labels: {app: canary-app, track: $track}
    spec:
      containers:
        - name: web
          image: canary-app:$track
          imagePullPolicy: IfNotPresent
          ports:
            - containerPort: 80
EOF
done

cat > service.yaml <<'EOF'
apiVersion: v1
kind: Service
metadata:
  name: canary-production
spec:
  selector: {app: canary-app}
  ports:
    - port: 80
      targetPort: 80
EOF

kubectl apply -f stable.yaml -f canary.yaml -f service.yaml
kubectl rollout status deployment/stable
kubectl rollout status deployment/canary
kubectl run client --image=nginx:1.27-alpine
kubectl wait --for=condition=Ready pod/client --timeout=120s

hit() {
  sleep 5
  echo "--- $1"
  kubectl exec client -- sh -c 'for i in $(seq 100); do curl -s http://canary-production; done' | sort | uniq -c
}
```

Increase, promote, roll back (new capacity comes up before old is removed):

```bash
{
  hit "about 10% canary"

  kubectl scale deployment/canary --replicas=3
  kubectl rollout status deployment/canary
  hit "about 25% canary"

  kubectl scale deployment/canary --replicas=10
  kubectl rollout status deployment/canary
  kubectl scale deployment/stable --replicas=0
  hit "promoted"

  kubectl scale deployment/stable --replicas=10
  kubectl rollout status deployment/stable
  kubectl scale deployment/canary --replicas=0
  hit "rolled back"

  kubectl get deploy,pods -o wide
} 2>&1 | tee "$EV/canary.txt"
```

Expected (counts per 100 requests vary):

| Step | Stable v1 | Canary v2 |
|---|---|---|
| about 10% canary | ~90 | ~10 |
| about 25% canary | ~75 | ~25 |
| promoted | 0 | 100 |
| rolled back | 100 | 0 |

### In production

**Example:** a new checkout service gets 5%, then 25%, 50% and 100% of traffic, using Argo Rollouts or Flagger.

- Use weighted routing (Gateway API or a service mesh), not replica ratios.
- Define abort thresholds up front, such as error rate and p95 latency, and roll back automatically.
- Compare canary with stable over the same period, with enough traffic to mean something.
- Keep users on one version if mixing versions would break their session.

Cleanup:

```bash
kind delete cluster --name canary-lab
```

---

## Lab 4: Recreate

### What is happening

1. Both images are built up front. The Deployment starts on v1 with 3 Pods.
2. `strategy: Recreate` tells Kubernetes to remove all old Pods before starting new ones.
3. `kubectl get pods -w &` records Pod changes in the background; `kill $WATCH` stops it.
4. **Test:** `set image` moves to v2 and `rollout undo` returns to v1. Both cause a short outage.

Trade-off: versions never overlap, but there is downtime.

### Commands

```bash
cd "$LAB/recreate"

cat > app/Dockerfile <<'EOF'
FROM nginx:1.27-alpine
COPY index.html /usr/share/nginx/html/index.html
EOF

kind create cluster --name recreate-lab

for v in 1 2; do
  echo "<h1>Recreate version $v</h1>" > app/index.html
  docker build -t recreate-app:v$v ./app
  kind load docker-image recreate-app:v$v --name recreate-lab
done

cat > deployment.yaml <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: recreate-app
spec:
  replicas: 3
  strategy:
    type: Recreate
  selector:
    matchLabels: {app: recreate-app}
  template:
    metadata:
      labels: {app: recreate-app}
    spec:
      containers:
        - name: web
          image: recreate-app:v1
          imagePullPolicy: IfNotPresent
          ports:
            - containerPort: 80
EOF

kubectl apply -f deployment.yaml
kubectl rollout status deployment/recreate-app
```

Update and roll back, recording Pod events:

```bash
kubectl get pods -l app=recreate-app -w > "$EV/recreate-watch.txt" &
WATCH=$!

{
  kubectl set image deployment/recreate-app web=recreate-app:v2
  kubectl rollout status deployment/recreate-app
  kubectl exec deploy/recreate-app -- curl -s http://localhost

  kubectl rollout undo deployment/recreate-app
  kubectl rollout status deployment/recreate-app
  kubectl exec deploy/recreate-app -- curl -s http://localhost
} 2>&1 | tee "$EV/recreate.txt"

kill $WATCH
cat "$EV/recreate-watch.txt"
```

Pass: curl shows version 2 after the update and version 1 after the undo. In the watch output, old Pods stop before new ones start.

### In production

**Example:** a single-instance batch worker or legacy app where two versions must not write at once.

- Agree a maintenance window and tell users.
- Pre-pull large images to shorten the outage.
- Test the rollback: `rollout undo` restores the Pod spec, not database changes.

Cleanup:

```bash
kind delete cluster --name recreate-lab
```

---

## Lab 5: Feature Flags

### What is happening

1. A small Node server reads `NEW_FEATURE` at startup and reports it at `/config`.
2. The same image is used whether the flag is on or off.
3. **Test:** `kubectl set env` changes the value, Kubernetes replaces the Pods, and `curl` shows the new state.

Trade-off: release is separate from build, but an environment variable still needs a Pod rollout. Flag services avoid that.

### Commands

```bash
cd "$LAB/feature-flags"

cat > app/index.html <<'EOF'
<!doctype html>
<html>
<body>
  <h1>Application is running</h1>
  <p id="feature">Checking feature flag...</p>
  <script>
    fetch('/config')
      .then(r => r.json())
      .then(c => {
        document.getElementById('feature').textContent =
          c.newFeature ? 'New feature is enabled' : 'New feature is disabled';
      });
  </script>
</body>
</html>
EOF

cat > app/server.js <<'EOF'
const http = require('http');
const fs = require('fs');
const enabled = process.env.NEW_FEATURE === 'true';

http.createServer((req, res) => {
  if (req.url === '/config') {
    res.writeHead(200, {'Content-Type': 'application/json'});
    res.end(JSON.stringify({newFeature: enabled}));
    return;
  }
  res.writeHead(200, {'Content-Type': 'text/html'});
  res.end(fs.readFileSync('/app/index.html'));
}).listen(3000, '0.0.0.0');
EOF

cat > app/Dockerfile <<'EOF'
FROM node:22-alpine
WORKDIR /app
COPY server.js index.html ./
EXPOSE 3000
CMD ["node", "server.js"]
EOF

cat > deployment.yaml <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: feature-flags-app
spec:
  replicas: 2
  selector:
    matchLabels: {app: feature-flags-app}
  template:
    metadata:
      labels: {app: feature-flags-app}
    spec:
      containers:
        - name: app
          image: feature-flags-app:v1
          imagePullPolicy: IfNotPresent
          env:
            - name: NEW_FEATURE
              value: "false"
          ports:
            - containerPort: 3000
---
apiVersion: v1
kind: Service
metadata:
  name: feature-flags-app
spec:
  selector: {app: feature-flags-app}
  ports:
    - port: 80
      targetPort: 3000
EOF

docker build -t feature-flags-app:v1 ./app
kind create cluster --name feature-flags-lab
kind load docker-image feature-flags-app:v1 --name feature-flags-lab
kubectl apply -f deployment.yaml
kubectl rollout status deployment/feature-flags-app
kubectl run client --image=nginx:1.27-alpine
kubectl wait --for=condition=Ready pod/client --timeout=120s
```

Toggle:

```bash
{
  for flag in false true false; do
    kubectl set env deployment/feature-flags-app NEW_FEATURE=$flag
    kubectl rollout status deployment/feature-flags-app
    sleep 5
    echo "--- flag=$flag"
    kubectl exec client -- curl -s http://feature-flags-app/config; echo
  done
  kubectl get deploy,pods -o wide
} 2>&1 | tee "$EV/feature-flags.txt"
```

Optional browser view (Ctrl+C to stop):

```bash
kubectl port-forward service/feature-flags-app 8080:80
# second terminal: explorer.exe http://localhost:8080
```

Pass: `/config` returns `{"newFeature":false}`, then `true`, then `false`, using the same image throughout.

### In production

**Example:** ship a new search page switched off, then enable it for staff, then 10% of users, using Azure App Configuration feature flags.

- Give each flag an owner and removal date.
- Define the safe default if the flag service is unreachable.
- Audit who changed a flag, and when.
- Test both on and off paths in CI.

Cleanup:

```bash
kind delete cluster --name feature-flags-lab
```

---

## Lab 6: Multi-Region (simulated)

### What is happening

1. The loop creates two separate clusters, one per "region", each with its own page and 2 Pods.
2. `--context` picks which cluster `kubectl` talks to.
3. Port-forwards expose region A on 8081 and region B on 8082, in the background.
4. **Test:** scaling region A to 0 breaks A while B keeps answering.

Trade-off: the regions fail independently, but nothing redirects users automatically.

### Commands

```bash
cd "$LAB/multi-region"

cat > app/index.html <<'EOF'
<!doctype html>
<html>
<body>
  <h1>Regional application</h1>
  <p>Region: REGION_NAME</p>
</body>
</html>
EOF

cat > app/Dockerfile <<'EOF'
FROM nginx:1.27-alpine
ARG REGION_NAME=unknown
COPY index.html /usr/share/nginx/html/index.html
RUN sed -i "s/REGION_NAME/${REGION_NAME}/g" /usr/share/nginx/html/index.html
EOF

for r in region-a region-b; do
  kind create cluster --name $r
  docker build --build-arg REGION_NAME=$r -t regional-app:$r ./app
  kind load docker-image regional-app:$r --name $r

  cat > $r.yaml <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: regional-app
spec:
  replicas: 2
  selector:
    matchLabels: {app: regional-app}
  template:
    metadata:
      labels: {app: regional-app}
    spec:
      containers:
        - name: web
          image: regional-app:$r
          imagePullPolicy: IfNotPresent
          ports:
            - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: regional-app
spec:
  selector: {app: regional-app}
  ports:
    - port: 80
      targetPort: 80
EOF

  kubectl --context kind-$r apply -f $r.yaml
  kubectl --context kind-$r rollout status deployment/regional-app
done
```

Test, then fail region A:

```bash
kubectl --context kind-region-a port-forward service/regional-app 8081:80 >/tmp/pf-a.log 2>&1 &
PF_A=$!
kubectl --context kind-region-b port-forward service/regional-app 8082:80 >/tmp/pf-b.log 2>&1 &
PF_B=$!
sleep 3

{
  echo "--- both up"
  curl -s http://localhost:8081
  curl -s http://localhost:8082

  kubectl --context kind-region-a scale deployment/regional-app --replicas=0
  sleep 10

  echo "--- region A down"
  kubectl --context kind-region-a get pods
  curl -sS --max-time 5 http://localhost:8081 || echo "region A unavailable"
  kubectl --context kind-region-b get pods
  curl -s http://localhost:8082
} 2>&1 | tee "$EV/multi-region.txt"

kill $PF_A $PF_B 2>/dev/null
```

Nothing redirects region A clients to region B. In Azure that is Front Door (HTTP reverse proxy with health probes) or Traffic Manager (DNS-based). Data replication, database failover, session state, RTO and RPO are designed separately.

Pass: both regions answer with their own name. After the scale-down, region A is unavailable and region B still answers.

### In production

**Example:** Azure Front Door in front of AKS clusters in Australia East and Australia Southeast.

- Choose active-active or active-passive from the RTO and RPO.
- Replicate data (e.g. SQL failover groups or Cosmos DB multi-region) and decide who triggers failover.
- Deploy both regions from the same Terraform and pipeline, one region at a time.
- Make sure one region can carry the full load, and run failover drills.

Cleanup:

```bash
kind delete cluster --name region-a
kind delete cluster --name region-b
```

---

## Portfolio README

```bash
cat > "$LAB/README.md" <<'EOF'
# Deployment Strategies Lab

Local demonstration of Kubernetes release strategies using kind.

## Prerequisites
WSL Ubuntu, Docker Desktop, kubectl, kind.

## Run and clean up
Each folder holds the manifests for one strategy. Create a kind cluster, build and
load the image, `kubectl apply`, then `kind delete cluster` when done.

## Strategy comparison
| Strategy | Mechanism | Benefit | Trade-off |
|---|---|---|---|
| Rolling | Replace Pods gradually | Controlled update | Versions overlap |
| Blue-green | Switch Service selector | Fast cutover and rollback | Duplicate capacity |
| Canary | Shift replica ratio | Limits blast radius | Approximate split, needs metrics |
| Recreate | Stop old, start new | No version overlap | Downtime |
| Feature flags | Toggle by configuration | Release separate from deploy | Flag lifecycle |
| Multi-region | Independent regional stacks | Regional resilience | Data and ops complexity |

## Evidence
See `evidence/`.

## Limitations
Replica ratios are not exact weighted routing. Two local kind clusters do not
prove geographic resilience, and no global routing is implemented.
The environment-variable flag triggers a Pod rollout.
EOF

ls -R "$LAB"
```

---

## Production checklist (all strategies)

- Deploy through CI/CD with approvals, not from a laptop.
- Use immutable image tags or digests from a private registry such as ACR.
- Set readiness probes, resource requests and limits, and a PodDisruptionBudget.
- Have monitoring and a written rollback step before releasing.

These labs omit most of this to stay small.
