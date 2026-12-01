<?php
/**
 * Pod health endpoint.
 *
 * Served only on nginx's internal listener (port 8090), which the ingress
 * never routes, and denied by path on the public listener. Two depths, selected
 * by the WP_HEALTH_DEEP fastcgi_param rather than a query string, so a client
 * cannot ask for the expensive one:
 *
 *   /healthz        Shallow, and what the readiness probe reads. Proves
 *                   php-fpm dispatched to a worker and that this pod's webroot
 *                   holds a readable WordPress.
 *
 *                   Deliberately does NOT touch the database. Every pod shares
 *                   one database, so a database check here would mark the whole
 *                   Deployment unready in the same second and empty the
 *                   Service.
 *
 *   /healthz/deep   Shallow plus a real query, for manual checks and
 *                   monitoring. Never for a probe: a database outage should
 *                   raise an alarm, not remove capacity.
 *
 * Shallow never loads WordPress, because wpdb connects in its constructor -
 * booting core at all would make the shallow check fail whenever the database
 * is down, which is the one thing it exists to avoid.
 */

header('Content-Type: text/plain; charset=utf-8');
header('Cache-Control: no-store');

$root = __DIR__;
$deep = ($_SERVER['WP_HEALTH_DEEP'] ?? '') === '1';

// The entrypoint copies core out of /usr/src/wordpress into the emptyDir on
// every pod start. A pod that has not finished that copy, or whose volume is
// broken, fails here.
foreach (['wp-config.php', 'wp-load.php', 'wp-settings.php', 'wp-includes/version.php'] as $file) {
    if (!is_readable($root . '/' . $file)) {
        http_response_code(503);
        echo "fail: $file missing or unreadable - webroot not populated\n";
        return;
    }
}

// Confirms a real WordPress tree rather than files with the right names.
// version.php only defines globals, so no database connection is made.
require $root . '/wp-includes/version.php';

if (empty($wp_version)) {
    http_response_code(503);
    echo "fail: wp-includes/version.php defines no \$wp_version\n";
    return;
}

if (!$deep) {
    echo "ok: WordPress $wp_version, database not checked\n";
    return;
}

// Deep only from here.
//
// SHORTINIT stops WordPress after the database layer - no plugins, no theme.
// WP_INSTALLING stops ms-settings.php resolving the request host to a site in
// wp_blogs, so a Host header that is not a known site does not get a 302 from
// multisite before any query runs.
define('WP_INSTALLING', true);
define('SHORTINIT', true);
require $root . '/wp-load.php';

$wpdb = $GLOBALS['wpdb'] ?? null;

if (!$wpdb || (int) $wpdb->get_var('SELECT 1') !== 1) {
    http_response_code(503);
    echo "fail: database did not answer SELECT 1\n";
    return;
}

echo "ok: WordPress $wp_version, database answering\n";
