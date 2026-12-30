# jmeter-chart

[![Chart](https://github.com/Think-Cube/jmeter-chart/actions/workflows/chart.yml/badge.svg)](https://github.com/Think-Cube/jmeter-chart/actions/workflows/chart.yml)
[![Release](https://img.shields.io/github/v/release/Think-Cube/jmeter-chart)](https://github.com/Think-Cube/jmeter-chart/releases)
[![License](https://img.shields.io/github/license/Think-Cube/jmeter-chart)](LICENSE)
[![Artifact Hub](https://img.shields.io/endpoint?url=https://artifacthub.io/badge/repository/jmeter-chart)](https://artifacthub.io/packages/search?repo=jmeter-chart)

Helm chart for distributed [Apache JMeter](https://jmeter.apache.org/) load tests on Kubernetes: a scalable set of JMeter servers that generate the load, and a controller Job that runs a test plan on all of them and keeps the results and the HTML report. It uses the [Think-Cube jmeter image](https://github.com/Think-Cube/docker-jmeter).

The chart is published to GitHub Container Registry as an OCI artifact and signed with keyless Cosign. It is tested with Helm 4 and also installs with Helm 3.8 or newer, the first version with OCI support.

## Install

Run your plan on four servers:

```bash
helm install load-test oci://ghcr.io/think-cube/charts/jmeter \
  --namespace load-test --create-namespace \
  --set server.replicaCount=4 \
  --set-file testPlan.content=plan.jmx
```

This installs the newest version. In production, pin one from [Releases](https://github.com/Think-Cube/jmeter-chart/releases) with `--version`.

Without a plan, the chart runs a sample plan that needs no target system, which is a quick way to check that the servers and the controller can reach each other.

Do not pass `--wait` for long tests: Helm then waits for the test to finish and fails when it takes longer than `--timeout`.

## How it works

- **Servers** run `jmeter-server` in a StatefulSet. Each one has its own DNS name from a headless Service and runs the whole plan, so 4 servers with 50 users in the plan generate 200 users.
- **The controller** is a Job that runs `jmeter -n -R` against all servers. A new Job is created on every `helm install` and `helm upgrade`, and Helm removes the Job of the previous revision. The controller retries until every server answers, so it does not matter which starts first.
- **Results** go to a PersistentVolumeClaim, into one directory per run named after its start time and revision: `results.jtl`, `jmeter.log` and the HTML report in `report/`.

Run the test again with the same settings:

```bash
helm upgrade load-test oci://ghcr.io/think-cube/charts/jmeter --namespace load-test --reuse-values
```

To start tests yourself, for example from a pipeline, set `controller.enabled=false` and run `jmeter -R` from a pod labelled like the controller; `NOTES.txt` prints the server list.

## Test plans

Pass the plan with `--set-file testPlan.content=plan.jmx`. Data files go in `testPlan.extraFiles`; the plan and its files are mounted at `/plan` on the controller and on every server, so refer to them by absolute path, such as `/plan/users.csv` in a CSV Data Set Config. Every server reads the whole file, so give each server its own rows by splitting the data with properties if users must not repeat.

Plans and files share one ConfigMap, which Kubernetes limits to 1 MiB. For larger data, create the ConfigMap yourself and set `testPlan.existingConfigMap`.

Make the load configurable with properties, which the controller sends to every server with `-G`:

```xml
<stringProp name="ThreadGroup.num_threads">${__P(threads,10)}</stringProp>
```

```bash
helm upgrade load-test oci://ghcr.io/think-cube/charts/jmeter --namespace load-test --reuse-values \
  --set testPlan.properties.threads=100 \
  --set testPlan.properties.duration=600
```

The image contains JMeter without plugins. For a plan that needs plugins, build an image `FROM ghcr.io/think-cube/jmeter` with the plugins in `/opt/jmeter/lib/ext/` and set `image.repository` and `image.tag`.

## Results

Copy the results of all runs from the claim with a temporary pod:

```bash
kubectl --namespace load-test run results --restart=Never --image=ghcr.io/think-cube/jmeter:1 \
  --overrides='{"spec":{"securityContext":{"runAsUser":10001,"fsGroup":10001},"volumes":[{"name":"results","persistentVolumeClaim":{"claimName":"load-test-jmeter-results"}}],"containers":[{"name":"results","image":"ghcr.io/think-cube/jmeter:1","command":["sleep","600"],"volumeMounts":[{"name":"results","mountPath":"/results"}]}]}}'
kubectl --namespace load-test wait --for=condition=Ready pod/results
kubectl --namespace load-test cp results:/results ./results
kubectl --namespace load-test delete pod results
```

Then open `results/<run>/report/index.html`. The claim is kept when the release is uninstalled, unless `results.persistence.keepOnUninstall` is `false`.

## Sizing

The JVM heap of every server and of the controller is 75% of its memory limit. As a starting point, give each server 1 GiB and 1 CPU per few hundred users of simple HTTP samplers, and watch CPU and memory during a short run before the real one. Spread servers over nodes with `server.topologySpreadConstraints` or `server.affinity`, so that one node's network does not become the bottleneck. The controller only collects results, but it needs more memory with many servers or a large report.

## Security

JMeter's RMI connections between the controller and the servers are not encrypted, as is usual inside a cluster. With `networkPolicy.enabled`, only the controller and `helm test` of the release can reach the server ports, and only the servers can send results back. All containers run as a non-root user with a read-only root filesystem and no service account token.

## Values

| Key | Default | Description |
|---|---|---|
| `image.repository` | `ghcr.io/think-cube/jmeter` | Image of the servers, the controller and `helm test` |
| `image.tag` | `1.0.0` | Image tag |
| `image.digest` | `""` | Image digest; used instead of the tag when set |
| `image.pullPolicy` | `IfNotPresent` | Image pull policy |
| `imagePullSecrets` | `[]` | Secrets for pulling from private registries |
| `testPlan.content` | `""` | JMX test plan; a sample plan runs when empty |
| `testPlan.extraFiles` | `{}` | Files next to the plan, as `name: content`, at `/plan/<name>` |
| `testPlan.existingConfigMap` | `""` | ConfigMap with the plan and its files, instead of `content` and `extraFiles` |
| `testPlan.file` | `plan.jmx` | File name of the plan in the ConfigMap |
| `testPlan.properties` | `{}` | Properties sent to every server with `-G` |
| `server.replicaCount` | `2` | Number of servers |
| `server.extraArgs` | `[]` | Extra arguments for `jmeter-server` |
| `server.extraEnv` | `[]` | Extra environment variables of the servers |
| `server.resources` | 500m CPU, 1Gi memory | Resources of each server |
| `server.podAnnotations` | `{}` | Annotations of the server pods |
| `server.podLabels` | `{}` | Labels of the server pods |
| `server.nodeSelector` | `{}` | Node selector of the server pods |
| `server.tolerations` | `[]` | Tolerations of the server pods |
| `server.affinity` | `{}` | Affinity of the server pods |
| `server.topologySpreadConstraints` | `[]` | Topology spread constraints of the server pods |
| `controller.enabled` | `true` | Run the plan with a Job on every install and upgrade |
| `controller.report` | `true` | Generate the HTML report |
| `controller.connectTries` | `30` | Attempts to reach each server before the test fails |
| `controller.connectRetryDelaySeconds` | `5` | Seconds between those attempts |
| `controller.extraArgs` | `[]` | Extra arguments for `jmeter` on the controller |
| `controller.extraEnv` | `[]` | Extra environment variables of the controller |
| `controller.resources` | 500m CPU, 1Gi memory | Resources of the controller, also used by `helm test` |
| `controller.backoffLimit` | `0` | Retries of a failed run |
| `controller.activeDeadlineSeconds` | `null` | Seconds after which a running test is stopped |
| `controller.ttlSecondsAfterFinished` | `null` | Seconds after which a finished Job is deleted |
| `controller.podAnnotations` | `{}` | Annotations of the controller pod |
| `controller.podLabels` | `{}` | Labels of the controller pod |
| `controller.nodeSelector` | `{}` | Node selector of the controller pod |
| `controller.tolerations` | `[]` | Tolerations of the controller pod |
| `controller.affinity` | `{}` | Affinity of the controller pod |
| `results.persistence.enabled` | `true` | Keep results in a PersistentVolumeClaim |
| `results.persistence.existingClaim` | `""` | Existing claim to use |
| `results.persistence.storageClass` | `""` | Storage class; `-` disables dynamic provisioning |
| `results.persistence.accessModes` | `[ReadWriteOnce]` | Access modes of the claim |
| `results.persistence.size` | `2Gi` | Size of the claim |
| `results.persistence.keepOnUninstall` | `true` | Keep the claim when the release is uninstalled |
| `networkPolicy.enabled` | `true` | Allow the RMI ports only within the release |
| `serviceAccount.create` | `true` | Create a ServiceAccount |
| `serviceAccount.name` | `""` | Name of the ServiceAccount |
| `serviceAccount.annotations` | `{}` | Annotations of the ServiceAccount |
| `podSecurityContext` | non-root UID/GID 10001 | Pod security context |
| `securityContext` | read-only root, no capabilities | Container security context |

## Verify the chart

```bash
cosign verify ghcr.io/think-cube/charts/jmeter:<version> \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github\.com/Think-Cube/workflows/\.github/workflows/helm-chart\.yml@refs/tags/v.+$'
```

## Development

Pull requests lint the chart, validate the rendered manifests with kubeconform and install it into a kind cluster with each file in `ci/`, which runs the controller Job, then run `helm test`. The test runs the sample plan on every server from a separate pod and checks that all samples succeeded. Pushing a `vX.Y.Z` tag that matches `version` in `Chart.yaml` publishes the chart.

## License

This project is licensed under the [MIT License](LICENSE). Apache JMeter is licensed under the [Apache License 2.0](https://www.apache.org/licenses/LICENSE-2.0).
