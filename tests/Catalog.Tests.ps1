BeforeAll {
    Import-Module "$PSScriptRoot/../IacAiToolkit/IacAiToolkit.psd1"
    & (Get-Module IacAiToolkit) {
        param(
            $Base
        )
        $script:BackupRoot = Join-Path $Base 'vault'
    } $TestDrive
}
Describe 'Bundled resources and module contract' {
    It 'exports exactly the documented commands with help' {
        $manifest = Import-PowerShellDataFile "$PSScriptRoot/../IacAiToolkit/IacAiToolkit.psd1"
        $commands = @(Get-Command -Module IacAiToolkit)
        $commands.Count | Should -Be 18
        Compare-Object $manifest.FunctionsToExport $commands.Name | Should -BeNullOrEmpty
        foreach ($command in $commands) {
            $help = Get-Help -Name $command.Name -Full
            $help.Synopsis | Should -Not -BeNullOrEmpty
            $help.examples.example.code | Should -Match $command.Name
            $expectedParameters = $command.ParameterSets[0].Parameters.Name |
                Where-Object { $_ -notin [Management.Automation.PSCmdlet]::CommonParameters }
            Compare-Object $expectedParameters $help.parameters.parameter.name | Should -BeNullOrEmpty
        }
    }
    It 'reports unknown names and validates profile relationships' {
        (Test-IacSkill missing).IsValid | Should -BeFalse
        (Test-IacMcpServer missing).IsValid | Should -BeFalse
        (Get-IacProfile EnterpriseIaC).skills | Should -Contain 'testing'
    }
    It 'generates only catalog destinations for <provider>' -ForEach @(
        'OpenAICodex', 'ClaudeCode', 'GitHubCopilot', 'Antigravity'
    ) {
        $provider = $_
        $project = Join-Path $TestDrive $provider
        $record = Get-IacProvider -Name $provider
        $null = Initialize-IacProject $project -Stack Azure -Provider $provider
        foreach ($name in $record.instructions) {
            Test-Path -LiteralPath "$project/$name" | Should -BeTrue
        }
        foreach ($directory in '.claude/skills', '.github/skills', '.agents/skills') {
            Test-Path -LiteralPath "$project/$directory/testing/SKILL.md" | Should -Be ($directory -in $record.skills)
        }
        $editor = [IO.File]::ReadAllText("$project/.vscode/extensions.json") | ConvertFrom-Json
        $editor.recommendations | Should -Not -Contain 'hashicorp.terraform'
        $editor.recommendations | Should -Not -Contain 'ms-vscode.powershell'
    }
    It 'shares Antigravity instructions and skills with Codex without a Gemini file' {
        $project = Join-Path $TestDrive 'shared-agents'
        $initial = Initialize-IacProject $project -Stack PowerShell -Provider Antigravity
        $skillPath = '.agents/skills/powershell-development/SKILL.md'
        Test-Path -LiteralPath "$project/AGENTS.md" | Should -BeTrue
        Test-Path -LiteralPath "$project/$skillPath" | Should -BeTrue
        Test-Path -LiteralPath "$project/GEMINI.md" | Should -BeFalse

        $combined = Initialize-IacProject $project -Stack PowerShell -Provider Antigravity, OpenAICodex
        $combined.ManagedFileCount | Should -Be $initial.ManagedFileCount
        $combined.Changes | Should -Not -Contain $skillPath
        (Sync-IacAITooling $project).Changes.Count | Should -Be 0
    }
    It 'handles optional model data without leaking unrelated properties' {
        $path = "$TestDrive/models.json"
        (Get-IacModelRecommendation CodeReview).model | Should -BeNullOrEmpty
        { Get-IacModelRecommendation CodeReview -ManifestPath $path } | Should -Throw
        [IO.File]::WriteAllText($path, '{"recommendations":[]}')
        (Get-IacModelRecommendation CodeReview -ManifestPath $path).source | Should -Match 'No matching'
        $record = @{
            taskClass = 'CodeReview'
            provider  = 'GitHubCopilot'
            model     = 'fixture'
            extra     = 'synthetic-marker'
        }
        $modelManifest = @{
            recommendations = @($record)
        }
        [IO.File]::WriteAllText($path, ($modelManifest | ConvertTo-Json))
        $result = Get-IacModelRecommendation CodeReview -ManifestPath $path
        $result.model | Should -Be 'fixture'
        $result.extra | Should -BeNullOrEmpty
        $modelManifest.recommendations = @($record, $record)
        [IO.File]::WriteAllText($path, ($modelManifest | ConvertTo-Json))
        { Get-IacModelRecommendation CodeReview -ManifestPath $path } | Should -Throw '*ambiguous*'
        [IO.File]::WriteAllText($path, '{}')
        { Get-IacModelRecommendation CodeReview -ManifestPath $path } | Should -Throw
    }
}
