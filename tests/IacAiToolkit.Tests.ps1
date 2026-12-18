BeforeAll {
    Import-Module "$PSScriptRoot/../IacAiToolkit/IacAiToolkit.psd1"
    & (Get-Module IacAiToolkit) {
        param(
            $Base
        )
        $script:BackupRoot = Join-Path $Base 'vault'
    } $TestDrive
}

Describe 'IacAiToolkit catalog validation' {
    It 'exports substantive skills' {
        $result = Test-IacSkill
        $result.IsValid | Should -BeTrue
        (Get-IacSkill -Stack Windows).name | Should -Contain 'windows-configuration'
    }
    It 'exports valid MCP catalog metadata' {
        $result = Test-IacMcpServer
        $result.IsValid | Should -BeTrue
        (Get-IacMcpServer -Name github).writeAccess | Should -BeTrue
    }
    It 'returns the requested provider' {
        @(Get-IacProvider -Name GitHubCopilot).Count | Should -Be 1
    }
}

Describe 'IacAiToolkit initialization' {
    BeforeEach {
        $script:testRoot = Join-Path ([IO.Path]::GetTempPath()) ('iac-toolkit-' + [guid]::NewGuid())
    }
    AfterEach {
        if (Test-Path -LiteralPath $script:testRoot) {
            Remove-Item -LiteralPath $script:testRoot -Recurse -Force
        }
    }
    It 'initializes and verifies a project' {
        $providers = 'GitHubCopilot', 'ClaudeCode', 'OpenAICodex'
        Initialize-IacProject -Path $script:testRoot -Stack PowerShell, Terraform, Azure -Provider $providers
        Test-Path (Join-Path $script:testRoot 'AGENTS.md') | Should -BeTrue
        Test-Path (Join-Path $script:testRoot '.github/copilot-instructions.md') | Should -BeTrue
        Test-Path (Join-Path $script:testRoot 'CLAUDE.md') | Should -BeTrue
        Test-Path (Join-Path $script:testRoot '.iac-ai-toolkit/state.json') | Should -BeTrue
        (Test-IacAITooling -Path $script:testRoot).IsValid | Should -BeTrue
    }
    It 'uses shared skills for Copilot without generating duplicate or unrelated provider files' {
        Initialize-IacProject -Path $script:testRoot -Stack Terraform -Provider GitHubCopilot
        Test-Path (Join-Path $script:testRoot 'CLAUDE.md') | Should -BeFalse
        Test-Path (Join-Path $script:testRoot 'GEMINI.md') | Should -BeFalse
        Test-Path (Join-Path $script:testRoot '.agents/skills/terraform-development/SKILL.md') | Should -BeTrue
        Test-Path (Join-Path $script:testRoot '.github/skills') | Should -BeFalse
    }
    It 'preserves existing files during repeat initialization' {
        Initialize-IacProject -Path $script:testRoot -Stack Terraform -Provider GitHubCopilot
        Set-Content -LiteralPath (Join-Path $script:testRoot 'AGENTS.md') -Value 'User-managed content' -NoNewline
        Initialize-IacProject -Path $script:testRoot -Stack Terraform -Provider GitHubCopilot
        Get-Content -LiteralPath (Join-Path $script:testRoot 'AGENTS.md') -Raw | Should -Be 'User-managed content'
    }
    It 'reports missing managed files as drift' {
        Initialize-IacProject -Path $script:testRoot -Stack Terraform -Provider GitHubCopilot
        Remove-Item -LiteralPath (Join-Path $script:testRoot 'AGENTS.md') -Force
        $report = Test-IacAITooling -Path $script:testRoot
        $report.IsValid | Should -BeFalse
        $report.DriftCount | Should -BeGreaterThan 0
    }
    It 'detects technology evidence without executing repository code' {
        New-Item -ItemType Directory -Path $script:testRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $script:testRoot 'main.tf') -Value 'terraform {}'
        $detected = Get-IacDetectedStack -ProjectRoot $script:testRoot
        $detected.Stack | Should -Contain 'Terraform'
        $detected.Confidence | Should -Be 'Evidence-based'
    }
}
