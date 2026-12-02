<?php

declare(strict_types=1);

$required = [
    'bz2', 'curl', 'dba', 'exif', 'gd', 'gettext', 'gmp', 'intl', 'ldap',
    'mbstring', 'mysqli', 'openssl', 'pdo_mysql', 'pdo_pgsql', 'pdo_sqlite',
    'pgsql', 'sockets', 'sodium', 'soap', 'tidy', 'xsl', 'zip',
];

$missing = array_values(array_filter(
    $required,
    static fn (string $extension): bool => !extension_loaded($extension),
));
if ($missing !== []) {
    fwrite(STDERR, 'Missing extensions: ' . implode(', ', $missing) . PHP_EOL);
    exit(1);
}

$checks = [];
try {
    $pdo = new PDO('sqlite::memory:');
    $checks['pdo_sqlite'] = (int) $pdo->query('SELECT 1')->fetchColumn() === 1;
} catch (Throwable $error) {
    $checks['pdo_sqlite'] = false;
}

$checks['openssl'] = openssl_encrypt('test', 'aes-128-cbc', '0123456789abcdef', 0, '0123456789abcdef') !== false;
$checks['mbstring'] = mb_strlen('hello') === 5;
$checks['intl'] = class_exists(IntlDateFormatter::class);
$checks['gd'] = function_exists('imagecreatetruecolor');
$checks['zip'] = class_exists(ZipArchive::class);
$checks['curl'] = function_exists('curl_init');
$checks['gmp'] = function_exists('gmp_add');
$checks['sodium'] = function_exists('sodium_crypto_box_keypair');
$checks['tidy'] = class_exists(tidy::class);
$checks['xsl'] = class_exists(XSLTProcessor::class);
$checks['ldap'] = function_exists('ldap_connect');
$checks['soap'] = class_exists(SoapClient::class);
$checks['exif'] = function_exists('exif_read_data');
$checks['gettext'] = function_exists('gettext');
$checks['sockets'] = function_exists('socket_create');
$checks['bz2'] = function_exists('bzcompress');
$checks['dba'] = function_exists('dba_open');

$failed = array_keys(array_filter($checks, static fn (bool $ok): bool => !$ok));
if ($failed !== []) {
    fwrite(STDERR, 'Failed checks: ' . implode(', ', $failed) . PHP_EOL);
    exit(1);
}

echo json_encode(['php' => PHP_VERSION, 'checks' => $checks], JSON_THROW_ON_ERROR), PHP_EOL;
