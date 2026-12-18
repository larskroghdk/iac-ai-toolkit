$source = Join-Path $PSScriptRoot 'IacAiToolkit'
$version = (Import-PowerShellDataFile -LiteralPath (Join-Path $source 'IacAiToolkit.psd1')).ModuleVersion
if ($version -notmatch '^\d+\.\d+\.\d+\z') {
    throw 'Invalid module version.'
}
$moduleRoot = Join-Path $env:ProgramFiles 'PowerShell/Modules/IacAiToolkit'
$destination = Join-Path $moduleRoot $version
$marker = Join-Path $destination '.chocolatey-owner.json'

function Assert-PackagePath {
    param(
        [string]$Path
    )
    $current = $Path
    while ($current) {
        if (Test-Path -LiteralPath $current) {
            $item = Get-Item -LiteralPath $current -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw 'Linked package location.'
            }
        }
        $current = [IO.Path]::GetDirectoryName($current)
    }
}

Assert-PackagePath -Path $marker
$inventory = [ordered]@{}
foreach ($file in Get-ChildItem -LiteralPath $source -Force -File -Recurse | Sort-Object -Property FullName) {
    Assert-PackagePath -Path $file.FullName
    $relative = $file.FullName.Substring($source.Length + 1)
    $inventory[$relative] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
}
$ownership = [ordered]@{
    destination = $destination
    files       = $inventory
} | ConvertTo-Json -Compress
if (Test-Path -LiteralPath $destination) {
    if (!(Test-Path -LiteralPath $marker -PathType Leaf) -or [IO.File]::ReadAllText($marker) -cne $ownership) {
        throw 'Existing installation is unmanaged or has a different package inventory.'
    }
}
