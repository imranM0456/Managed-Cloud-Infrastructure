# Deployment Strategies Lab (CLI only, WSL Ubuntu)
 
Paste each block into a WSL bash shell. All files are created with heredocs. Multi-region is a local simulation only.
 
## 0. Setup (run in every new shell)
 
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
 
Switch and roll back:
 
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
 
Cleanup:
 
```bash
kind delete cluster --name blue-green-lab
```
 
---
 
## Lab 3: Canary
 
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
 
Cleanup:
 
```bash
kind delete cluster --name canary-lab
```
 
---
 
## Lab 4: Recreate
 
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
 
Cleanup:
 
```bash
kind delete cluster --name recreate-lab
```
 
---
 
## Lab 5: Feature Flags
 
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
 
Cleanup:
 
```bash
kind delete cluster --name feature-flags-lab
```
 
---
 
## Lab 6: Multi-Region (simulated)
 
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
 