$ErrorActionPreference = 'Stop'

$runtimeDirectory = Join-Path $env:RUNNER_TEMP 'powershell-7.6.11'

$null = [IO.Directory]::CreateDirectory($runtimeDirectory)
if ($IsWindows) {
    $runtimeFile = 'PowerShell-7.6.11-win-x64.zip'
    $expectedHash = '6be9b24d7675e053209e4c7a388f01524d95c8eb083523b45ee40523d91a463a'
} else {
    $runtimeFile = 'powershell-7.6.11-linux-x64.tar.gz'
    $expectedHash = '8c0150127a24e1d2058b725d205fde9c64217934f9ff7bb1b5e14ccc68a2d798'
}
$runtimeArchive = Join-Path $env:RUNNER_TEMP $runtimeFile
$runtimeUrl = "https://github.com/PowerShell/PowerShell/releases/download/v7.6.11/$runtimeFile"

Invoke-WebRequest -Uri $runtimeUrl -OutFile $runtimeArchive
if ((Get-FileHash -LiteralPath $runtimeArchive).Hash -ne $expectedHash) {
    throw 'Invalid PowerShell download.'
}

if ($IsWindows) {
    Expand-Archive -LiteralPath $runtimeArchive -DestinationPath $runtimeDirectory
    $chocolateyArchive = Join-Path $env:RUNNER_TEMP 'chocolatey.zip'
    $chocolateyUrl = 'https://community.chocolatey.org/api/v2/package/chocolatey/2.8.0'
    Invoke-WebRequest -Uri $chocolateyUrl -OutFile $chocolateyArchive
    $chocolateyHash = 'ee434a25ee80583a667647f117bd9d18dfce4aefbb3b17bf05f5a54a63641a93'
    if ((Get-FileHash -LiteralPath $chocolateyArchive).Hash -ne $chocolateyHash) {
        throw 'Invalid Chocolatey download.'
    }
    Expand-Archive -LiteralPath $chocolateyArchive -DestinationPath "$runtimeDirectory/chocolatey"
    $chocolateyDirectory = "$runtimeDirectory/chocolatey/tools/chocolateyInstall"
    "ChocolateyInstall=$chocolateyDirectory" | Add-Content -LiteralPath $env:GITHUB_ENV
    $chocolateyDirectory | Add-Content -LiteralPath $env:GITHUB_PATH
} else {
    & tar -xzf $runtimeArchive -C $runtimeDirectory
    if ($LASTEXITCODE) {
        throw 'PowerShell extraction failed.'
    }
    & chmod +x "$runtimeDirectory/pwsh"
    if ($LASTEXITCODE) {
        throw 'Cannot set runtime permissions.'
    }
    $actionlintArchive = Join-Path $env:RUNNER_TEMP 'lint.tar.gz'
    $actionlintUrl = 'https://github.com/rhysd/actionlint/releases/download/v1.7.12/' +
    'actionlint_1.7.12_linux_amd64.tar.gz'
    Invoke-WebRequest -Uri $actionlintUrl -OutFile $actionlintArchive
    $actionlintHash = '8aca8db96f1b94770f1b0d72b6dddcb1ebb8123cb3712530b08cc387b349a3d8'
    if ((Get-FileHash -LiteralPath $actionlintArchive).Hash -ne $actionlintHash) {
        throw 'Invalid actionlint download.'
    }
    & tar -xzf $actionlintArchive -C $runtimeDirectory actionlint
    if ($LASTEXITCODE) {
        throw 'Linter extraction failed.'
    }
    & "$runtimeDirectory/actionlint"
    if ($LASTEXITCODE) {
        throw 'Workflow lint failed.'
    }
}
$runtimeDirectory | Add-Content -LiteralPath $env:GITHUB_PATH
