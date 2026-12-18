#Requires -Version 7.6

[CmdletBinding()]
param(
    [ValidateNotNullOrEmpty()]
    [string]$OutputDirectory = (Join-Path $PSScriptRoot '../../artifacts/chocolatey'),
    [switch]$SkipPack
)

$ErrorActionPreference = 'Stop'

$repository = [IO.Path]::GetFullPath("$PSScriptRoot/../..")
$outputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputDirectory)
$stagingDirectory = [IO.Directory]::CreateTempSubdirectory('iac-package-').FullName

try {
    $toolsDirectory = "$stagingDirectory/tools"
    $moduleDirectory = "$toolsDirectory/IacAiToolkit"
    $files = @(
        'IacAiToolkit.psd1', 'IacAiToolkit.psm1', 'standards.md', 'en-US/IacAiToolkit-help.xml'
        'Private/Catalog.ps1', 'Private/FileSafety.ps1', 'Private/Rendering.ps1'
        'Private/State.ps1', 'Private/Transaction.ps1'
        'Public/Catalog.ps1', 'Public/Core.ps1', 'Public/Discovery.ps1', 'Public/ModelManager.ps1'
        foreach ($catalog in 'skills', 'providers', 'profiles', 'mcp-servers') {
            "Catalog/$catalog.json"
            "schemas/$catalog.schema.json"
        }
    )
    foreach ($name in $files) {
        $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName("$moduleDirectory/$name"))
        [IO.File]::Copy("$repository/IacAiToolkit/$name", "$moduleDirectory/$name")
    }
    foreach ($toolScript in 'chocolateyInstall.ps1', 'chocolateyUninstall.ps1', 'ModulePackage.ps1') {
        [IO.File]::Copy("$PSScriptRoot/tools/$toolScript", "$toolsDirectory/$toolScript")
    }
    [IO.File]::Copy("$repository/Initialize-IacProject.ps1", "$toolsDirectory/Initialize-IacProject.ps1")
    [IO.File]::Copy("$repository/LICENSE", "$moduleDirectory/LICENSE")
    $nuspecPath = "$stagingDirectory/IacAiToolkit.nuspec"
    [IO.File]::Copy("$PSScriptRoot/IacAiToolkit.nuspec", $nuspecPath)
    $version = (Import-PowerShellDataFile -LiteralPath "$moduleDirectory/IacAiToolkit.psd1").ModuleVersion
    if (([xml][IO.File]::ReadAllText($nuspecPath)).package.metadata.version -cne $version) {
        throw 'Package version mismatch.'
    }
    & {
        $stagedModule = Import-Module "$moduleDirectory/IacAiToolkit.psd1" -Scope Local -PassThru
        & $stagedModule {
            param(
                $StagingRoot
            )
            $script:BackupRoot = "$StagingRoot/backups"
        } $stagingDirectory
        $initialization = Initialize-IacProject -Path "$stagingDirectory/project" -Confirm:$false
        if (!$initialization.Applied -or !(Test-IacAITooling -Path "$stagingDirectory/project").IsValid) {
            throw 'Staged project validation failed.'
        }
        $null = Get-IacProfile
    }
    $package = $null
    if (!$SkipPack) {
        $chocolateyExecutable = (Get-Command choco.exe -CommandType Application -ErrorAction Stop).Source
        $null = [IO.Directory]::CreateDirectory($outputPath)
        $package = Join-Path $outputPath "iac-ai-toolkit.$version.nupkg"
        & $chocolateyExecutable pack $nuspecPath --outputdirectory $stagingDirectory --no-progress | Out-Host
        if ($LASTEXITCODE -ne 0) {
            throw "Chocolatey pack failed with exit code $LASTEXITCODE."
        }
        $archivePath = "$stagingDirectory/iac-ai-toolkit.$version.nupkg"
        $archive = [IO.Compression.ZipFile]::OpenRead($archivePath)
        try {
            $expectedFiles = @(Get-ChildItem -LiteralPath $toolsDirectory -File -Recurse | ForEach-Object {
                    [IO.Path]::GetRelativePath($stagingDirectory, $_.FullName).Replace('\', '/')
                })
            $archivedFiles = @($archive.Entries.FullName | Where-Object { $_ -like 'tools/*' })
            if (Compare-Object -ReferenceObject $expectedFiles -DifferenceObject $archivedFiles -CaseSensitive) {
                throw 'Unexpected package inventory.'
            }
        } finally {
            $archive.Dispose()
        }
        [IO.File]::Copy($archivePath, $package, $true)
    }
    [pscustomobject]@{
        OutputDirectory = $outputPath
        Version         = $version
        Created         = !$SkipPack
        Package         = $package
    }
} finally {
    [IO.Directory]::Delete($stagingDirectory, $true)
}
