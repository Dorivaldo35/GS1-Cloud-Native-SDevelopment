#!/usr/bin/env bash
#
# Publica a imagem da app no Amazon ECR (item plus: Image Registry).
#
# Uso:
#   AWS_ACCOUNT_ID=123456789012 AWS_REGION=us-east-1 ECR_REPO=lunar-mission-control-app \
#     ./scripts/push-ecr.sh
#
# Pré-requisitos: AWS CLI configurada (aws configure), permissão de push no ECR,
# repositório ECR já criado (aws ecr create-repository --repository-name "$ECR_REPO").
#
set -euo pipefail

# Carrega IMAGE_NAME/IMAGE_TAG do .env, se existir.
if [ -f "$(dirname "$0")/../.env" ]; then
  set -a; . "$(dirname "$0")/../.env"; set +a
fi

: "${AWS_ACCOUNT_ID:?defina AWS_ACCOUNT_ID}"
: "${AWS_REGION:=us-east-1}"
: "${ECR_REPO:=${IMAGE_NAME:-lunar-mission-control-app}}"
: "${IMAGE_TAG:=1.0.0}"

REGISTRY="${AWS_ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
LOCAL_IMAGE="${IMAGE_NAME:-lunar-mission-control-app}:${IMAGE_TAG}"
REMOTE_IMAGE="${REGISTRY}/${ECR_REPO}:${IMAGE_TAG}"

echo ">> Login no ECR (${REGISTRY})"
aws ecr get-login-password --region "${AWS_REGION}" \
  | docker login --username AWS --password-stdin "${REGISTRY}"

echo ">> Tag ${LOCAL_IMAGE} -> ${REMOTE_IMAGE}"
docker tag "${LOCAL_IMAGE}" "${REMOTE_IMAGE}"

echo ">> Push ${REMOTE_IMAGE}"
docker push "${REMOTE_IMAGE}"

echo ">> OK. Imagem publicada em: ${REMOTE_IMAGE}"
