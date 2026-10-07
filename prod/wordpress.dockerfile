# Base WordPress image version
ARG WORDPRESS_VERSION=7.1.2

# WordPress core patch. When PATCH_WORDPRESS_VERSION is set, the image runs that
# WordPress release instead of the one in the base image: the core-patch stage
# downloads it and the final stage copies its files over the base image's core.
# This is for a WordPress release (e.g. a security release) that Docker Hub has
# not published an official image for yet. Once it is published, set
# WORDPRESS_VERSION to it and empty both PATCH ARGs below. The build fails if
# PATCH_WORDPRESS_VERSION is not newer than WORDPRESS_VERSION, because the patch
# would then downgrade core.
#
# wordpress.org publishes a SHA-1 for each release
# (https://wordpress.org/wordpress-<version>.zip.sha1), not a SHA-256. To pin a
# release, download the .zip, check it against that SHA-1, then put its
# sha256sum here. Change the two ARGs together.
ARG PATCH_WORDPRESS_VERSION=7.1.3
ARG PATCH_WORDPRESS_SHA256=eb58a90ed55147f90f7bd55d0d3334960a69b7e8a4cc142c8ddfea8965218227

# Core patch stage: stages PATCH_WORDPRESS_VERSION's wp-admin, wp-includes and
# top-level files in /tmp/core. The release's wp-content (default themes,
# Akismet, Hello Dolly) is left out so wp-content is the same with or without
# the patch. With PATCH_WORDPRESS_VERSION empty, /tmp/core stays empty and the
# COPY in the final stage changes nothing.
#
# The RUN fails if:
#   - PATCH_WORDPRESS_VERSION is not newer than WORDPRESS_VERSION.
#   - the download does not match PATCH_WORDPRESS_SHA256.
#   - a file in the base image's wp-admin or wp-includes is not in the release.
#     COPY adds and replaces files but cannot delete them, so a file the
#     release removed would otherwise stay in the image.
#   - the release's version.php does not report PATCH_WORDPRESS_VERSION.
FROM wordpress:${WORDPRESS_VERSION}-php8.5-fpm-alpine AS core-patch

ARG WORDPRESS_VERSION
ARG PATCH_WORDPRESS_VERSION
ARG PATCH_WORDPRESS_SHA256

RUN set -eux; \
    mkdir -p /tmp/core; \
    if [ -n "${PATCH_WORDPRESS_VERSION}" ]; then \
        apk add --no-cache coreutils unzip; \
        newest=$(printf '%s\n%s\n' "${WORDPRESS_VERSION}" "${PATCH_WORDPRESS_VERSION}" | sort -V | tail -n1); \
        if [ "${PATCH_WORDPRESS_VERSION}" = "${WORDPRESS_VERSION}" ] || [ "${newest}" != "${PATCH_WORDPRESS_VERSION}" ]; then \
            echo "PATCH_WORDPRESS_VERSION (${PATCH_WORDPRESS_VERSION}) is not newer than WORDPRESS_VERSION (${WORDPRESS_VERSION}). Empty it."; \
            exit 1; \
        fi; \
        echo "Patching WordPress core from ${WORDPRESS_VERSION} to ${PATCH_WORDPRESS_VERSION}"; \
        curl -fsSL --retry 3 --retry-delay 2 --retry-all-errors -o /tmp/wordpress.zip \
            "https://wordpress.org/wordpress-${PATCH_WORDPRESS_VERSION}.zip"; \
        echo "${PATCH_WORDPRESS_SHA256}  /tmp/wordpress.zip" | sha256sum -c -; \
        unzip -q /tmp/wordpress.zip -d /tmp/release; \
        (cd /usr/src/wordpress && find wp-admin wp-includes -type f) > /tmp/base-files; \
        missing=$(while read -r f; do [ -e "/tmp/release/wordpress/$f" ] || echo "  $f"; done < /tmp/base-files); \
        if [ -n "${missing}" ]; then \
            echo "Files in the ${WORDPRESS_VERSION} core that ${PATCH_WORDPRESS_VERSION} does not have:"; \
            echo "${missing}"; \
            exit 1; \
        fi; \
        grep -qF "\$wp_version = '${PATCH_WORDPRESS_VERSION}';" /tmp/release/wordpress/wp-includes/version.php \
            || { echo "version.php in the download is not ${PATCH_WORDPRESS_VERSION}"; exit 1; }; \
        rm -rf /tmp/release/wordpress/wp-content; \
        cp -a /tmp/release/wordpress/. /tmp/core/; \
        rm -rf /tmp/wordpress.zip /tmp/release /tmp/base-files; \
    fi

# Base WordPress image
FROM wordpress:${WORDPRESS_VERSION}-php8.5-fpm-alpine

# Environment variables
ENV PHP_INI_DIR=/usr/local/etc/php

# WordPress core patch from the core-patch stage (empty when
# PATCH_WORDPRESS_VERSION is empty)
COPY --from=core-patch --chown=www-data:www-data /tmp/core/ /usr/src/wordpress/

# Install additional Alpine packages and wp-cli
RUN set -eux; \
    apk update && \
    apk add --no-cache less mariadb-client libjpeg-turbo-utils && \
    curl -o /usr/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar && \
    chmod +x /usr/bin/wp && \
    addgroup -g 1001 wp && \
    adduser -G wp -g "WordPress User" -s /bin/sh -D wp && \
    adduser wp www-data && \
    apk cache clean

# Add PHP multisite supporting files
COPY opt/php/load.php /usr/src/wordpress/wp-content/mu-plugins/load.php
COPY opt/php/application.php /usr/src/wordpress/wp-content/mu-plugins/application.php
COPY opt/php/error-handling.php /usr/src/wordpress/error-handling.php
COPY opt/php/www.conf /usr/local/etc/php-fpm.d/www.conf
COPY opt/php/wp-cron-multisite.php /usr/src/wordpress/wp-cron-multisite.php
COPY opt/php/php.ini $PHP_INI_DIR/conf.d/

# Setup WordPress multisite and network scripts
COPY opt/scripts/multisite-entrypoint.sh /usr/local/bin/multisite-entrypoint.sh
COPY opt/scripts/startup-patch.sh /usr/local/bin/startup-patch.sh
COPY opt/scripts/config.sh /usr/local/bin/config.sh

# Copy generated Composer artifacts and wp-content from the builder stage
COPY /vendor /usr/src/wordpress/wp-content/vendor
COPY /wordpress/wp-content/mu-plugins /usr/src/wordpress/wp-content/mu-plugins
COPY /wordpress/wp-content/plugins /usr/src/wordpress/wp-content/plugins
COPY /wordpress/wp-content/themes /usr/src/wordpress/wp-content/themes

# Create new user to run the container as non-root
RUN chown www-data:www-data /usr/local/bin/docker-entrypoint.sh

# Set permissions for scripts and WordPress content
RUN set -eux; \
    chmod +x /usr/local/bin/multisite-entrypoint.sh /usr/local/bin/startup-patch.sh /usr/local/bin/config.sh && \
    mkdir -p /usr/src/wordpress/wp-content/uploads && \
    chown -R www-data:www-data /usr/src/wordpress/wp-content

# Overwrite official WP image ENTRYPOINT (docker-entrypoint.sh)
ENTRYPOINT ["/usr/local/bin/multisite-entrypoint.sh"]

# Run as non-root user
USER www-data

