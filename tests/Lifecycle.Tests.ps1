BeforeAll {
    Import-Module "$PSScriptRoot/../IacAiToolkit/IacAiToolkit.psd1"
    & (Get-Module IacAiToolkit) {
        param(
            $Base
        )
        $script:BackupRoot = Join-Path $Base 'vault'
    } $TestDrive
}
Describe 'Project lifecycle' {
    BeforeEach {
        $script:project = Join-Path $TestDrive ('project [demo] ' + [guid]::NewGuid())
    }
    It 'does not initialize during a report or a preview' {
        (Get-IacAIToolingReport $project).Initialized | Should -BeFalse
        (Initialize-IacProject $project -Provider Antigravity -WhatIf).Applied | Should -BeFalse
        Install-IacMcpServer $project -Name microsoft-learn -WhatIf | Out-Null
        Install-IacSkill $project -Name testing -WhatIf | Out-Null
        Test-Path -LiteralPath $project | Should -BeFalse
    }
    It 'keeps user instructions unowned and sensitive values out of state' {
        $null = [IO.Directory]::CreateDirectory($project)
        [IO.File]::WriteAllText("$project/AGENTS.md", 'synthetic-private-value')
        $result = Initialize-IacProject $project -Provider OpenAICodex
        $result.Conflicts | Should -Contain 'AGENTS.md'
        $report = Get-IacAIToolingReport $project
        $report.State.managedFiles | Should -Not -Contain 'AGENTS.md'
        ($report | ConvertTo-Json -Depth 10) | Should -Not -Match 'synthetic-private-value'
        (Update-IacAITooling $project -Confirm:$false).Conflicts | Should -Contain 'AGENTS.md'
        [IO.File]::ReadAllText("$project/AGENTS.md") | Should -Be 'synthetic-private-value'
        Test-Path -LiteralPath "$project/.iac-ai-toolkit/backups" | Should -BeFalse
    }
    It 'does not rewrite an unchanged project and detects local edits' {
        $initialization = Initialize-IacProject $project -Provider ClaudeCode -Stack Terraform
        $initialization.BackupId | Should -Not -BeNullOrEmpty
        (Sync-IacAITooling $project).Changes.Count | Should -Be 0
        (Update-IacAITooling $project).Changes.Count | Should -Be 0
        [IO.File]::AppendAllText("$project/AGENTS.md", 'edited')
        (Test-IacAITooling $project).IsValid | Should -BeFalse
        (Update-IacAITooling $project).Conflicts | Should -Contain 'AGENTS.md'
        [IO.File]::ReadAllText("$project/AGENTS.md") | Should -Match 'edited'
    }
    It 'maintains dependencies and selections during install, removal, sync and restore' {
        $null = Initialize-IacProject $project -Provider ClaudeCode -Stack Azure
        $null = Install-IacSkill $project -Name windows-configuration
        $null = Update-IacSkill $project -Name windows-configuration
        $skillDirectory = "$project/.claude/skills/windows-configuration"
        Test-Path -LiteralPath "$project/.claude/skills/powershell-development/SKILL.md" | Should -BeTrue
        { Remove-IacSkill $project -Name powershell-development } | Should -Throw '*required*'
        [IO.File]::WriteAllText("$skillDirectory/custom.txt", 'keep')
        $removal = Remove-IacSkill $project -Name windows-configuration
        $null = Sync-IacAITooling $project
        Test-Path -LiteralPath "$skillDirectory/SKILL.md" | Should -BeFalse
        Test-Path -LiteralPath "$skillDirectory/custom.txt" | Should -BeTrue
        $null = Restore-IacAITooling $project -BackupId $removal.BackupId
        Test-Path -LiteralPath "$skillDirectory/SKILL.md" | Should -BeTrue
        $report = Get-IacAIToolingReport $project
        $report.State.stack | Should -Contain 'Azure'
        $report.State.providers | Should -Contain 'ClaudeCode'
        $report.Test.IsValid | Should -BeTrue
    }
    It 'backs up explicit replacements and restores the previous state and user file' {
        $null = [IO.Directory]::CreateDirectory($project)
        [IO.File]::WriteAllText("$project/AGENTS.md", 'synthetic-private-value')
        $null = Initialize-IacProject $project -Provider OpenAICodex
        $replacement = Initialize-IacProject $project -Provider OpenAICodex -Force -Confirm:$false
        $replacement.BackupId | Should -Not -BeNullOrEmpty
        [IO.File]::ReadAllText("$project/AGENTS.md") | Should -Not -Match 'synthetic-private-value'
        $null = Restore-IacAITooling $project
        [IO.File]::ReadAllText("$project/AGENTS.md") | Should -Be 'synthetic-private-value'
        (Get-IacAIToolingReport $project).State.managedFiles | Should -Not -Contain 'AGENTS.md'
    }
    It 'protects changed skill content' {
        $null = Install-IacSkill $project -Name testing
        $skill = "$project/.agents/skills/testing/SKILL.md"
        [IO.File]::AppendAllText($skill, 'custom')
        { Remove-IacSkill $project -Name testing } | Should -Throw '*modified*'
        [IO.File]::ReadAllText($skill) | Should -Match 'custom'
    }
    It 'validates every MCP provider and requires write authorization' {
        { Install-IacMcpServer $project -Name github } | Should -Throw '*AllowWriteAccess*'
        {
            Install-IacMcpServer $project -Name context7 -Provider ClaudeCode, Antigravity
        } | Should -Throw '*unsupported*'
        $null = Install-IacMcpServer $project -Name github -AllowWriteAccess
        $null = Install-IacMcpServer $project -Name microsoft-learn
        $selection = [IO.File]::ReadAllText("$project/.iac-ai-toolkit/mcp-selected.json") | ConvertFrom-Json
        $selection.servers | Should -Contain 'microsoft-learn'
        $selection.servers | Should -Not -Contain 'github'
    }
    It 'adopts only exact legacy matches' {
        $null = Initialize-IacProject $project -Provider ClaudeCode
        $stateFile = "$project/.iac-ai-toolkit/state.json"
        $legacy = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json
        $legacy.schemaVersion = 1
        [IO.File]::WriteAllText($stateFile, ($legacy | ConvertTo-Json -Depth 10))
        [IO.File]::WriteAllText("$project/AGENTS.md", 'keep')
        (Update-IacAITooling $project).Conflicts | Should -Contain 'AGENTS.md'
        $savedState = (Get-IacAIToolingReport $project).State
        $savedState.schemaVersion | Should -Be 2
        $savedState.managedFiles | Should -Contain 'CLAUDE.md'
        $savedState.managedFiles | Should -Not -Contain 'AGENTS.md'
    }
    It 'refuses a forged local ownership hash' {
        $null = Initialize-IacProject $project -Provider OpenAICodex
        $stateFile = "$project/.iac-ai-toolkit/state.json"
        $savedState = [IO.File]::ReadAllText($stateFile) | ConvertFrom-Json -AsHashtable -DateKind String
        [IO.File]::WriteAllText("$project/AGENTS.md", 'custom instructions')
        $savedState.hashes['AGENTS.md'] = (Get-FileHash -LiteralPath "$project/AGENTS.md").Hash
        [IO.File]::WriteAllText($stateFile, ($savedState | ConvertTo-Json -Depth 10))
        (Update-IacAITooling $project).Conflicts | Should -Contain 'AGENTS.md'
        [IO.File]::ReadAllText("$project/AGENTS.md") | Should -Be 'custom instructions'
    }
    It 'previews every lifecycle operation without modifying any file' {
        $initialization = Initialize-IacProject $project -Provider OpenAICodex -Stack Terraform
        $originalHashes = Get-ChildItem -LiteralPath $project -Recurse -File -Force | Get-FileHash
        $null = Initialize-IacProject $project -Force -Provider Antigravity -WhatIf
        $null = Sync-IacAITooling $project -WhatIf
        $null = Update-IacAITooling $project -WhatIf
        $null = Update-IacSkill $project -Name linux-automation -WhatIf
        $null = Remove-IacSkill $project -Name terraform-development -WhatIf
        $null = Restore-IacAITooling $project -BackupId $initialization.BackupId -WhatIf
        $currentHashes = Get-ChildItem -LiteralPath $project -Recurse -File -Force | Get-FileHash
        Compare-Object $originalHashes $currentHashes -Property Path, Hash | Should -BeNullOrEmpty
    }
    It 'previews the compatibility wrapper in a clean process' {
        $wrapper = "$PSScriptRoot/../Initialize-IacProject.ps1"
        & "$PSHOME/pwsh" -NoProfile -File $wrapper -Path $project -Provider ClaudeCode -WhatIf | Out-Null
        $LASTEXITCODE | Should -Be 0
        Test-Path -LiteralPath $project | Should -BeFalse
    }
    It 'rejects malformed or future state without leaking input' {
        $null = [IO.Directory]::CreateDirectory("$project/.iac-ai-toolkit")
        foreach ($content in 'synthetic-marker', '{"schemaVersion":99}') {
            [IO.File]::WriteAllText("$project/.iac-ai-toolkit/state.json", $content)
            { Initialize-IacProject $project -Force } | Should -Throw
            $check = Test-IacAITooling $project
            $check.IsValid | Should -BeFalse
            $check.Issues -join '' | Should -Not -Match 'synthetic-marker'
        }
    }
    It 'discovers workflows on update and ignores dependency trees' {
        $null = Initialize-IacProject $project -Stack Azure -Provider OpenAICodex
        $null = [IO.Directory]::CreateDirectory("$project/.github/workflows")
        $null = [IO.Directory]::CreateDirectory("$project/node_modules")
        [IO.File]::WriteAllText("$project/.github/workflows/example.yml", 'name: test')
        [IO.File]::WriteAllText("$project/node_modules/test.tf", '')
        Push-Location -LiteralPath $project
        try {
            (Get-IacDetectedStack .).Evidence | Should -Contain 'GitHubActions: .github/workflows/example.yml'
            $updated = Update-IacAITooling . -Detect
            $updated.Stack | Should -Contain 'GitHubActions'
            $updated.Stack | Should -Not -Contain 'Terraform'
        } finally {
            Pop-Location
        }
    }
    It 'rejects invalid restore identifiers and unsupported providers' {
        { Restore-IacAITooling $project -BackupId '../invalid' } | Should -Throw
        { Initialize-IacProject $project -Provider invalid } | Should -Throw
    }
}
