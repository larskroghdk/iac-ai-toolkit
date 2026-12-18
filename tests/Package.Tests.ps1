Describe 'Chocolatey module ownership' -Skip:( !$IsWindows ) {
    BeforeEach {
        $script:originalProgramFiles = $env:ProgramFiles
        $script:fixture = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $script:tools = "$fixture/tools"
        $null = [IO.Directory]::CreateDirectory($tools)
        Copy-Item -Path "$PSScriptRoot/../packaging/chocolatey/tools/*.ps1" -Destination $tools
        Copy-Item -LiteralPath "$PSScriptRoot/../IacAiToolkit" -Destination $tools -Recurse
        $env:ProgramFiles = "$fixture/program"
        $script:moduleRoot = Join-Path $env:ProgramFiles 'PowerShell/Modules/IacAiToolkit'
        $script:moduleVersion = (Import-PowerShellDataFile "$tools/IacAiToolkit/IacAiToolkit.psd1").ModuleVersion
        $script:installationDirectory = Join-Path $moduleRoot $moduleVersion
    }
    AfterEach {
        $env:ProgramFiles = $originalProgramFiles
        Get-Module IacAiToolkit | Where-Object { $_.ModuleBase.StartsWith($fixture) } | Remove-Module -Force
    }
    It 'installs twice, imports in isolation, and preserves local edits and other versions' {
        $null = [IO.Directory]::CreateDirectory("$moduleRoot/0.0.1")
        & "$tools/chocolateyInstall.ps1"
        & "$tools/chocolateyInstall.ps1"
        $installedModule = Import-Module "$installationDirectory/IacAiToolkit.psd1" -Scope Local -PassThru
        & $installedModule {
            param(
                $Base
            )
            $script:BackupRoot = "$Base/backups"
        } $fixture
        (Get-Help Initialize-IacProject -Examples).examples.example.code | Should -Match 'Initialize-IacProject'
        $result = Initialize-IacProject "$fixture/project" -Provider ClaudeCode
        $result.Applied | Should -BeTrue
        (Test-IacAITooling "$fixture/project").IsValid | Should -BeTrue
        [IO.File]::WriteAllText("$installationDirectory/custom.txt", 'keep')
        [IO.File]::WriteAllText("$installationDirectory/standards.md", 'edited')
        { & "$tools/chocolateyInstall.ps1" } | Should -Throw '*modified*'
        & "$tools/chocolateyUninstall.ps1"
        Test-Path -LiteralPath "$moduleRoot/0.0.1" | Should -BeTrue
        Test-Path -LiteralPath "$installationDirectory/custom.txt" | Should -BeTrue
        Test-Path -LiteralPath "$installationDirectory/IacAiToolkit.psd1" | Should -BeFalse
        [IO.File]::ReadAllText("$installationDirectory/standards.md") | Should -Be 'edited'
    }
    It 'installs a new version alongside the old one and removes only the requested version' {
        & "$tools/chocolateyInstall.ps1"
        $manifestPath = "$tools/IacAiToolkit/IacAiToolkit.psd1"
        $nextVersion = "$(([version]$moduleVersion).Major + 1).0.0"
        $manifestText = [IO.File]::ReadAllText($manifestPath).Replace("'$moduleVersion'", "'$nextVersion'")
        [IO.File]::WriteAllText($manifestPath, $manifestText)
        & "$tools/chocolateyInstall.ps1"
        Test-Path -LiteralPath "$moduleRoot/$nextVersion/IacAiToolkit.psd1" | Should -BeTrue
        & "$tools/chocolateyUninstall.ps1"
        Test-Path -LiteralPath "$moduleRoot/$nextVersion" | Should -BeFalse
        Test-Path -LiteralPath "$installationDirectory/IacAiToolkit.psd1" | Should -BeTrue
    }
    It 'refuses a conflicting unmanaged destination' {
        $null = [IO.Directory]::CreateDirectory($installationDirectory)
        [IO.File]::WriteAllText("$installationDirectory/custom.txt", 'foreign')
        { & "$tools/chocolateyInstall.ps1" } | Should -Throw '*unmanaged*'
        { & "$tools/chocolateyUninstall.ps1" } | Should -Throw '*unmanaged*'
        Test-Path -LiteralPath "$installationDirectory/custom.txt" | Should -BeTrue
    }
}
