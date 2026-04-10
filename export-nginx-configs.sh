#!/usr/bin/env bash

set -euo pipefail

usage() {
  cat <<'USAGE'
Usage:
  export-nginx-configs.sh -b <bucket> -n <namespace> --pod <pod> \
    --aws-access-key-id <key> --aws-secret-access-key <secret> \
    --aws-region <region>

Example:
  export-nginx-configs.sh \
    -b my-bucket \
    -n spoke-system \
    --pod spoke-nginx-5f98544bfb-5zt76 \
    --aws-access-key-id AKIA... \
    --aws-secret-access-key xxxxx \
    --aws-region ap-southeast-1

Options:
  -b, --bucket                S3 bucket name (required)
  -n, --namespace             Kubernetes namespace (required)
      --pod                   Pod name in that namespace (required)
      --aws-access-key-id     AWS access key ID (required)
      --aws-secret-access-key AWS secret access key (required)
      --aws-region            AWS region (required)
  -h, --help                  Show this help
USAGE
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Error: required command not found: $1" >&2
    exit 1
  fi
}

S3_BUCKET=""
NAMESPACE=""
POD_NAME=""
AWS_ACCESS_KEY_ID_ARG=""
AWS_SECRET_ACCESS_KEY_ARG=""
AWS_REGION_ARG=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    -b|--bucket)
      S3_BUCKET="${2:-}"
      shift 2
      ;;
    -n|--namespace)
      NAMESPACE="${2:-}"
      shift 2
      ;;
    --pod)
      POD_NAME="${2:-}"
      shift 2
      ;;
    --aws-access-key-id)
      AWS_ACCESS_KEY_ID_ARG="${2:-}"
      shift 2
      ;;
    --aws-secret-access-key)
      AWS_SECRET_ACCESS_KEY_ARG="${2:-}"
      shift 2
      ;;
    --aws-region)
      AWS_REGION_ARG="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ -z "$S3_BUCKET" ]]; then
  echo "Error: --bucket is required." >&2
  exit 1
fi

if [[ -z "$NAMESPACE" ]]; then
  echo "Error: --namespace is required." >&2
  exit 1
fi

if [[ -z "$POD_NAME" ]]; then
  echo "Error: --pod is required." >&2
  exit 1
fi

if [[ -z "$AWS_ACCESS_KEY_ID_ARG" ]]; then
  echo "Error: --aws-access-key-id is required." >&2
  exit 1
fi

if [[ -z "$AWS_SECRET_ACCESS_KEY_ARG" ]]; then
  echo "Error: --aws-secret-access-key is required." >&2
  exit 1
fi

if [[ -z "$AWS_REGION_ARG" ]]; then
  echo "Error: --aws-region is required." >&2
  exit 1
fi

require_cmd kubectl
require_cmd aws

timestamp="$(date +%Y%m%d_%H%M%S)"
file_name="${NAMESPACE}_${POD_NAME}_${timestamp}.conf"
local_path="./${file_name}"
s3_path="s3://${S3_BUCKET}/${file_name}"

run_aws() {
  env \
    "AWS_ACCESS_KEY_ID=$AWS_ACCESS_KEY_ID_ARG" \
    "AWS_SECRET_ACCESS_KEY=$AWS_SECRET_ACCESS_KEY_ARG" \
    "AWS_REGION=$AWS_REGION_ARG" \
    aws "$@"
}

fallback_dump_cmd='
if [ -d /etc/nginx ]; then
  echo "# fallback: nginx -T failed, dumping /etc/nginx/*.conf files"
  found=0
  while IFS= read -r f; do
    found=1
    echo
    echo "##### FILE: ${f} #####"
    cat "${f}" || true
  done <<EOF
$(find /etc/nginx -type f -name "*.conf" 2>/dev/null | sort)
EOF
  if [ "$found" -eq 0 ]; then
    echo "No .conf files found under /etc/nginx" >&2
    exit 1
  fi
else
  echo "/etc/nginx directory not found" >&2
  exit 1
fi
'

echo "Checking pod: namespace=${NAMESPACE}, pod=${POD_NAME}"
if ! kubectl get pod -n "$NAMESPACE" "$POD_NAME" >/dev/null 2>&1; then
  echo "Error: pod '$POD_NAME' not found in namespace '$NAMESPACE'." >&2
  exit 1
fi

extract_cmd='
if command -v nginx >/dev/null 2>&1; then
  nginx -T 2>&1
elif [ -x /usr/sbin/nginx ]; then
  /usr/sbin/nginx -T 2>&1
elif [ -x /usr/local/nginx/sbin/nginx ]; then
  /usr/local/nginx/sbin/nginx -T 2>&1
else
  echo "nginx binary not found in this container" >&2
  exit 127
fi
'

containers="$(kubectl get pod -n "$NAMESPACE" "$POD_NAME" -o jsonpath='{.spec.containers[*].name}')"
if [[ -z "$containers" ]]; then
  echo "Error: could not read containers from pod '$POD_NAME'." >&2
  exit 1
fi

success_container=""
last_rc=1

echo "Running nginx -T..."
for container in $containers; do
  echo "Trying container: $container"
  set +e
  kubectl exec -n "$NAMESPACE" "$POD_NAME" -c "$container" -- sh -c "$extract_cmd" >"$local_path" 2>&1
  rc=$?
  set -e

  if [[ $rc -eq 0 ]]; then
    success_container="$container"
    last_rc=0
    break
  fi

  # Keep trying other containers; preserve output from the last attempt.
  last_rc=$rc
done

if [[ $last_rc -ne 0 ]]; then
  echo "Warning: nginx -T failed on all containers. Trying fallback file dump..."
  set +e
  kubectl exec -n "$NAMESPACE" "$POD_NAME" -c "${containers%% *}" -- sh -c "$fallback_dump_cmd" >"$local_path" 2>&1
  fallback_rc=$?
  set -e
  if [[ $fallback_rc -ne 0 || ! -s "$local_path" ]]; then
    echo "Error: fallback dump also failed for pod '$POD_NAME'." >&2
    exit 1
  fi
  echo "Fallback config dump collected successfully."
fi

if [[ -n "$success_container" ]]; then
  echo "Config extracted from container: $success_container"
fi

echo "Uploading to S3..."
run_aws s3 cp "$local_path" "$s3_path" >/dev/null

echo "Done."
echo "Saved locally: $local_path"
echo "Uploaded to:   $s3_path"
