# Lab 1 --- Kubernetes Rolling Deployment (WSL Ubuntu)

## Objective

Run a local Kubernetes rolling-deployment exercise entirely from
**Ubuntu on WSL 2**, using Docker Desktop's WSL integration, `kind`, and
`kubectl`.

You will:

-   Verify Docker works from WSL.
-   Install/check `kubectl` and `kind`.
-   Build a version 1 container image.
-   Create a local Kubernetes cluster.
-   Deploy three replicas and expose them through a Service.
-   Roll out version 2 using a rolling update.
-   Simulate a bad image release and roll back.

**Cost:** Local-only. This lab creates no Azure resources.

------------------------------------------------------------------------

## 1. Open Ubuntu (WSL)

Open your Ubuntu terminal.

Check that this is WSL:

``` bash
uname -a
```

Check your working directory:

``` bash
pwd
```

Use your Linux home directory for tools and temporary work. The lab
repository can remain on your Windows drive under `/mnt/c`.

------------------------------------------------------------------------

## 2. Configure Docker Desktop for WSL

On Windows:

1.  Start Docker Desktop.
2.  Open **Settings → General** and ensure **Use the WSL 2 based
    engine** is enabled.
3.  Open **Settings → Resources → WSL Integration**.
4.  Enable integration for your Ubuntu distribution.
5.  Select **Apply & restart** if you changed anything.

Back in Ubuntu, check Docker.

### 2.1 Check Docker CLI

``` bash
docker --version
```

Expected: a Docker version is displayed.

### 2.2 Check the Docker engine connection

``` bash
docker info
```

Expected: client and server information is displayed.

If you see a message that Docker cannot connect: - Confirm Docker
Desktop is running in Windows. - Confirm WSL integration is enabled for
this Ubuntu distribution. - Close and reopen Ubuntu, then retry
`docker info`.

### 2.3 Run a test container

``` bash
docker run --rm hello-world
```

Expected: output includes `Hello from Docker!`.

Do not install a separate Docker Engine inside Ubuntu for this lab if
you are using Docker Desktop's WSL integration.

------------------------------------------------------------------------

## 3. Check and install Kubernetes tools

Check whether the tools already exist:

``` bash
kubectl version --client
kind version
```

If a command is missing, install it.

### 3.1 Install kubectl

``` bash
sudo apt-get update
sudo apt-get install -y ca-certificates curl
sudo snap install kubectl --classic
```

If Snap is unavailable in your WSL distribution, use the official
Kubernetes installation instructions:
https://kubernetes.io/docs/tasks/tools/install-kubectl-linux/

Check:

``` bash
kubectl version --client
```

### 3.2 Install kind

Download the current stable `kind` binary for Linux AMD64:

``` bash
ARCH="$(uname -m)"
case "$ARCH" in
  x86_64) KIND_ARCH="amd64" ;;
  aarch64|arm64) KIND_ARCH="arm64" ;;
  *) echo "Unsupported architecture: $ARCH"; exit 1 ;;
esac

curl -Lo ./kind "https://kind.sigs.k8s.io/dl/latest/kind-linux-${KIND_ARCH}"
chmod +x ./kind
sudo mv ./kind /usr/local/bin/kind
```

Check:

``` bash
kind version
```

------------------------------------------------------------------------

## 4. Create the lab directory

The following assumes your repository is in your Windows Downloads
folder:

``` bash
cd /mnt/c/Users
```

Find your Windows username folder if needed:

``` bash
ls /mnt/c/Users
```

Then change to your repository. Replace `YOUR_WINDOWS_USERNAME` with the
actual folder name:

``` bash
cd "/mnt/c/Users/YOUR_WINDOWS_USERNAME/Downloads/Managed-Cloud-Infrastructure"
```

Create the lab structure:

``` bash
mkdir -p deployment-strategies-lab/rolling/{app,kubernetes}
cd deployment-strategies-lab/rolling
```

Expected structure:

``` text
rolling/
├── app/
│   ├── Dockerfile
│   └── index.html
└── kubernetes/
    └── deployment.yaml
```

> If your repository is stored elsewhere, use its actual mounted path
> under `/mnt/c`.

------------------------------------------------------------------------

## 5. Create application version 1

Create `app/index.html`:

``` bash
cat > app/index.html <<'EOF'
<!DOCTYPE html>
<html>
<head><title>Rolling Deployment Lab</title></head>
<body style="font-family: Arial; text-align: center; margin-top: 100px;">
  <h1>Application Version 1</h1>
  <p>Served by Kubernetes.</p>
</body>
</html>
EOF
```

Create `app/Dockerfile`:

``` bash
cat > app/Dockerfile <<'EOF'
FROM nginx:1.27-alpine
COPY index.html /usr/share/nginx/html/index.html
EOF
```

Build the image:

``` bash
docker build -t rolling-app:v1 ./app
```

------------------------------------------------------------------------

## 6. Create the local Kubernetes cluster

Create a kind cluster:

``` bash
kind create cluster --name rolling-lab
```

Check the cluster:

``` bash
kubectl cluster-info
kubectl get nodes
```

Expected: one node with status `Ready`.

Load the locally built image into kind:

``` bash
kind load docker-image rolling-app:v1 --name rolling-lab
```

This makes the image available inside the Kubernetes node. The cluster
does not automatically use images from Docker Desktop's image store.

------------------------------------------------------------------------

## 7. Deploy version 1

Create `kubernetes/deployment.yaml`:

``` bash
cat > kubernetes/deployment.yaml <<'EOF'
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
EOF
```

Apply it:

``` bash
kubectl apply -f kubernetes/deployment.yaml
```

Wait for the rollout:

``` bash
kubectl rollout status deployment/rolling-app
```

Check the Pods:

``` bash
kubectl get pods -l app=rolling-app
```

Expected: three Pods in `Running` status and ready.

------------------------------------------------------------------------

## 8. Create a Service and access the application

Create a ClusterIP Service:

``` bash
kubectl expose deployment rolling-app \
  --name rolling-app \
  --port 80 \
  --target-port 80
```

Start port forwarding:

``` bash
kubectl port-forward service/rolling-app 8080:80
```

Keep this terminal open.

In a **second Ubuntu terminal**, test the application:

``` bash
curl http://localhost:8080
```

Expected: the response contains:

``` text
Application Version 1
```

You can also open this URL in your Windows browser:

http://localhost:8080

------------------------------------------------------------------------

## 9. Understand the rolling update settings

The Deployment uses:

``` yaml
replicas: 3
maxSurge: 1
maxUnavailable: 0
```

  -----------------------------------------------------------------------
  Setting                             Meaning
  ----------------------------------- -----------------------------------
  `replicas: 3`                       Kubernetes aims to maintain three
                                      ready replicas

  `maxSurge: 1`                       Kubernetes may temporarily create
                                      one extra Pod

  `maxUnavailable: 0`                 Kubernetes should not intentionally
                                      reduce available replicas below the
                                      desired count during the rollout
  -----------------------------------------------------------------------

Kubernetes can create a new Pod, wait for its readiness probe to pass,
and then remove an old Pod.

The readiness probe matters because a running container is not
necessarily ready to receive traffic.

------------------------------------------------------------------------

## 10. Build application version 2

Replace `app/index.html`:

``` bash
cat > app/index.html <<'EOF'
<!DOCTYPE html>
<html>
<head><title>Rolling Deployment Lab</title></head>
<body style="font-family: Arial; text-align: center; margin-top: 100px;">
  <h1>Application Version 2</h1>
  <p>Rolling update completed.</p>
</body>
</html>
EOF
```

Build version 2:

``` bash
docker build -t rolling-app:v2 ./app
```

Load it into kind:

``` bash
kind load docker-image rolling-app:v2 --name rolling-lab
```

------------------------------------------------------------------------

## 11. Perform the rolling update

Update the Deployment to use version 2:

``` bash
kubectl set image deployment/rolling-app web=rolling-app:v2
```

Watch the rollout:

``` bash
kubectl rollout status deployment/rolling-app
```

In another terminal, observe the Pods:

``` bash
kubectl get pods -l app=rolling-app --watch
```

For the clearest view, start the watch command before running the image
update. Press `Ctrl+C` to stop watching.

Check the Deployment and ReplicaSets:

``` bash
kubectl get deployment rolling-app
kubectl get replicasets
kubectl rollout history deployment/rolling-app
```

Refresh http://localhost:8080 or run:

``` bash
curl http://localhost:8080
```

Expected: **Application Version 2**.

### What happened?

1.  Kubernetes created a new ReplicaSet for version 2.
2.  It created a new Pod.
3.  The readiness probe checked the new Pod.
4.  Once ready, Kubernetes removed an old Pod.
5.  It repeated this until all three replicas used version 2.

------------------------------------------------------------------------

## 12. Simulate a bad release

Deploy a deliberately invalid image tag:

``` bash
kubectl set image deployment/rolling-app web=rolling-app:does-not-exist
```

Wait briefly for Kubernetes to attempt the image pull:

``` bash
kubectl rollout status deployment/rolling-app --timeout=45s
```

The rollout should fail to complete because Kubernetes cannot pull the
image.

Inspect the Pods and events:

``` bash
kubectl get pods -l app=rolling-app
kubectl describe deployment rolling-app
kubectl get events --sort-by=.metadata.creationTimestamp
```

Look for `ImagePullBackOff` or `ErrImagePull`.

**Important:** this demonstrates an image-pull failure, not a
readiness-probe failure. Kubernetes may keep the existing available
replicas while the new version cannot start.

------------------------------------------------------------------------

## 13. Roll back to the previous version

Run:

``` bash
kubectl rollout undo deployment/rolling-app
```

Wait for recovery:

``` bash
kubectl rollout status deployment/rolling-app
```

Check the deployed image:

``` bash
kubectl get deployment rolling-app \
  -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
```

Expected:

``` text
rolling-app:v2
```

Test the application:

``` bash
curl http://localhost:8080
```

Expected: **Application Version 2**.

Review the rollout history:

``` bash
kubectl rollout history deployment/rolling-app
```

------------------------------------------------------------------------

## 14. Optional: scale the application

Scale from three replicas to five:

``` bash
kubectl scale deployment/rolling-app --replicas=5
kubectl get pods -l app=rolling-app
```

Return to three replicas:

``` bash
kubectl scale deployment/rolling-app --replicas=3
```

This demonstrates scaling separately from changing the application
version.

------------------------------------------------------------------------

## 15. Troubleshooting

### Docker command cannot connect to the engine

-   Start Docker Desktop in Windows.
-   Check **Settings → Resources → WSL Integration**.
-   Ensure your Ubuntu distribution is enabled.
-   Reopen Ubuntu and run:

``` bash
docker info
```

### `kind` cannot create the cluster

Check Docker first:

``` bash
docker info
```

Then retry:

``` bash
kind create cluster --name rolling-lab
```

### Pod stuck in `ImagePullBackOff`

For a valid image, confirm it was loaded into kind:

``` bash
kind load docker-image rolling-app:v2 --name rolling-lab
```

For the deliberate bad-image exercise, `ImagePullBackOff` is expected.

### Port 8080 is already in use

Use another local port:

``` bash
kubectl port-forward service/rolling-app 8081:80
```

Then test:

``` bash
curl http://localhost:8081
```

### Rollout does not complete

Inspect:

``` bash
kubectl get pods -l app=rolling-app
kubectl describe deployment rolling-app
kubectl get events --sort-by=.metadata.creationTimestamp
```

------------------------------------------------------------------------

## 16. Clean up

Stop the port-forward command with `Ctrl+C`.

Delete the local Kubernetes cluster:

``` bash
kind delete cluster --name rolling-lab
```

This removes the cluster and its Kubernetes resources. It does not
delete your lab files or Docker images.

Optionally remove the local images:

``` bash
docker image rm rolling-app:v1 rolling-app:v2
```

------------------------------------------------------------------------

## 17. Completion checklist

-   [ ] Verified Docker Desktop integration from WSL.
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

------------------------------------------------------------------------

## 18. Interview notes

**What is a rolling deployment?**

A deployment strategy that gradually replaces old application instances
with new ones while aiming to keep the application available.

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

``` bash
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
