# Windows bundles

Windows builds are a repackaging experiment, not a `php-builds` compile. A manual
workflow downloads the official NTS x64 zip for the selected PHP line from
[windows.php.net](https://windows.php.net/download/), verifies the upstream
SHA-256 from `releases.json`, and adds a relocatable launcher, a `php.ini`, a
manifest, and `SHA256SUMS`.

Supported lines are PHP 8.1 through 8.6, x64 NTS only. The official zip is used
as-is apart from the launcher, configuration, metadata, and the rename described
below.

## Quick start

Extract the release zip and keep the top-level folder:

```powershell
Expand-Archive .\php-8.5.13-windows-x64-nts.zip -DestinationPath .
cd .\php-8.5.13-windows-x64-nts
.\php.bat -v
.\php.bat -m
```

The Microsoft Visual C++ v14 Redistributable (x64) is required:

<https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist>

Copying the folder to another path keeps the launcher and configuration working.
PHP can still use the system temp directory for session, upload and temporary
files.

## Why php.bat

PHP on Windows resolves a relative `extension_dir` against the current working
directory. A plain `extension_dir = "ext"` would therefore depend on where the
user starts PHP. The bundle uses:

```ini
extension_dir = "${PHP_BUILDS_ROOT}ext"
```

`php.bat` computes `PHP_BUILDS_ROOT` from `%~dp0` and also sets `PHPRC` and an
empty `PHP_INI_SCAN_DIR`. The original `php.exe` is renamed to `php.real.exe`,
because Windows would otherwise prefer `php.exe` over `php.bat` in `PATHEXT`.
`phar.phar.bat` is updated to call `php.bat`.

Use `php.bat` as the CLI entry point. `php.real.exe` is an implementation
detail; calling it directly bypasses the environment and can produce a broken
`extension_dir`.

`php-cgi.exe`, `phpdbg.exe`, and `php-win.exe` are not wrapped. This bundle
targets the CLI.

## PIE

PIE on Windows installs precompiled DLLs; it does not compile the extension.
Use the bundle's launcher and point PIE at `php.real.exe`:

```powershell
curl.exe -fsSL -o pie.phar https://github.com/php/pie/releases/download/1.5.5/pie.phar
.\php.bat pie.phar -n install --with-php-path="$PWD\php.real.exe" xdebug/xdebug:3.5.3
.\php.bat -r "echo phpversion('xdebug');"
```

Only extensions that publish Windows binaries can be installed this way. The
bundle has no headers or `phpize`, so source builds on Windows are outside its
scope.

## Extensions not enabled by default

Some DLLs stay in `ext/` but have no `extension=` line:

- `php_snmp.dll` needs MIB files. Loading it without them writes `C:\usr\snmp`
  and prints MIB warnings.
- `php_pdo_firebird.dll` needs `fbclient.dll`.
- `oci8_19.dll` and `pdo_oci.dll` (PHP 8.1) need the Oracle Client.
- `php_imap.dll` (PHP 8.1) needs an IMAP c-client.

Enable one only after providing its runtime dependency.

The workflow verifies Xdebug 3.5.3 through PIE on PHP 8.1 through 8.5. PHP 8.6
skips that check because no stable Windows Xdebug asset exists yet.

## Verification

The workflow tests the packaged folder and a copy moved to a different path.
The checks cover:

- `php.bat -v` and an exact PHP version match.
- `php.bat -m`, with no startup warnings or missing required modules.
- The loaded `php.ini` and an absolute `extension_dir` inside the bundle.
- A functional smoke script for SQLite, OpenSSL, mbstring, intl, GD, zip, curl,
  and the other bundled extensions.
- Running `php.bat` from a different working directory.
- PIE installation and loading of Xdebug, when the PHP line supports it.

With `release: true`, the job publishes a draft, uploads the zip and
`SHA256SUMS`, downloads the asset again, repeats the checks on the downloaded
file, and only then flips the release to a prerelease. A failure leaves the
release as a draft.

## Releases

Windows assets use a separate tag:

```text
php-<version>-windows
```

The asset name is:

```text
php-<version>-windows-x64-nts.zip
```

This does not replace the Linux/macOS release tagged `php-<version>`.

The bundle contains the upstream PHP `license.txt` and `readme-redist-bins.txt`.
The PHP license permits redistribution; bundled components keep their own terms.
