#!/usr/bin/env bash
# Make a namespace, a quota and a short-lived kubeconfig for ONE student.
# Run on the admin machine, after: gcloud container clusters get-credentials ...
# Usage: ./student-access.sh alice 72h
set -euo pipefail
STUDENT="${1:?student name, e.g. alice}"
TTL="${2:-72h}"
NS="student-${STUDENT}"

kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n "$NS" create serviceaccount student --dry-run=client -o yaml | kubectl apply -f -

kubectl apply -f - <<YAML
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: student, namespace: $NS}
rules:
- apiGroups: ["", "apps", "batch"]
  resources: ["pods","pods/log","pods/exec","services","configmaps","deployments","jobs","events"]
  verbs: ["get","list","watch","create","update","patch","delete"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: student, namespace: $NS}
subjects: [{kind: ServiceAccount, name: student, namespace: $NS}]
roleRef: {kind: Role, name: student, apiGroup: rbac.authorization.k8s.io}
---
apiVersion: v1
kind: ResourceQuota
metadata: {name: gpu-quota, namespace: $NS}
spec:
  hard:
    requests.nvidia.com/gpu: "1"
    pods: "10"
YAML

TOKEN=$(kubectl -n "$NS" create token student --duration "$TTL")
SERVER=$(kubectl config view --minify -o jsonpath='{.clusters[0].cluster.server}')
CA=$(kubectl config view --minify --raw -o jsonpath='{.clusters[0].cluster.certificate-authority-data}')

OUT="kubeconfig-${STUDENT}.yaml"
cat > "$OUT" <<YAML
apiVersion: v1
kind: Config
clusters:
- name: gpu-course
  cluster: {server: $SERVER, certificate-authority-data: $CA}
users:
- name: $STUDENT
  user: {token: $TOKEN}
contexts:
- name: gpu-course
  context: {cluster: gpu-course, user: $STUDENT, namespace: $NS}
current-context: gpu-course
YAML
chmod 600 "$OUT"
echo "Wrote $OUT (expires in $TTL). Send it privately. Never commit it."
