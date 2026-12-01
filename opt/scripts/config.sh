#!/bin/bash

# Exit script if any command fails
set -e

# **Multisite Configuration**
# Set up the WordPress multisite configuration and define current site settings
wp config set MULTISITE true --raw
wp config set WP_ALLOW_MULTISITE true --raw
wp config set BLOG_ID_CURRENT_SITE 1 --raw
wp config set SITE_ID_CURRENT_SITE 1 --raw
wp config set SUBDOMAIN_INSTALL true --raw
wp config set DOMAIN_CURRENT_SITE "\$_SERVER['SERVER_NAME']" --raw

# **Cookie and Path Settings**
# Configure cookie settings for WordPress to manage user sessions and paths
wp config set COOKIE_DOMAIN false --raw
wp config set ADMIN_COOKIE_PATH "/"
wp config set COOKIEPATH "/"
wp config set SITECOOKIEPATH "/"

# **Environment and Update Settings**
# Define environment type and manage automatic updates and SSL settings for admin
wp config set WP_ENVIRONMENT_TYPE "\$_SERVER['WP_ENVIRONMENT_TYPE']" --raw
wp config set AUTOMATIC_UPDATER_DISABLED true --raw
# Blocks anything that creates, deletes or updates core, plugin or theme files
# at runtime: the plugin and theme installers, the updaters, and the built-in
# file editors. Every plugin and theme arrives through composer and an image
# build, and the webroot is an emptyDir, so anything installed at runtime is
# lost on the next pod start anyway. Closes the code-execution path a
# compromised admin account would otherwise have.
#
# Uploads are excepted by core, so media is unaffected. Language packs are
# not: they are baked into the image instead (WP_LOCALES in
# prod/wordpress.dockerfile).
wp config set DISALLOW_FILE_MODS true --raw
wp config set FORCE_SSL_ADMIN true --raw

# **SMTP Config**
wp config set SMTP_HOST "\$_SERVER['SMTP_HOST']" --raw
wp config set SMTP_PORT "\$_SERVER['SMTP_PORT']" --raw
wp config set SMTP_AUTH "filter_var(\$_SERVER['SMTP_AUTH'], FILTER_VALIDATE_BOOLEAN)" --raw
wp config set SMTP_SECURE "\$_SERVER['SMTP_SECURE']" --raw
wp config set SMTP_USERNAME "\$_SERVER['SMTP_USERNAME']" --raw
wp config set SMTP_PASSWORD "\$_SERVER['SMTP_PASSWORD']" --raw
wp config set SMTP_FROM "no-reply@totoro-ox.net"
wp config set SMTP_FROM_NAME "Totoro Mailer"

# **S3 Uploads Configuration**
# Configure the S3 settings for uploads, including the bucket, region, and access credentials
wp config set S3_UPLOADS_BUCKET "\$_SERVER['S3_UPLOADS_BUCKET']" --raw
wp config set S3_UPLOADS_REGION "\$_SERVER['S3_UPLOADS_REGION']" --raw
wp config set S3_UPLOADS_KEY "\$_SERVER['S3_UPLOADS_KEY']" --raw
wp config set S3_UPLOADS_SECRET "\$_SERVER['S3_UPLOADS_SECRET']" --raw
wp config set S3_UPLOADS_USE_INSTANCE_PROFILE "\$_SERVER['S3_UPLOADS_USE_INSTANCE_PROFILE']" --raw

# **Performance and Debugging Settings**
# Enable Query Monitor capabilities and configure caching
wp config set QM_ENABLE_CAPS_PANEL true --raw
wp config set WP_CACHE true --raw

# **Timezone and Database Settings**
# Set the timezone for WordPress to "Europe/London" and disable SSL for database connections
wp config set WP_TIMEZONE "'Europe/London'" --raw
wp config set MYSQL_CLIENT_FLAGS 0 --raw

#WP core install
wp core multisite-install --title="WordPress MS Build" \
    --admin_user="${WORDPRESS_ADMIN_USER}" \
    --admin_email="${WORDPRESS_ADMIN_EMAIL}" \
    --admin_password="${WORDPRESS_ADMIN_PASSWORD}" \
    --url="${SERVER_NAME}" \
    --skip-config \
    --skip-email \
    --quiet;

# Run DB check and update, but only when the schema is actually behind.
#
# `wp core update-db --network` walks every site in the network on every pod
# start, before php-fpm can listen, and several pods can run it at once against
# one database. Comparing the code's $wp_db_version against the stored option
# skips the walk when there is nothing to do. If the comparison fails for any
# reason the values will not match and the walk runs, which is the safe
# direction.
CODE_DB_VERSION=$(wp eval 'global $wp_db_version; echo $wp_db_version;' --skip-plugins --skip-themes 2>/dev/null || echo "unknown")
SITE_DB_VERSION=$(wp option get db_version --skip-plugins --skip-themes 2>/dev/null || echo "unset")

if [ "$CODE_DB_VERSION" = "$SITE_DB_VERSION" ]; then
    echo "Database already at version ${SITE_DB_VERSION}, skipping the network upgrade"
else
    echo "Database at ${SITE_DB_VERSION}, code expects ${CODE_DB_VERSION} - upgrading the network"
    wp core update-db --network --url="${SERVER_NAME}"
fi

# Delete default installed core themes and plugins
# Tolerant of the theme being absent, so a base image that stops shipping it
# cannot fail start-up (this script runs under set -e).
if wp theme is-installed twentytwentythree; then
    wp theme delete twentytwentythree
fi

exec "$@"

