#!/usr/bin/env bash
# Restore into a fresh kind cluster, with credentials that can only read backups and expire after an hour.
set -euo pipefail

account=$(aws sts get-caller-identity --query Account --output text)
creds=$(mktemp)
trap 'rm -f "$creds"' EXIT

# A separate role that can only read the backups: kind has no Pod Identity
aws sts assume-role --role-session-name restore-test \
  --role-arn "arn:aws:iam::${account}:role/velero-restore-test" --output json |
  jq -r '.Credentials | "[default]\naws_access_key_id=\(.AccessKeyId)\naws_secret_access_key=\(.SecretAccessKey)\naws_session_token=\(.SessionToken)"' > "$creds"

kind create cluster --name restore-test
velero install --wait --provider aws \
  --plugins velero/velero-plugin-for-aws:v1.12.2 \
  --bucket "${account}-velero-platform-prod" \
  --backup-location-config region=eu-west-1 \
  --secret-file "$creds" \
  --use-node-agent --use-volume-snapshots=false
kubectl -n velero patch backupstoragelocation default --type merge \
  -p '{"spec":{"accessMode":"ReadOnly"}}'
echo "waiting for Velero to read the bucket..." >&2   # once a minute
until kubectl -n velero get backups -o name | grep -q .; do sleep 5; done
velero backup get
# openbao's data is sealed by AWS KMS, it can't unseal on kind.
# Leaving out a namespace also leaves out the CRDs, unless you ask for cluster resources.
velero restore create test --from-schedule daily --exclude-namespaces openbao --include-cluster-resources --wait
velero restore describe test --details
kubectl -n api get pods,pvc
