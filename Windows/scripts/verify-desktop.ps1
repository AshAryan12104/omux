$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$nodePath = (Get-Command node.exe -ErrorAction Stop).Source
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run this check from a normal, non-administrator PowerShell window.'
}

$destination = Join-Path (Split-Path $repoRoot -Parent) ('Omux Windows ' + [char]0x00e9 + ' verification ' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
if (Test-Path -LiteralPath $destination) { throw 'Verification destination already exists.' }
Write-Host "Copying the checkout to: $destination"
Copy-Item -LiteralPath $repoRoot -Destination $destination -Recurse
$windowsRoot = Join-Path $destination 'Windows'
$logPath = Join-Path $destination 'desktop-launch.log'
$reportPath = Join-Path $destination 'desktop-verification.json'
$electronPath = [IO.Path]::GetFullPath((Join-Path $windowsRoot 'node_modules\electron\dist\electron.exe'))

Push-Location -LiteralPath $windowsRoot
try {
    & $nodePath scripts/check.cjs
    if ($LASTEXITCODE -ne 0) { throw 'Configuration check failed.' }
    & $nodePath scripts/build.cjs
    if ($LASTEXITCODE -ne 0) { throw 'Build failed.' }
    Write-Host 'When the Omux window displays Desktop preview ready., close it with the X button.'
    $ErrorActionPreference = 'Continue'
    & $nodePath scripts/start.cjs 2>&1 | Tee-Object -FilePath $logPath
    $launchExitCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($launchExitCode -ne 0) { throw "Desktop launch exited with code $launchExitCode. See $logPath" }
    if (-not (Select-String -LiteralPath $logPath -SimpleMatch 'Desktop page loaded; window shown.' -Quiet)) {
        throw 'The launch log does not confirm the page loaded and the window was shown.'
    }
    Start-Sleep -Seconds 2
    $remaining = @(Get-CimInstance Win32_Process -Filter "Name = 'electron.exe'" | Where-Object {
        $_.ExecutablePath -and ([IO.Path]::GetFullPath($_.ExecutablePath) -eq $electronPath)
    })
    if ($remaining.Count -ne 0) { throw "Electron processes remain for this test checkout: $($remaining.ProcessId -join ', ')" }
    $os = Get-CimInstance Win32_OperatingSystem
    [ordered]@{
        checkedAt = (Get-Date).ToString('o')
        os = $os.Caption
        version = $os.Version
        build = $os.BuildNumber
        architecture = $os.OSArchitecture
        standardUser = $true
        checkoutPath = $destination
        node = (& $nodePath --version)
        electron = '45.5.0'
        pageLoadedAndWindowShown = $true
        cleanExitCode = $launchExitCode
        remainingElectronProcesses = $remaining.Count
        result = 'PASS'
    } | ConvertTo-Json | Set-Content -LiteralPath $reportPath -Encoding UTF8
    Write-Host "PASS: native launch from a path with spaces and Unicode; clean exit; no remaining Electron processes."
    Write-Host "Verification report: $reportPath"
    Get-Content -LiteralPath $reportPath
} finally {
    Pop-Location
}
