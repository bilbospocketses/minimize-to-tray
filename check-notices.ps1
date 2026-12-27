#Requires -Version 5.1
<#
.SYNOPSIS
    Checks that the built packages carry the license texts, and that THIRD-PARTY-NOTICES.md names what is inside them.

.DESCRIPTION
    build.ps1 runs this after it has packed the release. It only reads. It fails, and names every fault, when:
      - LICENSE, THIRD-PARTY-NOTICES.md or .NET's own notices are missing in a package or differ from their originals;
      - the installer does not end with exactly the update package, or the source of AutoHotkey is missing in dist;
      - a package lacks a file of the list below or has one that is not in it, or the update helper names a library that is not;
      - a version in THIRD-PARTY-NOTICES.md is not the shipped one;
      - a crate that Velopack's programs name is not in THIRD-PARTY-NOTICES.md;
      - it found nothing to compare.

.PARAMETER DistDir
    The folder with the packages, dist/ by default.

.PARAMETER AhkVersion
    The version of the bundled AutoHotkey, as in the folder's name: v2.0.35.

.PARAMETER DotnetNotices
    .NET's THIRD-PARTY-NOTICES.TXT of the runtime that is in the update helper.

.PARAMETER RuntimeOf
    Only says which version of the .NET runtime is in this update helper.

.PARAMETER List
    Only lists the crates that Velopack's programs in DistDir name. For the next version of Velopack.
#>

[CmdletBinding(DefaultParameterSetName = 'Check')]
param(
    [Parameter(ParameterSetName = 'Check')][Parameter(ParameterSetName = 'List')][string]$DistDir,
    [Parameter(ParameterSetName = 'Check', Mandatory = $true)][string]$AhkVersion,
    [Parameter(ParameterSetName = 'Check', Mandatory = $true)][string]$DotnetNotices,
    [Parameter(ParameterSetName = 'Runtime', Mandatory = $true)][string]$RuntimeOf,
    [Parameter(ParameterSetName = 'List', Mandatory = $true)][switch]$List
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Add-Type -AssemblyName System.IO.Compression

# Not in the param block: started with -File, Windows PowerShell 5.1 does not know $PSScriptRoot there yet.
if (-not $PSBoundParameters.ContainsKey('DistDir')) { $DistDir = Join-Path $PSScriptRoot 'dist' }

# ---- What is in the packages: all of it, and nothing else -------------------
# A new file or library here means a new part: it belongs in THIRD-PARTY-NOTICES.md first.
$appId     = 'minimize-to-tray'
$appFolder = @{ portable = 'current/'; package = 'lib/app/' }
$appFiles  = @("$appId.exe", 'updater-helper.exe', 'sq.version', 'LICENSE', 'THIRD-PARTY-NOTICES.md')       # and .NET's notices
$otherFiles = @{
    portable = @('.portable', "$appId.exe", 'Update.exe')
    package  = @('[Content_Types].xml', "$appId.nuspec", 'setup.ico', '_rels/.rels', "lib/app/${appId}_ExecutionStub.exe", 'lib/app/Squirrel.exe')
}
$helperLibraries = @('updater-helper', 'Velopack', 'runtimepack.Microsoft.NETCore.App.Runtime.win-x64')

$latin = [System.Text.Encoding]::GetEncoding(28591)     # one character for each byte
$sha   = [System.Security.Cryptography.SHA256]::Create()
$faults = New-Object System.Collections.Generic.List[string]

function Get-Sum([byte[]]$bytes, [int]$from = 0) {
    [BitConverter]::ToString($sha.ComputeHash($bytes, $from, $bytes.Length - $from))
}

function Read-Archive([byte[]]$bytes) {
    # Every file in a zip: its name with forward slashes, and its bytes.
    $files = @{}
    $zip = New-Object System.IO.Compression.ZipArchive((New-Object System.IO.MemoryStream(, $bytes)), [System.IO.Compression.ZipArchiveMode]::Read)
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -match '[\\/]$') { continue }
            $to = New-Object System.IO.MemoryStream
            $from = $entry.Open()
            try { $from.CopyTo($to) } finally { $from.Dispose() }
            $files[$entry.FullName.Replace('\', '/')] = $to.ToArray()
        }
    } finally { $zip.Dispose() }
    $files
}

function Read-Helper([byte[]]$bytes) {
    # A .NET program in one file has a header with the places of its settings and of its list of libraries. A fixed mark
    # stands behind the header's address: the SHA-256 of ".net core bundle" and a line feed.
    $mark = $latin.GetString([byte[]](0x8b, 0x12, 0x02, 0xb9, 0x6a, 0x61, 0x20, 0x38, 0x72, 0x7b, 0x93, 0x02, 0x14, 0xd7, 0xa0, 0x32,
                                      0x13, 0xf5, 0xb9, 0xe6, 0xef, 0xae, 0x33, 0x18, 0xee, 0x3b, 0x2d, 0xce, 0x24, 0xb3, 0x6a, 0xae))
    $at = $latin.GetString($bytes).IndexOf($mark, [StringComparison]::Ordinal)
    if ($at -lt 8) { throw 'The update helper is not a .NET program in one file.' }
    $head = [BitConverter]::ToInt64($bytes, $at - 8) + 12       # two numbers of the format and the number of files
    $length = $bytes[$head]                                     # the bundle's name, always short
    if ($length -gt 127) { throw 'The header of the update helper has a form that is not known.' }
    $head += 1 + $length
    $texts = foreach ($i in 0, 16) {
        $latin.GetString($bytes, [BitConverter]::ToInt64($bytes, $head + $i), [BitConverter]::ToInt64($bytes, $head + $i + 8)).TrimStart([char[]](0xEF, 0xBB, 0xBF))
    }
    $runtime = @(($texts[1] | ConvertFrom-Json).runtimeOptions.includedFrameworks | Where-Object { $_.name -eq 'Microsoft.NETCore.App' })
    if ($runtime.Count -ne 1) { throw 'The update helper does not say which .NET runtime is in it.' }
    [pscustomobject]@{
        Runtime   = [string]$runtime[0].version
        Libraries = @(($texts[0] | ConvertFrom-Json).libraries.PSObject.Properties | ForEach-Object { $_.Name })
    }
}

function Get-Crates([byte[]]$bytes) {
    # The paths of the source files that a Rust program names: ...\<crate>-<version>\src\...
    [regex]::Matches($latin.GetString($bytes), '([A-Za-z0-9_]+(?:-[A-Za-z_][A-Za-z0-9_]*)*)-(\d+\.\d+\.\d+[0-9A-Za-z.+-]*)[\\/]src[\\/]') |
        ForEach-Object { $_.Groups[1].Value + ' ' + $_.Groups[2].Value } | Sort-Object -Unique
}

function Get-ProductVersion([byte[]]$bytes) {
    # From the version record, by its bytes: this has to work for a program that is still inside a zip.
    $text = [System.Text.Encoding]::Unicode.GetString($bytes)
    $found = [regex]::Match($text, 'ProductVersion\0+([0-9][0-9A-Za-z.+-]*)')
    if ($found.Success) { $found.Groups[1].Value } else { '' }
}

if ($RuntimeOf) { return (Read-Helper ([System.IO.File]::ReadAllBytes($RuntimeOf))).Runtime }

# ---- The packages ----------------------------------------------------------
function Read-One([string]$pattern) {
    $found = @(Get-ChildItem -LiteralPath $DistDir -File | Where-Object { $_.Name -like $pattern })
    if ($found.Count -ne 1) { throw "$DistDir has $($found.Count) files $pattern, not one." }
    , [System.IO.File]::ReadAllBytes($found[0].FullName)
}
$setup    = Read-One "$appId-win-Setup.exe"
$packed   = Read-One "$appId-*-full.nupkg"
$packages = @{ portable = (Read-Archive (Read-One "$appId-win-Portable.zip")); package = (Read-Archive $packed) }

$programs = [ordered]@{ 'Setup.exe' = $setup }
foreach ($one in @(@('portable', 'Update.exe'), @('portable', "$appId.exe"), @('package', 'lib/app/Squirrel.exe'), @('package', "lib/app/${appId}_ExecutionStub.exe"))) {
    if ($packages[$one[0]].ContainsKey($one[1])) { $programs["$($one[0]): $($one[1])"] = $packages[$one[0]][$one[1]] }
}
$crates = @($programs.Keys | ForEach-Object { Get-Crates $programs[$_] } | Sort-Object -Unique)
if ($List) { return $crates }

$pagePath = Join-Path $PSScriptRoot 'THIRD-PARTY-NOTICES.md'
$page     = [System.IO.File]::ReadAllText($pagePath)
$dotnet   = $null
$velopackIn = [ordered]@{}      # the version of Velopack's library in the update helper of each package

foreach ($kind in 'portable', 'package') {
    $files  = $packages[$kind]
    $folder = $appFolder[$kind]
    $helper = $null
    if ($files.ContainsKey("${folder}updater-helper.exe")) { $helper = Read-Helper $files["${folder}updater-helper.exe"] }
    else { $faults.Add("The $kind has no updater-helper.exe, so nobody can say which .NET runtime it carries.") }

    # The texts, against their originals
    $texts = [ordered]@{ 'LICENSE' = (Join-Path $PSScriptRoot 'LICENSE'); 'THIRD-PARTY-NOTICES.md' = $pagePath }
    if ($helper) {
        $dotnet = "THIRD-PARTY-NOTICES-DOTNET-$($helper.Runtime).txt"
        $texts[$dotnet] = $DotnetNotices
        foreach ($library in $helper.Libraries) {
            if ($helperLibraries -cnotcontains ($library -split '/')[0]) { $faults.Add("The update helper in the $kind has a library that is new: $library.") }
        }
        $velopackIn[$kind] = @($helper.Libraries | Where-Object { ($_ -split '/')[0] -ceq 'Velopack' } | ForEach-Object { $_ -creplace '^Velopack/?', '' }) -join ', '
    }
    foreach ($name in $texts.Keys) {
        if (-not $files.ContainsKey("$folder$name")) { $faults.Add("The $kind does not carry $name.") }
        elseif ((Get-Sum $files["$folder$name"]) -ne (Get-Sum ([System.IO.File]::ReadAllBytes($texts[$name])))) { $faults.Add("$name in the $kind differs from its original.") }
    }

    # All that belongs there. What the lines above look for is not named twice.
    $known = @($otherFiles[$kind]) + @($appFiles | ForEach-Object { "$folder$_" }) + @("$folder$dotnet")
    $above = @(@($texts.Keys) + @('updater-helper.exe', $dotnet) | ForEach-Object { "$folder$_" })
    foreach ($name in $known) { if ($above -cnotcontains $name -and -not $files.ContainsKey($name)) { $faults.Add("The $kind has no $name.") } }

    # Nothing that nobody has looked at
    foreach ($name in ($files.Keys | Sort-Object)) { if ($known -cnotcontains $name) { $faults.Add("The $kind has a file that is new: $name.") } }
}

# The installer is Velopack's setup program with the whole update package behind it.
if ($setup.Length -le $packed.Length -or (Get-Sum $setup ($setup.Length - $packed.Length)) -ne (Get-Sum $packed)) { $faults.Add('The installer does not end with the update package.') }

$source = "AutoHotkey-$($AhkVersion.TrimStart('v'))-source.zip"
if (-not (Test-Path -LiteralPath (Join-Path $DistDir $source) -PathType Leaf)) { $faults.Add("$source is not in $DistDir.") }

# ---- What the page says ----------------------------------------------------
function Get-PageVersion([string]$title) {
    $found = [regex]::Match($page, "(?ms)^## $([regex]::Escape($title))\r?`$.*?^\| Version \| ([^|\r\n]+?) \|")
    if ($found.Success) { $found.Groups[1].Value } else { '' }
}
$shipped = [ordered]@{ AutoHotkey = $AhkVersion.TrimStart('v'); Velopack = '' }
foreach ($name in $programs.Keys) { if ($name -like '*Update.exe') { $shipped['Velopack'] = Get-ProductVersion $programs[$name] } }
foreach ($part in $shipped.Keys) {
    $says = Get-PageVersion $part
    if (-not $shipped[$part]) { $faults.Add("The shipped version of $part was not found, so there is nothing to compare."); continue }
    if ($says -cne $shipped[$part]) { $faults.Add("THIRD-PARTY-NOTICES.md names $part '$says', shipped is $($shipped[$part]).") }
    if (-not $page.Contains("**$part $($shipped[$part])**")) { $faults.Add("THIRD-PARTY-NOTICES.md does not say `"$part $($shipped[$part])`" in its summary.") }
}
if (-not $page.Contains($source)) { $faults.Add("THIRD-PARTY-NOTICES.md does not name the source $source.") }
foreach ($kind in $velopackIn.Keys) {
    $says = Get-PageVersion 'Velopack'
    if (-not $velopackIn[$kind]) { $faults.Add("The update helper in the $kind does not say which version of Velopack is in it.") }
    elseif ($says -cne $velopackIn[$kind]) { $faults.Add("THIRD-PARTY-NOTICES.md names Velopack '$says', the update helper in the $kind has $($velopackIn[$kind]).") }
}
if (-not $crates.Count) { $faults.Add("No crate was found in Velopack's programs, so there is nothing to compare.") }
foreach ($crate in $crates) {
    if ($page.IndexOf("`n| " + ($crate -replace ' ', ' | ') + ' | ', [StringComparison]::Ordinal) -lt 0) { $faults.Add("THIRD-PARTY-NOTICES.md does not name the crate $crate.") }
}

if ($faults.Count) {
    $faults | ForEach-Object { Write-Host "      FAULT: $_" }
    throw "check-notices.ps1: $($faults.Count) faults. The first: $($faults[0])"
}
Write-Host "      notices : LICENSE, THIRD-PARTY-NOTICES.md and $dotnet are in all packages; $($crates.Count) crates named"
