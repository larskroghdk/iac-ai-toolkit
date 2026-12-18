$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'ModulePackage.ps1')

if (Test-Path -LiteralPath $destination) {
    foreach ($name in $inventory.Keys) {
        $path = Join-Path $destination $name
        Assert-PackagePath -Path $path
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $inventory[$name]) {
            throw 'Existing installation has been modified.'
        }
    }
    return
}

$null = [IO.Directory]::CreateDirectory($moduleRoot)
$stage = Join-Path $moduleRoot ([guid]::NewGuid().ToString('N'))
try {
    $null = [IO.Directory]::CreateDirectory($stage)
    foreach ($name in $inventory.Keys) {
        $target = Join-Path $stage $name
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        [IO.File]::Copy((Join-Path $source $name), $target)
        if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ne $inventory[$name]) {
            throw 'Staging hash mismatch.'
        }
    }
    [IO.File]::WriteAllText((Join-Path $stage '.chocolatey-owner.json'), $ownership)
    [IO.Directory]::Move($stage, $destination)
} finally {
    if ([IO.Directory]::Exists($stage)) {
        [IO.Directory]::Delete($stage, $true)
    }
}
