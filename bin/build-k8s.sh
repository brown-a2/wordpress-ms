#!/bin/bash
# Builds and pushes the WordPress and wptools images for the k8s cluster.
# Run from the repo root: ./bin/build-k8s.sh
#
# Needs:
#   export COMPOSER_AUTH='{"github-oauth":{"github.com":"<token>"}}'
#   docker login dhi.io   (the WordPress image is built on a Docker Hardened Image)

set -euo pipefail

# Keep in step with the ARGs at the top of prod/wordpress.dockerfile.
WORDPRESS_VERSION=$(sed -n 's/^ARG WORDPRESS_VERSION=//p' prod/wordpress.dockerfile)
PHP_VERSION=$(sed -n 's/^ARG PHP_VERSION=//p' prod/wordpress.dockerfile)

composer install --no-dev --prefer-dist --optimize-autoloader

TIMESTAMP=$(date +%Y%m%d%H%M%S)
TAG="${WORDPRESS_VERSION}-php${PHP_VERSION}-fpm-dhi-${TIMESTAMP}"

WP_IMAGE="browna2/wordpress-ms:${TAG}"
WPTOOLS_IMAGE="browna2/wordpress-ms-wptools:${TAG}"

docker buildx build \
  --platform linux/arm64 \
  --pull \
  --no-cache \
  -t "${WP_IMAGE}" \
  -f prod/wordpress.dockerfile \
  --load \
  .

docker buildx build \
  --platform linux/arm64 \
  --pull \
  --no-cache \
  -t "${WPTOOLS_IMAGE}" \
  -f prod/wptools.dockerfile \
  --load \
  .

docker push "${WP_IMAGE}"
docker push "${WPTOOLS_IMAGE}"

echo
echo "Pushed. Set these in helm_deploy/wordpress/values.yaml:"
echo "  images:"
echo "    wordpress: ${WP_IMAGE}"
echo "    wptools: ${WPTOOLS_IMAGE}"
