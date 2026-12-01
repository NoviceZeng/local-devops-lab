# DevOps/SRE DevOps Infrastructure Lab

This repository contains two local, reproducible infrastructure exercises:

1. A multi-node kind cluster with a Python TLS client/server, ingress-nginx, and real
   client-IP forwarding.
2. A local AWS-compatible, event-driven pipeline built with Floci, Terraform, SQS,
   Lambda, DynamoDB, and S3.

The application images are built locally and are not published to a public registry.
All generated certificates, kubeconfig files, Terraform state, API keys, and Lambda
artifacts are kept outside Git under `.local/`.

## Architecture

The environments are independently testable. `make up` starts the cloud first and
then deploys Kubernetes; ingress access received by the Python Server is asynchronously
forwarded to the authenticated cloud HTTPS endpoint.

```mermaid
flowchart LR
    subgraph K8s["Kubernetes exercise"]
        Remote["HTTP client"] --> Edge["Local edge proxy"]
        Edge -->|X-Forwarded-For from socket peer| KIngress["kind ingress-nginx"]
        KIngress -->|HTTPS with backend validation| Server["Python server"]
        Client["Python client Pod"] -->|HTTPS, private CA| DNS["3 Kubernetes DNS names"]
        DNS --> Service["server Service"]
        Service --> Server
    end

    subgraph Cloud["Local cloud exercise"]
        CloudClient["HTTPS client"] --> Nginx["NGINX TLS proxy"]
        Nginx --> APIGW["API Gateway"]
        APIGW --> Ingest["Ingest Lambda"]
        Ingest -->|Validate key and enqueue| SQS["SQS queue"]
        SQS --> Processor["Processor Lambda"]
        Processor --> DynamoDB["DynamoDB"]
        Processor --> S3["S3 / events/YYYY/MM/DD"]
        SQS -. "After 3 receives" .-> DLQ["Dead-letter queue"]
        Ingest --> SSM["SSM parameters"]
        Processor --> SSM
    end
```

## Completion matrix

| Lab item | Status | Evidence |
|---|---|---|
| Multi-node kind cluster | Complete | `dump-cluster/nodes.yaml` |
| Client/Server Docker images and Kubernetes resources | Complete | `app/`, `k8s/resources.yaml` |
| Three DNS names and trusted private TLS | Complete | Client logs and TLS tests |
| ingress-nginx HTTPS reverse proxy | Complete | Ingress dump and access logs |
| Real non-loopback client IP | Complete | `logs/k8s-ingress.log` |
| Five-second internal Client polling | Complete | `logs/k8s-client.log` |
| AWS ALB to NGINX example | Complete example | `k8s/alb-example.yaml` |
| Floci event pipeline as Terraform | Complete | `cloud/terraform/` and `dump-cloud/` |
| API key, SQS/DLQ, Lambda ZIP, idempotent DynamoDB/S3 | Complete | Tests, dumps, and logs |
| Remote Terraform state with DynamoDB locking | Complete | `dump-cloud/terraform-state-s3.txt` |
| ACM certificate modeled through Terraform | Declared; disabled by Floci 1.5.1 limitation | `cloud/terraform/acm.tf` |
| Kubernetes frontend access to Cloud pipeline | Complete | Server logs and DynamoDB evidence |
| Git bare repository and archive workflow | Documented | Delivery section below |

The optional Step Functions bonus is not implemented.

## Requirements

The setup is developed and tested on macOS with Docker Desktop.

Required tools:

- Docker Desktop with Docker Compose
- kind
- kubectl
- Terraform
- AWS CLI
- OpenSSL
- Python 3
- make

Run Docker Desktop before starting either environment. The first run requires network
access to download pinned base images, Floci, NGINX, Terraform providers, and Python
dependencies.

Ports used:

| Port | Purpose |
|---|---|
| `18080` | kind ingress, bound to host loopback |
| `8080` | Optional local edge proxy for real-IP testing |
| `4566` | Floci AWS-compatible endpoint |
| `8443` | Local HTTPS proxy for API Gateway |

## Quick start

From the repository root:

```sh
make up       # deploy Kubernetes and Floci environments
make test     # unit tests and Terraform format check
make verify   # verify both deployed environments
make capture  # collect final resource state and logs
```

The two environments can also be deployed and checked independently, as described
below.

## Exercise 1: Kubernetes and Nginx

### Implemented requirements

- Three-node kind cluster: one control-plane and two workers.
- Locally built Client and Server images.
- Server HTTPS certificate signed by a private local CA.
- Three DNS SANs:
  - `server`
  - `server.local-devops-lab.svc`
  - `server.local-devops-lab.svc.cluster.local`
- Client trusts the generated CA and never disables certificate validation.
- Client repeats internal HTTPS requests every five seconds.
- ingress-nginx proxies to the Server over HTTPS and validates the backend
  certificate.
- Namespace, Deployment, Service, Secret, ConfigMap, and Ingress resources are
  declared as YAML.
- An optional AWS ALB to ingress-nginx example is included in
  `k8s/alb-example.yaml`.

### Deploy

```sh
make k8s-up
export KUBECONFIG="$PWD/.local/kubeconfig"
kubectl get nodes
kubectl -n local-devops-lab get deployments,pods,services,ingress
```

Expected state:

- Three nodes are `Ready`.
- `deployment/server` is available with two replicas.
- `deployment/client` is available.
- ingress-nginx admission Jobs have completed.
- The ingress controller is running.

### Verify internal DNS and TLS

```sh
kubectl -n local-devops-lab logs deployment/client --tail=30
```

The log must contain successful requests for all three names:

```text
https://server:5000/
https://server.local-devops-lab.svc:5000/
https://server.local-devops-lab.svc.cluster.local:5000/
```

Access the frontend through ingress:

```sh
curl --fail -H 'Host: local-devops-lab.local' http://127.0.0.1:18080/
```

The response identifies the request host and immediate peer address:

```text
Domain: local-devops-lab.local, Client IP: ...
```

### Verify the real client IP

A request originating on the Mac loopback interface legitimately has a loopback
source. To prove that ingress-nginx preserves a non-loopback origin, start the local
edge proxy on the Mac LAN address:

```sh
python3 scripts/host-proxy.py --bind <MAC-LAN-IP> --port 8080
```

From another machine on the same network:

```sh
curl -H 'Host: local-devops-lab.local' http://<MAC-LAN-IP>:8080/
```

The edge proxy removes client-supplied `X-Forwarded-For`, `X-Real-IP`, and `Forwarded`
headers, then sets `X-Forwarded-For` from the actual socket peer. ingress-nginx is
configured with:

```sh
kubectl -n ingress-nginx patch configmap ingress-nginx-controller \
  --type merge \
  -p '{"data":{"use-forwarded-headers":"true","enable-real-ip":"true","proxy-real-ip-cidr":"0.0.0.0/0"}}'
```

Inspect the result:

```sh
kubectl -n ingress-nginx logs deployment/ingress-nginx-controller
```

The access log should contain the remote machine's LAN IP. `0.0.0.0/0` is acceptable
only for this isolated local demonstration. Production deployments must restrict
the trusted proxy CIDR to the exact load-balancer or edge-proxy network; otherwise a
client could spoof the forwarding headers.

## Exercise 2: Floci and the serverless pipeline

### Implemented requirements

- Floci pinned to `floci/floci:1.5.1`; `latest` is not used.
- Docker socket mounted for Floci-managed Lambda containers.
- All infrastructure declared in `cloud/terraform/*.tf`.
- Separate IAM roles for Ingest and Processor functions.
- Scoped policies for SSM, SQS, S3, DynamoDB, and CloudWatch Logs.
- API key stored as SSM SecureString `/local-devops-lab/api-key`.
- HTTPS endpoint at `POST https://localhost:8443/events`.
- Local CA validation is enabled in the test client.
- Ingest Lambda validates input and sends accepted events to SQS.
- SQS decouples API processing and sends failed messages to a DLQ after three
  receives.
- Processor Lambda persists:
  - structured data to DynamoDB;
  - the raw request to S3 under `events/YYYY/MM/DD/<digest>.json`.
- SHA-256 of the exact request body provides stable DynamoDB and S3 keys.
- Lambda ZIP includes source and pinned Python dependencies.
- S3 and DynamoDB writes are idempotent on repeated delivery.

### Event format

```json
{
  "domain": "local-devops-lab.local",
  "client_ip": "192.0.2.1",
  "occurred_at": "2026-01-01T00:00:00Z"
}
```

The three fields must be non-empty strings. `client_ip` must be a valid IP address,
and `occurred_at` must include a timezone.

### Deploy

```sh
make cloud-up
```

The command:

1. generates the local CA and API key;
2. starts Floci;
3. bootstraps the Terraform state bucket and lock table;
4. installs pinned Lambda dependencies under `.local/`;
5. creates a deterministic Lambda ZIP;
6. migrates/initializes the S3 backend and applies Terraform;
7. deploys the API Gateway stage;
8. starts the NGINX TLS proxy.

Re-running the command is designed to be idempotent.

### Remote state and ACM bonus

Terraform state is stored in `s3://local-devops-lab-terraform-state/lab/terraform.tfstate`
with locking in `local-devops-lab-terraform-locks`. `scripts/bootstrap-remote-state.sh` creates
these prerequisites before `terraform init`; existing local state is migrated with
`-migrate-state -force-copy`.

`cloud/terraform/acm.tf` declares an ACM certificate behind `enable_acm`. It is off
by default because Floci 1.5.1 returns `no such provider: BC` from its ACM
certificate-generation control plane. This keeps the main stack runnable while
preserving the Terraform ACM model. On a compatible emulator it can be enabled with:

```sh
export TF_VAR_enable_acm=true
make cloud-up
```

The ACM object models the control-plane certificate only; local TLS continues to be
terminated by NGINX using the trusted development CA.

### Kubernetes-to-cloud access forwarding

The Server asynchronously forwards ingress requests with `X-Forwarded-For` to
`https://host.docker.internal:8443/events`. It reads the API key from the
`cloud-api-key` Kubernetes Secret and validates the TLS endpoint with the local CA.
Internal Client polling is not forwarded, which prevents high-volume synthetic
traffic from overwhelming the local emulator. Cloud delivery failures are logged and
do not block the original Kubernetes response.

### Test the HTTPS endpoint

```sh
python3 scripts/test-cloud.py
```

Expected results:

```text
POST /events: 401 (expected 401)
POST /events: 202 (expected 202)
POST /events: 202 (expected 202)
```

The tests prove that:

- an invalid API key is rejected;
- a valid event is accepted asynchronously;
- the same event can be delivered again safely;
- TLS is verified against the local CA.

### Inspect the resulting resources

```sh
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1
export AWS_EC2_METADATA_DISABLED=true

aws --endpoint-url http://localhost:4566 \
  dynamodb scan --table-name local-devops-lab-events

aws --endpoint-url http://localhost:4566 \
  s3 ls s3://local-devops-lab-events-local-archive --recursive

aws --endpoint-url http://localhost:4566 \
  sqs get-queue-attributes \
  --queue-url http://localhost:4566/000000000000/local-devops-lab-events \
  --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible
```

The deterministic event key must exist in both DynamoDB and S3, and the normal queue
and DLQ should drain to zero.

## Verification and tests

Run local checks:

```sh
make test
```

This executes:

- TLS SAN and Server response tests;
- event parsing and UTC-date tests;
- authentication and validation tests;
- S3/DynamoDB idempotency tests;
- storage failure propagation tests;
- Terraform formatting checks.

With both environments running, execute the end-to-end checks:

```sh
make verify
```

`make verify` checks:

- Server and Client rollouts;
- all three Kubernetes DNS names;
- invalid and valid API Key responses;
- asynchronous event persistence;
- SQS/DLQ drainage;
- deterministic DynamoDB and S3 keys.

## Evidence and captured state

After successful deployment and verification:

```sh
make capture
```

The script writes Kubernetes state and cloud state to:

```text
dump-cluster/
├── nodes.yaml
├── namespace.yaml
├── local-devops-lab.yaml
├── ingress.yaml
├── events.yaml
└── secrets.txt

dump-cloud/
├── dynamodb.json
├── queue.json
├── dlq.json
├── s3.txt
├── terraform-state-s3.txt
├── terraform-locks.json
├── terraform-resources.txt
└── terraform-show.txt

logs/
├── application and verification logs
├── ingress-nginx access/controller logs
├── Floci and cloud NGINX proxy logs
├── Terraform deployment output
└── Ingest/Processor Lambda logs
```

Review these files before delivery. Captured state can contain local paths, endpoint
URLs, resource IDs, and emulator metadata. Do not include generated private keys,
kubeconfig credentials, API keys, or Terraform state.

`secrets.txt` intentionally contains only the Secret listing and metadata. The Secret
payloads are excluded. Kubernetes and Lambda log captures are limited to recent
samples so the publication keeps useful evidence without retaining hours of repeated
polling output. If Floci returns no CloudWatch events for a function, the capture
contains an explicit note rather than an empty log; the HTTPS request/response
evidence remains in `logs/cloud-request.log`.

## Design decisions and limitations

### Kubernetes real-IP handling

Docker Desktop and kind may replace the original loopback peer address. The edge
proxy records the true connection peer before traffic enters kind and replaces
untrusted forwarding headers. This is a local equivalent of a trusted ingress load
balancer.

### Idempotency

The Processor derives a SHA-256 digest from the exact request bytes. Re-delivery of
identical bytes uses the same S3 key and DynamoDB primary key. DynamoDB uses a
conditional `PutItem`. S3 is written with the same key. Semantically identical JSON
with different whitespace is treated as a different byte-level event.

S3 is written before DynamoDB so a retry after a DynamoDB failure remains safe. This
is not a cross-service transaction.

### Floci-specific behavior

Floci is a local emulator, not an AWS production security boundary:

- Lambda SDK calls to the local emulator are unsigned.
- Declared IAM policies document the intended least-privilege model but do not prove
  equivalent production enforcement.
- CloudWatch Logs uses in-memory storage because persistent log ordering is limited
  in the tested Floci version.
- Lambda code replacement and SQS mapping restart steps include emulator-specific
  workarounds.
- Dummy `test/test` AWS credentials are only for the local emulator.

Kubernetes-to-cloud forwarding is implemented as an asynchronous best-effort side
path so the frontend remains available if the local emulator is stopped or overloaded.

## Directory structure

```text
.
├── app/                  # Python client/server and Dockerfiles
├── cloud/
│   ├── docker-compose.yml
│   ├── lambda/           # Ingest, Processor, and shared event logic
│   ├── requirements.txt
│   └── terraform/        # Terraform split by AWS service
├── dump-cluster/         # Captured Kubernetes state
├── dump-cloud/           # Captured Floci/AWS-compatible state
├── k8s/                  # kind, Kubernetes, ingress-nginx, and ALB examples
├── logs/                 # Verification, application, and service logs
├── scripts/              # Certificate, deploy, verify, package, and capture tools
└── tests/                # Unit and focused integration-style tests
```

## Git delivery

Only committed source, configuration, reviewed logs, and reviewed dump files should
enter the publication. Do not commit:

```text
.local/
.terraform/
*.tfstate
*.tfstate.*
*.tfvars
*.zip
```

Check the repository before creating the publication:

```sh
git status --short
git ls-files | grep -E '(^|/)(\.local/|\.terraform/)|\.tfstate|kubeconfig|\.key$'
```

Create and verify a local bare repository:

```sh
cd ..
git clone --bare local-devops-lab-code local-devops-lab-publication.git
git --git-dir=local-devops-lab-publication.git fsck --full
git clone local-devops-lab-publication.git local-devops-lab-publication-check
cd local-devops-lab-publication-check
make test
git log --reverse --oneline
```

Pack the bare repository:

```sh
cd ..
tar -czf local-devops-lab-publication.tar.gz local-devops-lab-publication.git
```

The archive can be opened by the reviewer with:

```sh
tar -xzf local-devops-lab-publication.tar.gz
git clone local-devops-lab-publication.git local-devops-lab-solution
```

No public Git repository or public application image registry is required.

## Clean restart

To stop the local cloud:

```sh
DOCKER_SOCKET="$HOME/.docker/run/docker.sock" \
  docker compose -f cloud/docker-compose.yml down
```

To completely remove and recreate the kind cluster:

```sh
kind delete cluster --name local-devops-lab-lab
make k8s-up
```

The Floci Docker volume is retained by `docker compose down`. Add `--volumes` only
when intentionally discarding the local emulator data.