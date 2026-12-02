[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Root,
    [Parameter(Mandatory)][string]$Version,
    [string]$PiePhar,
    [string]$PiePackage = 'xdebug/xdebug:3.5.3'
)

$ErrorActionPreference = 'Stop'

$Root = (Resolve-Path -LiteralPath $Root).Path
$php = Join-Path $Root 'php.bat'
$real = Join-Path $Root 'php.real.exe'

if (-not (Test-Path -LiteralPath $php)) {
    throw "Missing launcher: $php"
}
if (-not (Test-Path -LiteralPath $real)) {
    throw "Missing binary: $real"
}
if (Test-Path -LiteralPath (Join-Path $Root 'php.exe')) {
    throw 'php.exe must be renamed to php.real.exe so php.bat wins in PATHEXT'
}

function Invoke-Php {
    param([string[]]$Arguments)
    $output = & $php @Arguments 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "php $($Arguments -join ' ') failed with exit $LASTEXITCODE`n$($output -join "`n")"
    }
    return ($output -join "`n")
}

$actualVersion = (Invoke-Php @('-r', 'echo PHP_VERSION;')).Trim()
if ($actualVersion -ne $Version) {
    throw "Expected PHP $Version, got $actualVersion"
}

$modules = Invoke-Php @('-m')
if ($modules -match 'PHP Startup|Warning:|Fatal error|Unable to load dynamic library') {
    throw "PHP reported a startup problem:`n$modules"
}
$required = @(
    'curl', 'gd', 'intl', 'mbstring', 'openssl', 'pdo_mysql', 'pdo_pgsql',
    'pdo_sqlite', 'mysqli', 'pgsql', 'sodium', 'zip', 'xsl', 'tidy', 'ldap',
    'soap', 'exif', 'gettext', 'sockets', 'bz2', 'dba', 'gmp'
)
foreach ($module in $required) {
    if ($modules -notmatch "(?im)^\s*$([regex]::Escape($module))\s*$") {
        throw "Missing PHP module: $module"
    }
}

$ini = Invoke-Php @('--ini')
$iniMatch = [regex]::Match($ini, '(?m)^Loaded Configuration File:\s*(.+?)\s*$')
if (-not $iniMatch.Success) {
    throw "Could not find the loaded php.ini:`n$ini"
}
$loadedIni = $iniMatch.Groups[1].Value.Trim().Trim('"')
if ($loadedIni -eq '(none)') {
    throw 'PHP did not load a php.ini'
}
if (-not ([IO.Path]::GetFullPath($loadedIni)).Equals((Join-Path $Root 'php.ini'), [StringComparison]::OrdinalIgnoreCase)) {
    throw "Unexpected php.ini: $loadedIni"
}

$extensionDir = (Invoke-Php @('-r', "echo ini_get('extension_dir');")).Trim()
$extensionDir = [IO.Path]::GetFullPath($extensionDir)
if (-not $extensionDir.StartsWith($Root, [StringComparison]::OrdinalIgnoreCase)) {
    throw "extension_dir is outside the bundle: $extensionDir"
}

$smoke = Join-Path $PSScriptRoot 'windows-smoke.php'
if (-not (Test-Path -LiteralPath $smoke)) {
    throw "Missing smoke fixture: $smoke"
}
$smokeOutput = Invoke-Php @($smoke)
$smokeJson = $smokeOutput | ConvertFrom-Json

$originalLocation = Get-Location
Push-Location ([IO.Path]::GetTempPath())
try {
    $fromTemp = (Invoke-Php @('-r', 'echo PHP_VERSION;')).Trim()
} finally {
    Pop-Location
}
if ($fromTemp -ne $Version) {
    throw "php.bat failed from another working directory: $fromTemp"
}

Write-Output "php=$actualVersion"
Write-Output "extension_dir=$extensionDir"
Write-Output "smoke=$($smokeJson | ConvertTo-Json -Compress)"

if ($PiePhar) {
    if ($Version -match '^8\.6\.') {
        Write-Output 'pie=skipped (no stable Windows Xdebug asset for PHP 8.6 yet)'
        return
    }
    $pie = (Resolve-Path -LiteralPath $PiePhar).Path
    $pieOutput = & $php $pie -n install --with-php-path="$real" $PiePackage 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "PIE install failed with exit $LASTEXITCODE`n$($pieOutput -join "`n")"
    }
    $xdebug = (Invoke-Php @('-r', "echo phpversion('xdebug') ?: '';")).Trim()
    if (-not $xdebug) {
        throw "PIE finished but Xdebug did not load:`n$($pieOutput -join "`n")"
    }
    Write-Output "pie=xdebug $xdebug"
}
