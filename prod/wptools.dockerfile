####################################################
# wptools - database tooling sidecar
#
# The hardened WordPress runtime image (prod/wordpress.dockerfile) ships no
# MariaDB client, so `wp db` subcommands (query, export, import, cli, check,
# optimize, repair) cannot run there. Every other wp-cli command still works in
# the WordPress container, because that image does have a PHP CLI - only
# `wp db` shells out to the mysql binaries.
#
# This image runs as a sidecar in the same pod (and as a service in
# docker-compose locally), mounting the same /var/www/html volume so wp-cli can
# read wp-config.php for the database credentials.
#
# Why a sidecar rather than putting the client back in the WordPress image:
# containers in a pod share a network namespace but NOT a filesystem, and by
# default not a PID namespace either. A PHP RCE in the WordPress container
# therefore cannot execute this image's mysql binary.
#
# Usage:
#   kubectl -n wordpress-ms-prod exec deploy/wordpress-ms -c wptools -- wp db query "SELECT 1"
#   docker compose exec wptools wp db query "SELECT 1"
# ##################################################

FROM alpine:3.24

# The oldest PHP release this image may run (the same value as
# prod/wordpress.dockerfile). The check below fails the build if apk installed
# an older one. Declared before the apk add so changing it also rebuilds that
# layer instead of reusing a cached one with an older php85.
ARG PHP_MIN_VERSION=8.5.12

# mariadb-client provides mysql/mysqldump/mysqlcheck, which is what `wp db`
# shells out to. The php85-* set covers what wp-cli needs to bootstrap
# WordPress far enough to read wp-config.php and run the plugins' CLI code.
RUN apk add --no-cache \
        mariadb-client \
        php85 \
        php85-mysqli \
        php85-pdo \
        php85-pdo_mysql \
        php85-phar \
        php85-mbstring \
        php85-curl \
        php85-openssl \
        php85-simplexml \
        php85-xml \
        php85-dom \
        php85-tokenizer \
        php85-ctype \
        php85-iconv \
        php85-session \
        php85-fileinfo \
        php85-exif \
        php85-intl \
        php85-zip \
        php85-sodium \
        php85-posix \
        php85-xmlreader \
        php85-xmlwriter \
        php85-bcmath \
        php85-gd \
        php85-pecl-imagick \
        less \
        neovim \
        curl \
    && ln -sf /usr/bin/php85 /usr/local/bin/php

# Newer mariadb-client installs the mariadb-* binary names. wp-cli invokes
# mysql/mysqldump/mysqlcheck by name, so make sure those resolve.
RUN for b in mysql mysqldump mysqlcheck; do \
        if [ ! -e "/usr/bin/$b" ]; then \
            src="mariadb$(echo "$b" | sed 's/^mysql//')"; \
            [ -e "/usr/bin/$src" ] && ln -sf "/usr/bin/$src" "/usr/bin/$b"; \
        fi; \
    done; true

# PHP settings for wp-cli (see opt/php/wptools.ini). zz- sorts it after
# Alpine's own conf.d files, so its values win. The folder is named for the
# php85 packages: change it with them.
COPY opt/php/wptools.ini /etc/php85/conf.d/zz-wptools.ini

# The database has no TLS. The client would otherwise try it and fail. See
# both files.
COPY opt/mariadb/client-notls.cnf /etc/my.cnf.d/client-notls.cnf
COPY opt/wp-cli/wp-cli.yml /etc/wp-cli/config.yml
ENV WP_CLI_CONFIG_PATH=/etc/wp-cli/config.yml

# apk installs whatever php85 Alpine's index has on the day of the build, so
# this fails the build if that is older than PHP_MIN_VERSION.
RUN php -r ' \
        $min = getenv("PHP_MIN_VERSION"); \
        if (version_compare(PHP_VERSION, $min, "<")) { \
            fwrite(STDERR, "Alpine has PHP " . PHP_VERSION . ", older than " . $min . PHP_EOL); \
            exit(1); \
        } \
        echo "PHP " . PHP_VERSION . PHP_EOL;'

# wp-cli, pinned and checksum-verified (the same release as
# prod/wordpress.dockerfile). Bump both values together - wp-cli publishes the
# checksum alongside each release as wp-cli-<version>.phar.sha512.
ARG WP_CLI_VERSION=2.12.0
ARG WP_CLI_SHA512=be928f6b8ca1e8dfb9d2f4b75a13aa4aee0896f8a9a0a1c45cd5d2c98605e6172e6d014dda2e27f88c98befc16c040cbb2bd1bfa121510ea5cdf5f6a30fe8832
RUN curl -fsSL --retry 3 --retry-delay 2 --retry-all-errors -o /usr/local/bin/wp \
        "https://github.com/wp-cli/wp-cli/releases/download/v${WP_CLI_VERSION}/wp-cli-${WP_CLI_VERSION}.phar" \
    && echo "${WP_CLI_SHA512}  /usr/local/bin/wp" | sha512sum -c - \
    && chmod +x /usr/local/bin/wp

RUN apk del curl

# Scratch space for exports. Writing dumps into /var/www/html would put them
# under the webroot where nginx could serve them. In Kubernetes an emptyDir is
# mounted here.
#
# neovim writes state and cache under XDG paths below $HOME. UID 65532 has no
# passwd entry, so HOME is "/", which it cannot write to - hence pointing the
# writable XDG dirs at /scratch.
ENV XDG_DATA_HOME=/scratch/.local/share \
    XDG_STATE_HOME=/scratch/.local/state \
    XDG_CACHE_HOME=/scratch/.cache \
    EDITOR=nvim
RUN mkdir -p /scratch/.local/share /scratch/.local/state /scratch/.cache \
    && chown -R 65532:65532 /scratch

# `v` shorthand for nvim in interactive shells. ash only sources a startup file
# when $ENV names one; Alpine's /etc/profile sources /etc/profile.d/*.sh.
ENV ENV=/etc/profile
RUN printf 'alias v=nvim\n' > /etc/profile.d/nvim-alias.sh \
    && chmod 644 /etc/profile.d/nvim-alias.sh

WORKDIR /var/www/html

# Matches the WordPress container so files written here share ownership.
USER 65532

# Idle. The sidecar exists to be exec'd into, not to serve anything.
CMD ["tail", "-f", "/dev/null"]
