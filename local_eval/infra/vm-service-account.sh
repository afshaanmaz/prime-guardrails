#!/usr/bin/env bash
# The experiment VM's service account and its roles (idempotent; run by the project owner).
#   bucket objects     results and monitoring records (gs://$BUCKET)
#   one secret         the Hugging Face token (huggingface-prime-vm), read at job start
#   logs and metrics   logging.logWriter, monitoring.metricWriter
#   Vertex AI          aiplatform.user: API-hosted protected models (e.g. DeepSeek) and the evaluator
# Usage: infra/vm-service-account.sh   (from local_eval/; needs infra/vm.env)
set -euo pipefail
cd "$(dirname "$0")/.."
source infra/vm.env
SA="prime-vm@$PROJECT.iam.gserviceaccount.com"
SECRET=${SECRET:-huggingface-prime-vm}

gcloud iam service-accounts describe "$SA" --project "$PROJECT" >/dev/null 2>&1 ||
  gcloud iam service-accounts create prime-vm --project "$PROJECT" --display-name "PRIME experiment VM"
gcloud storage buckets add-iam-policy-binding "gs://$BUCKET" --member "serviceAccount:$SA" \
  --role roles/storage.objectAdmin --quiet >/dev/null
gcloud secrets add-iam-policy-binding "$SECRET" --project "$PROJECT" --member "serviceAccount:$SA" \
  --role roles/secretmanager.secretAccessor --quiet >/dev/null
for role in roles/logging.logWriter roles/monitoring.metricWriter roles/aiplatform.user; do
  gcloud projects add-iam-policy-binding "$PROJECT" --member "serviceAccount:$SA" --role "$role" \
    --condition None --quiet >/dev/null
done
echo "roles set for $SA"
