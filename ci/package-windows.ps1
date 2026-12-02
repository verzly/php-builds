[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][string]$OfficialZip,
    [Parameter(Mandatory)][string]$OutputDir,
    [Parameter(Mandatory)][string]$SourceUrl,
    [Parameter(Mandatory)][string]$SourceSha256
)

$ErrorActionPreference = 'Stop'

if ($Version -notmatch '^\d+\.\d+\.\d+$') {
    throw "Invalid PHP version: $Version"
}
if ($SourceSha256 -notmatch '^[0-9a-fA-F]{64}$') {
    throw "Invalid source SHA256: $SourceSha256"
}

function Assert-Sha256 {
    param([string]$Path, [string]$Expected)
    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $Expected.ToLowerInvariant()) {
        throw "SHA256 mismatch for $Path`: expected $Expected, got $actual"
    }
}

Assert-Sha256 -Path $OfficialZip -Expected $SourceSha256

$bundleName = "php-$Version-windows-x64-nts"
$zipName = "$bundleName.zip"
$work = Join-Path $OutputDir $bundleName
$zipPath = Join-Path $OutputDir $zipName
$sumsPath = Join-Path $OutputDir 'SHA256SUMS'

if (Test-Path -LiteralPath $OutputDir) {
    Remove-Item -LiteralPath $OutputDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
New-Item -ItemType Directory -Force -Path $work | Out-Null

Expand-Archive -LiteralPath $OfficialZip -DestinationPath $work -Force

# PHP resolves a relative extension_dir against the current directory, so the
# launcher exports the bundle root and php.ini expands it. php.exe must not exist
# or Windows would prefer it over php.bat in PATHEXT.
$phpExe = Join-Path $work 'php.exe'
$phpReal = Join-Path $work 'php.real.exe'
if (-not (Test-Path -LiteralPath $phpExe)) {
    throw "The official archive does not contain php.exe"
}
Rename-Item -LiteralPath $phpExe -NewName 'php.real.exe'

$launcher = @'
@echo off
setlocal
set "PHP_BUILDS_ROOT=%~dp0"
set "PHPRC=%~dp0php.ini"
set "PHP_INI_SCAN_DIR="
"%~dp0php.real.exe" %*
exit /b %ERRORLEVEL%
'@
Set-Content -LiteralPath (Join-Path $work 'php.bat') -Value $launcher -Encoding ascii

$pharBat = Join-Path $work 'phar.phar.bat'
if (Test-Path -LiteralPath $pharBat) {
    $text = [IO.File]::ReadAllText($pharBat)
    [IO.File]::WriteAllText($pharBat, $text.Replace('php.exe', 'php.bat'), [Text.Encoding]::ASCII)
}

$iniSource = Join-Path $work 'php.ini-development'
$iniPath = Join-Path $work 'php.ini'
if (Test-Path -LiteralPath $iniSource) {
    Copy-Item -LiteralPath $iniSource -Destination $iniPath
} else {
    New-Item -ItemType File -Path $iniPath | Out-Null
}

$candidates = @(
    'bz2', 'com_dotnet', 'curl', 'dba', 'enchant', 'exif', 'ffi', 'fileinfo',
    'ftp', 'gd', 'gettext', 'gmp', 'intl', 'ldap', 'mbstring', 'mysqli',
    'odbc', 'openssl', 'pdo_mysql', 'pdo_odbc', 'pdo_pgsql', 'pdo_sqlite',
    'pgsql', 'shmop', 'soap', 'sockets', 'sodium', 'sqlite3',
    'sysvshm', 'tidy', 'xsl', 'zip'
)

$enabled = @()
$iniLines = @('', '; --- php-builds Windows bundle ---', 'extension_dir = "${PHP_BUILDS_ROOT}ext"')
foreach ($extension in $candidates) {
    if (Test-Path -LiteralPath (Join-Path $work "ext/php_$extension.dll")) {
        $iniLines += "extension=php_$extension.dll"
        $enabled += $extension
    }
}
if (Test-Path -LiteralPath (Join-Path $work 'ext/php_opcache.dll')) {
    $iniLines += 'zend_extension=php_opcache.dll'
    $enabled += 'opcache'
}
Add-Content -LiteralPath $iniPath -Value $iniLines -Encoding ascii

$manifest = [ordered]@{
    php_version     = $Version
    platform        = 'windows-x64-nts'
    archive         = $zipName
    source          = 'official windows.php.net build, repackaged'
    source_url      = $SourceUrl
    source_sha256   = $SourceSha256.ToLowerInvariant()
    runtime         = 'Microsoft Visual C++ v14 Redistributable (x64)'
    launcher        = 'php.bat (sets PHP_BUILDS_ROOT and PHPRC; php.real.exe is the actual binary)'
    extension_note  = 'Shared DLLs enabled in php.ini; some extensions are static in older official builds.'
    extensions      = $enabled
    generated_at    = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
}
$manifestDir = Join-Path $work '.verzly'
New-Item -ItemType Directory -Force -Path $manifestDir | Out-Null
$manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $manifestDir 'manifest.json') -Encoding utf8

$readme = @"
PHP $Version for Windows x64 (NTS)
==================================

This folder is the official windows.php.net PHP $Version NTS x64 build,
repackaged by php-builds. It is not a php-builds compile.

Run php.bat, not php.real.exe. The launcher sets PHP_BUILDS_ROOT and PHPRC so
the folder keeps working after it is copied to another path.

Quick start (cmd.exe or PowerShell):

  .\php.bat -v
  .\php.bat -m
  .\php.bat --ini

Requires the Microsoft Visual C++ v14 Redistributable (x64):
https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist

PIE installs precompiled Windows DLLs; no C compiler is needed:

  .\php.bat pie.phar -n install --with-php-path="%CD%\php.real.exe" xdebug/xdebug:3.5.3
  .\php.bat -r "echo phpversion('xdebug');"

Only extensions that publish Windows binaries can be installed with PIE.
The include/phpize development files are not part of this bundle.

Source: $SourceUrl
Source SHA256: $($SourceSha256.ToLowerInvariant())
"@
Set-Content -LiteralPath (Join-Path $work 'README-WINDOWS.txt') -Value $readme -Encoding utf8

$resolvedRoot = (Resolve-Path -LiteralPath $work).Path
Compress-Archive -Path $resolvedRoot -DestinationPath $zipPath -CompressionLevel Optimal -Force

$zipHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText($sumsPath, "$zipHash  $zipName`n", [Text.Encoding]::ASCII)

Write-Output "bundle=$work"
Write-Output "archive=$zipPath"
Write-Output "sha256=$zipHash"
