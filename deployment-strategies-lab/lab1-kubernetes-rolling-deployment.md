# Lab 1 --- Kubernetes Rolling Deployment

## Objective

Demonstrate a zero-downtime-style rolling update of a containerised
application from version 1 to version 2 on a local Kubernetes cluster.

You will practise:

-   Docker image builds
-   Kubernetes Deployments and ReplicaSets
-   Rolling update strategy
-   Readiness probes
-   `maxSurge` and `maxUnavailable`
-   Watching an update happen
-   Deliberately deploying a bad version and rolling back

**Environment:** Windows 11, Docker Desktop, PowerShell, `kubectl`, and
`kind` (Kubernetes IN Docker).

**Cost:** Local-only; no Azure resources are created.

> A rolling update aims to keep the application available, but this lab
> does not prove production-grade zero downtime under every failure
> condition. The readiness probe and rollout settings help control when
> new Pods receive traffic.

------------------------------------------------------------------------

## 1. Check Docker on Windows

Open **PowerShell** (not Command Prompt) and run these checks.

### 1.1 Is Docker installed?

``` powershell
docker --version
```

Expected: a Docker version is displayed.

If PowerShell says `docker` is not recognised, install or repair Docker
Desktop before continuing.

### 1.2 Is the Docker engine running?

``` powershell
docker info
```

Expected: Docker client and server information is displayed.

If it reports that it cannot connect to the Docker daemon: 1. Start
Docker Desktop from the Windows Start menu. 2. Wait until Docker Desktop
reports that the engine is running. 3. Run `docker info` again.

### 1.3 Check that containers can run

``` powershell
docker run --rm hello-world
```

Expected: a `Hello from Docker!` message.

### 1.4 Check Kubernetes tools

``` powershell
kubectl version --client
kind version
```

If either command is not recognised, install the missing tool in
PowerShell:

``` powershell
winget install Kubernetes.kubectl
winget install Kubernetes.kind
```

Close and reopen PowerShell after installation, then check the versions
again.

------------------------------------------------------------------------

## 2. Create the lab directory

Use the existing repository location:

``` powershell
cd "$env:USERPROFILE\Downloads\Managed-Cloud-Infrastructure"
```

If your repository is in a different location, change the path above.

Create the lab structure:

``` powershell
New-Item -ItemType Directory -Force -Path `
  "deployment-strategies-lab\rolling\app" | Out-Null

New-Item -ItemType Directory -Force -Path `
  "deployment-strategies-lab\rolling\kubernetes" | Out-Null

cd "deployment-strategies-lab\rolling"
```

The lab will have this structure:

``` text
rolling/
├── app/
│   ├── Dockerfile
│   └── index.html
└── kubernetes/
    └── deployment.yaml
```

------------------------------------------------------------------------

## 3. Create application version 1

Create `app\index.html`:

``` powershell
@'
<!DOCTYPE html>
<html>
<head><title>Rolling Deployment Lab</title></head>
<body style="font-family: Arial; text-align: center; margin-top: 100px;">
  <h1>Application Version 1</h1>
  <p>Served by Kubernetes.</p>
</body>
</html>
'@ | Set-Content -Encoding utf8 .\app\index.html
```

Create `app\Dockerfile`:

``` powershell
@'
FROM nginx:1.27-alpine
COPY index.html /usr/share/nginx/html/index.html
'@ | Set-Content -Encoding ascii .\app\Dockerfile
```

Build the first image:

``` powershell
docker build -t rolling-app:v1 .\app
```

------------------------------------------------------------------------

## 4. Create a local Kubernetes cluster

Create a `kind` cluster:

``` powershell
kind create cluster --name rolling-lab
```

Confirm that the cluster is reachable:

``` powershell
kubectl cluster-info
kubectl get nodes
```

Expected: one node with status `Ready`.

Load the locally built image into the cluster:

``` powershell
kind load docker-image rolling-app:v1 --name rolling-lab
```

This is necessary because the local Kubernetes node does not
automatically have images built in Docker Desktop's image store.

------------------------------------------------------------------------

## 5. Deploy version 1

Create `kubernetes\deployment.yaml`:

``` powershell
@'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: rolling-app
  labels:
    app: rolling-app
spec:
  replicas: 3
  revisionHistoryLimit: 5
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxSurge: 1
      maxUnavailable: 0
  selector:
    matchLabels:
      app: rolling-app
  template:
    metadata:
      labels:
        app: rolling-app
    spec:
      containers:
        - name: web
          image: rolling-app:v1
          imagePullPolicy: IfNotPresent
          ports:
            - name: http
              containerPort: 80
          readinessProbe:
            httpGet:
              path: /
              port: http
            initialDelaySeconds: 2
            periodSeconds: 3
'@ | Set-Content -Encoding ascii .\kubernetes\deployment.yaml
```

Apply the Deployment:

``` powershell
kubectl apply -f .\kubernetes\deployment.yaml
```

Wait for all three replicas:

``` powershell
kubectl rollout status deployment/rolling-app
kubectl get pods -l app=rolling-app
```

Expected: three Pods in `Running` status and ready.

### 5.1 Create a Service

Expose the Pods inside the cluster using a ClusterIP Service:

``` powershell
kubectl expose deployment rolling-app `
  --name rolling-app `
  --port 80 `
  --target-port 80
```

Forward a local port to the Service:

``` powershell
kubectl port-forward service/rolling-app 8080:80
```

Keep this PowerShell window open.

Open a second PowerShell window and test:

``` powershell
Invoke-WebRequest http://localhost:8080
```

Or open `http://localhost:8080` in your browser.

Expected: **Application Version 1**.

------------------------------------------------------------------------

## 6. Understand the rolling update settings

The Deployment uses:

``` yaml
replicas: 3
maxSurge: 1
maxUnavailable: 0
```

Meaning:

  -----------------------------------------------------------------------
  Setting                             Meaning
  ----------------------------------- -----------------------------------
  `replicas: 3`                       Kubernetes aims to keep three ready
                                      replicas

  `maxSurge: 1`                       Kubernetes may temporarily create
                                      one extra Pod

  `maxUnavailable: 0`                 Kubernetes should not intentionally
                                      reduce the available replicas below
                                      the desired count during the
                                      rollout
  -----------------------------------------------------------------------

With these settings, Kubernetes can create a new Pod, wait for its
readiness probe to pass, and then remove an old Pod.

The readiness probe matters: a Pod that is running but not ready should
not receive Service traffic.

------------------------------------------------------------------------

## 7. Build application version 2

Replace the application page:

``` powershell
@'
<!DOCTYPE html>
<html>
<head><title>Rolling Deployment Lab</title></head>
<body style="font-family: Arial; text-align: center; margin-top: 100px;">
  <h1>Application Version 2</h1>
  <p>Rolling update completed.</p>
</body>
</html>
'@ | Set-Content -Encoding utf8 .\app\index.html
```

Build version 2:

``` powershell
docker build -t rolling-app:v2 .\app
```

Load it into the local Kubernetes cluster:

``` powershell
kind load docker-image rolling-app:v2 --name rolling-lab
```

------------------------------------------------------------------------

## 8. Perform the rolling update

Update the Deployment image:

``` powershell
kubectl set image deployment/rolling-app web=rolling-app:v2
```

Watch the rollout:

``` powershell
kubectl rollout status deployment/rolling-app
```

In another PowerShell window, observe the Pods while the rollout
happens:

``` powershell
kubectl get pods -l app=rolling-app -w
```

You may need to run the watch command before starting the update to see
every transition. Press `Ctrl+C` to stop watching.

Check the Deployment:

``` powershell
kubectl get deployment rolling-app
kubectl get replicasets
kubectl rollout history deployment/rolling-app
```

Refresh `http://localhost:8080`.

Expected: **Application Version 2**.

### What happened?

1.  Kubernetes created a new ReplicaSet for version 2.
2.  It created a new Pod.
3.  The readiness probe checked the new Pod.
4.  Once ready, Kubernetes removed an old Pod.
5.  It repeated this until all three replicas used version 2.

------------------------------------------------------------------------

## 9. Simulate a bad release

This exercise demonstrates why readiness checks and rollback matter.

Change the Deployment to use a deliberately invalid image tag:

``` powershell
kubectl set image deployment/rolling-app web=rolling-app:does-not-exist
```

Watch the rollout:

``` powershell
kubectl rollout status deployment/rolling-app --timeout=45s
```

The rollout should fail to complete because Kubernetes cannot pull the
image.

Inspect the Pods and events:

``` powershell
kubectl get pods -l app=rolling-app
kubectl describe deployment rolling-app
kubectl get events --sort-by=.metadata.creationTimestamp
```

Look for `ImagePullBackOff` or `ErrImagePull`.

**Important:** this demonstrates an image-pull failure, not a
readiness-probe failure. Kubernetes may keep the existing available
replicas while the new version cannot start.

------------------------------------------------------------------------

## 10. Roll back to the previous version

Run:

``` powershell
kubectl rollout undo deployment/rolling-app
```

Wait for recovery:

``` powershell
kubectl rollout status deployment/rolling-app
```

Check the image:

``` powershell
kubectl get deployment rolling-app -o jsonpath="{.spec.template.spec.containers[0].image}"
```

Expected: `rolling-app:v2`.

Refresh `http://localhost:8080`. Version 2 should be served again.

Review rollout history:

``` powershell
kubectl rollout history deployment/rolling-app
```

------------------------------------------------------------------------

## 11. Optional: scale the application

Scale from three replicas to five:

``` powershell
kubectl scale deployment/rolling-app --replicas=5
kubectl get pods -l app=rolling-app
```

Return to three replicas:

``` powershell
kubectl scale deployment/rolling-app --replicas=3
```

This demonstrates scaling separately from changing the application
version.

------------------------------------------------------------------------

## 12. Troubleshooting

### Docker engine unavailable

Start Docker Desktop and wait for the engine to finish starting. Then
run:

``` powershell
docker info
```

### `kind` cannot create the cluster

Check Docker first:

``` powershell
docker info
```

Then retry:

``` powershell
kind create cluster --name rolling-lab
```

### Pod stuck in `ImagePullBackOff`

Check that the image was loaded into the cluster:

``` powershell
kind load docker-image rolling-app:v2 --name rolling-lab
```

For the deliberate bad-image exercise, `ImagePullBackOff` is expected.

### Port 8080 is already in use

Use another local port:

``` powershell
kubectl port-forward service/rolling-app 8081:80
```

Then open `http://localhost:8081`.

### Rollout does not complete

Inspect:

``` powershell
kubectl get pods -l app=rolling-app
kubectl describe deployment rolling-app
kubectl get events --sort-by=.metadata.creationTimestamp
```

------------------------------------------------------------------------

## 13. Clean up

When you have finished the lab, stop the port-forward window with
`Ctrl+C`, then delete the local cluster:

``` powershell
kind delete cluster --name rolling-lab
```

This removes the Kubernetes cluster and its local resources. It does not
delete your lab files or Docker images.

Optionally remove the local images:

``` powershell
docker image rm rolling-app:v1 rolling-app:v2
```

------------------------------------------------------------------------

## 14. Completion checklist

-   [ ] Checked Docker Desktop installation and engine status.
-   [ ] Ran the `hello-world` container.
-   [ ] Installed and checked `kubectl` and `kind`.
-   [ ] Created the local Kubernetes cluster.
-   [ ] Built and deployed application version 1.
-   [ ] Confirmed three ready replicas.
-   [ ] Accessed the application through a Kubernetes Service.
-   [ ] Built and deployed version 2.
-   [ ] Observed the rolling update and new ReplicaSet.
-   [ ] Simulated a bad image release.
-   [ ] Inspected the failed rollout.
-   [ ] Rolled back to version 2.
-   [ ] Deleted the local cluster.

## 15. Interview notes

**What is a rolling deployment?**

A deployment strategy that gradually replaces old application instances
with new ones while keeping the application available during the update.

**What is a ReplicaSet?**

A Kubernetes controller that maintains the desired number of Pods
matching a selector. A Deployment manages ReplicaSets and rollout
history.

**What is `maxSurge`?**

The maximum number of extra Pods Kubernetes can create above the desired
replica count during a rolling update.

**What is `maxUnavailable`?**

The maximum number of Pods that can be unavailable below the desired
replica count during a rolling update.

**Why use a readiness probe?**

It tells Kubernetes whether a container is ready to receive traffic. A
running container is not necessarily ready to serve requests.

**How do you roll back?**

Use:

``` powershell
kubectl rollout undo deployment/rolling-app
```

**What are the limitations of a rolling deployment?**

-   Old and new versions coexist temporarily.
-   Both versions must be compatible with shared APIs and data during
    the transition.
-   Database schema changes need backward-compatible migration planning.
-   A readiness probe must test meaningful application readiness.
-   A rollout can be healthy at the Pod level while application
    behaviour is still incorrect.

**Production considerations**

For a real production release, also consider: - Automated tests and
deployment approvals. - Observability and error-rate monitoring. -
Backward-compatible database migrations. - Resource requests and
limits. - Pod disruption budgets for voluntary disruptions (separate
from Deployment rollout settings). - A tested rollback procedure.

------------------------------------------------------------------------

## Lab complete

You have demonstrated a Kubernetes rolling update, readiness-based
rollout behaviour, a failed image deployment, and rollback.

**Next lab:** Blue-green deployment --- run two application environments
side by side and switch traffic between them.
