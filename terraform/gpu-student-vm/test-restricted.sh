#!/usr/bin/env bash
# Free test of restricted.yaml on any Kubernetes >= 1.30 (for example the KWOK
# cluster in the course playground). No GPU needed: admission policies and
# RBAC run in the API server, which is real in KWOK.
#
# It acts as the student with impersonation (--as=system:serviceaccount:student:student)
# and uses --dry-run=server, so nothing is really created. At the end it
# removes everything it applied.
#
# Usage (in the playground):
#   curl -fsSL https://raw.githubusercontent.com/mercadoalex/gpu-engineering-on-kubernetes/main/terraform/gpu-student-vm/test-restricted.sh | bash
set -uo pipefail
BASE=https://raw.githubusercontent.com/mercadoalex/gpu-engineering-on-kubernetes/main/terraform/gpu-student-vm
WORK=$(mktemp -d)
AS=(--as=system:serviceaccount:student:student --as-group=system:serviceaccounts --as-group=system:serviceaccounts:student --as-group=system:authenticated)
PASS=0; FAIL=0

ok()   { echo "  PASS  $1"; PASS=$((PASS+1)); }
bad()  { echo "  FAIL  $1"; FAIL=$((FAIL+1)); }
# expect allow|deny "description" command...
expect() {
  local want="$1" what="$2"; shift 2
  local out; out=$("$@" 2>&1); local rc=$?
  if [ "$want" = allow ] && [ $rc -eq 0 ]; then ok "$what"
  elif [ "$want" = deny ] && [ $rc -ne 0 ]; then ok "$what"
  else bad "$what  -> $(echo "$out" | tail -1)"; fi
}

cleanup() {
  kubectl delete -f "$WORK/restricted.yaml" --ignore-not-found >/dev/null 2>&1
  kubectl delete -f "$WORK/helmchart-crd.yaml" --ignore-not-found >/dev/null 2>&1
  rm -rf "$WORK"
}
trap cleanup EXIT

echo "== Kubernetes version"
kubectl version 2>/dev/null | grep -i server || { echo "No cluster reachable."; exit 1; }

echo "== Fetch restricted.yaml"
curl -fsSL "$BASE/restricted.yaml" -o "$WORK/restricted.yaml" || { echo "Could not download restricted.yaml"; exit 1; }

# k3s ships the HelmChart CRD. Other clusters need a minimal stand-in.
if ! kubectl get crd helmcharts.helm.cattle.io >/dev/null 2>&1; then
  cat > "$WORK/helmchart-crd.yaml" <<'YAML'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: helmcharts.helm.cattle.io
spec:
  group: helm.cattle.io
  scope: Namespaced
  names: {kind: HelmChart, plural: helmcharts, singular: helmchart}
  versions:
    - name: v1
      served: true
      storage: true
      schema:
        openAPIV3Schema:
          type: object
          x-kubernetes-preserve-unknown-fields: true
YAML
  kubectl apply -f "$WORK/helmchart-crd.yaml" >/dev/null
  kubectl wait --for=condition=Established crd/helmcharts.helm.cattle.io --timeout=30s >/dev/null
fi

echo "== Apply restricted.yaml (as admin)"
kubectl apply -f "$WORK/restricted.yaml" >/dev/null || { echo "apply failed"; exit 1; }
sleep 10  # let the API server load the policies
NODE=$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')

pod() { # name image [privileged]
  local priv="${3:-false}"
  cat <<YAML
apiVersion: v1
kind: Pod
metadata: {name: $1, namespace: student}
spec:
  containers:
    - name: c
      image: $2
      securityContext: {privileged: $priv}
YAML
}

echo "== Images"
expect allow "student pod with nvcr.io/nvidia/cuda"          bash -c "$(declare -f pod); pod ok-cuda nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04 | kubectl create --dry-run=server ${AS[*]} -f -"
expect deny  "student pod with docker.io/library/busybox"    bash -c "$(declare -f pod); pod bad-busybox docker.io/library/busybox:1.36 | kubectl create --dry-run=server ${AS[*]} -f -"
expect deny  "admin pod with a random image (all namespaces)" bash -c "$(declare -f pod); pod bad-admin ghcr.io/example/miner:1 | sed 's/namespace: student/namespace: default/' | kubectl create --dry-run=server -f -"

echo "== Pod Security"
expect deny  "student privileged pod"                         bash -c "$(declare -f pod); pod bad-priv nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04 true | kubectl create --dry-run=server ${AS[*]} -f -"

echo "== Model volume (offline mode)"
podvol() { # name volume-yaml
  cat <<YAML
apiVersion: v1
kind: Pod
metadata: {name: $1, namespace: student}
spec:
  containers:
    - name: c
      image: nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04
      volumeMounts: [{name: v, mountPath: /models, readOnly: true}]
  volumes:
    - name: v
$2
YAML
}
expect allow "student pod mounts the PVC 'models'"            bash -c "$(declare -f podvol); podvol ok-pvc '      persistentVolumeClaim: {claimName: models, readOnly: true}' | kubectl create --dry-run=server ${AS[*]} -f -"
expect deny  "student pod mounts a hostPath folder"           bash -c "$(declare -f podvol); podvol bad-hostpath '      hostPath: {path: /opt/models}' | kubectl create --dry-run=server ${AS[*]} -f -"
expect deny  "student creates a PersistentVolume"             kubectl create --dry-run=server "${AS[@]}" -f - <<'YAML'
apiVersion: v1
kind: PersistentVolume
metadata: {name: steal-root}
spec:
  capacity: {storage: 1Gi}
  accessModes: [ReadWriteOnce]
  hostPath: {path: /}
YAML
expect deny  "student deletes the model volume"               kubectl delete pv course-models --dry-run=server "${AS[@]}"

echo "== RBAC"
expect deny  "student pod in kube-system"                     bash -c "$(declare -f pod); pod bad-ns nvcr.io/nvidia/cuda:12.4.1-base-ubuntu22.04 | sed 's/namespace: student/namespace: kube-system/' | kubectl create --dry-run=server ${AS[*]} -f -"
expect deny  "student deletes the NetworkPolicy"              kubectl -n student delete networkpolicy no-internet --dry-run=server "${AS[@]}"
expect deny  "student deletes an admission policy"            kubectl delete validatingadmissionpolicy course-image-allowlist --dry-run=server "${AS[@]}"
expect deny  "student creates a RoleBinding"                  kubectl -n student create rolebinding x --clusterrole=admin --serviceaccount=student:student --dry-run=server "${AS[@]}"
expect allow "student reads pods in kube-system"              kubectl -n kube-system get pods "${AS[@]}"

echo "== HelmChart"
hc() { # chart repo
  cat <<YAML
apiVersion: helm.cattle.io/v1
kind: HelmChart
metadata: {name: test-chart, namespace: kube-system}
spec: {chart: "$1", repo: "$2", targetNamespace: gpu-operator}
YAML
}
expect allow "student HelmChart: NVIDIA gpu-operator"         bash -c "$(declare -f hc); hc gpu-operator https://helm.ngc.nvidia.com/nvidia | kubectl create --dry-run=server ${AS[*]} -f -"
expect allow "student HelmChart: Kueue (OCI)"                 bash -c "$(declare -f hc); hc oci://registry.k8s.io/kueue/charts/kueue '' | kubectl create --dry-run=server ${AS[*]} -f -"
expect deny  "student HelmChart: other chart"                 bash -c "$(declare -f hc); hc nginx https://charts.bitnami.com/bitnami | kubectl create --dry-run=server ${AS[*]} -f -"

echo "== Node ($NODE)"
expect allow "student sets the MIG label"                     kubectl label node "$NODE" nvidia.com/mig.config=all-1g.5gb --overwrite --dry-run=server "${AS[@]}"
expect deny  "student sets another label"                     kubectl label node "$NODE" evil=yes --dry-run=server "${AS[@]}"
expect deny  "student adds a taint"                           kubectl taint node "$NODE" evil=yes:NoSchedule --dry-run=server "${AS[@]}"

echo
echo "Result: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
