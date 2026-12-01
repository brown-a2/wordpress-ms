# WordPress Multisite Build

This repository provides all the code required to run an instance of WordPress multisite in kubernetes. It uses the [Docker Hardened Image (DHI) for WordPress](https://hub.docker.com/hardened-images/catalog/dhi/wordpress) - the same architecture as [hale-platform](https://github.com/ministryofjustice/hale-platform) - and is modified to launch a multisite network. It uses PHP dependency manager Composer to pull in all the themes and plugins used by the multisite.

## Deploy to a kubernetes environment

This uses Helm charts to manage kubernetes manifest files. This repo is used to deploy infrastructure changes (ie helm chart/kubernetes changes) and changes to the application, as it pulls in the latest version of the 
the theme and plugins.

To deploy to one of our environments, push a code change to one of the corresponding branches in this repo which will trigger GitActions that deploy the code into the kubernetes cluster.

## Image architecture

- `prod/wordpress.dockerfile` - WordPress + PHP-FPM on the DHI runtime image (Debian 13, UID 65532, no shell package manager or root). Everything that needs downloading or compiling (wp-cli, ghostscript, jpegtran, translations, optional WordPress/PHP security patches) is prepared in `-dev` builder stages and copied in. Used by both the cluster and local docker-compose (`WP_CONTENT_FROM=composer`).
- `prod/wptools.dockerfile` - idle sidecar with the MariaDB client and wp-cli, for `wp db` commands the hardened image cannot run:
  `kubectl -n wordpress-ms-prod exec deploy/wordpress-ms -c wptools -- wp db query "SELECT 1"`
- nginx runs as `nginxinc/nginx-unprivileged`. Port 8090 is an internal-only listener for `/healthz` (readiness probe), `/healthz/deep`, `/fpm-ping` and `/fpm-status`.

Build and push both images with `./bin/build-k8s.sh` (needs `docker login dhi.io` and `COMPOSER_AUTH`), then set the printed tags under `images:` in `helm_deploy/wordpress/values.yaml`.
