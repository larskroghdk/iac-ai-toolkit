$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'ModulePackage.ps1')

if (!(Test-Path -LiteralPath $destination)) {
    return
}

$directories = @()
foreach ($name in $inventory.Keys) {
    $path = Join-Path $destination $name
    Assert-PackagePath -Path $path
    $directories += [IO.Path]::GetDirectoryName($path)
}
foreach ($name in $inventory.Keys) {
    $path = Join-Path $destination $name
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
        continue
    }
    Assert-PackagePath -Path $path
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -eq $inventory[$name]) {
        [IO.File]::Delete($path)
    } else {
        Write-Warning "Preserving modified file $name"
    }
}
[IO.File]::Delete($marker)
foreach ($directory in $directories | Sort-Object -Descending -Unique) {
    if ([IO.Directory]::Exists($directory) -and ![IO.Directory]::GetFileSystemEntries($directory).Length) {
        [IO.Directory]::Delete($directory)
    }
}
