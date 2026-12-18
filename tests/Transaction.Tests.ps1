BeforeDiscovery {
    Import-Module "$PSScriptRoot/../IacAiToolkit/IacAiToolkit.psd1" -Force
}
Describe 'Recovery boundaries' {
    InModuleScope IacAiToolkit {
        BeforeEach {
            $script:BackupRoot = Join-Path $TestDrive 'vault'
            $script:StateName = '.iac-ai-toolkit/state.json'
            $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString())
            $changes = [ordered]@{}
            Add-IacChange -Changes $changes -Name AGENTS.md -After @(1, 2)
        }
        It 'leaves preview targets untouched' {
            $vault = Get-IacVault -Root $script:root
            Initialize-IacProject -Path $script:root -Provider Antigravity -WhatIf | Out-Null
            Test-Path -LiteralPath $script:root | Should -BeFalse
            Test-Path -LiteralPath $vault | Should -BeFalse
        }
        It 'rolls back earlier writes on stale input' {
            Add-IacChange -Changes $changes -Name CLAUDE.md -Before @(3) -After @(4)
            { Invoke-IacTransaction -Root $script:root -Changes $changes } | Should -Throw '*changed during planning*'
            Test-Path -LiteralPath $script:root | Should -BeFalse
        }
        It 'rejects unrecognized destinations' {
            foreach ($path in '../AGENTS.md', 'C:\other', 'a/../AGENTS.md', '.git/config', 'AGENTS.md:stream') {
                { Resolve-IacFile -Root $script:root -Name $path } | Should -Throw
            }
        }
        It 'rolls back committed files when the ownership receipt cannot be written' {
            $originalWriter = (Get-Command Write-IacFile).ScriptBlock
            Mock Write-IacFile {
                if ($Path.EndsWith('state.sha256')) {
                    throw 'Injected receipt failure'
                }
                & $originalWriter -Path $Path -Bytes $Bytes
            }
            { Initialize-IacProject $script:root -Provider Antigravity } | Should -Throw '*Injected receipt*'
            Test-Path -LiteralPath $script:root | Should -BeFalse
        }
        It 'refuses a declined transaction without creating state' {
            $context = Read-IacContext -Root $script:root
            $context.State.initialized = $true
            $context.State.stack = @('Azure')
            $result = Invoke-IacPlan -Context $context -Approve { $false }
            $result.Applied | Should -BeFalse
            $result.ManagedFileCount | Should -Be 0
            Test-Path -LiteralPath $script:root | Should -BeFalse
        }
        It 'rejects malformed, duplicate and unsafe catalog records' {
            $moduleCopy = Join-Path $TestDrive 'catalog-copy'
            Copy-Item -LiteralPath $script:ResourceRoot -Destination $moduleCopy -Recurse
            $originalRoot = $script:ResourceRoot
            try {
                $script:ResourceRoot = $moduleCopy
                $catalogFile = "$moduleCopy/Catalog/skills.json"
                $catalog = [IO.File]::ReadAllText($catalogFile) | ConvertFrom-Json
                $catalog.skills[0].name = $catalog.skills[1].name
                [IO.File]::WriteAllText($catalogFile, ($catalog | ConvertTo-Json -Depth 10))
                { Read-IacCatalog -Name skills } | Should -Throw '*duplicate*'
                $catalog.skills[0].name = '../unsafe'
                [IO.File]::WriteAllText($catalogFile, ($catalog | ConvertTo-Json -Depth 10))
                { Read-IacCatalog -Name skills } | Should -Throw '*invalid*'
                [IO.File]::WriteAllText($catalogFile, '{"schemaVersion":1}')
                { Read-IacCatalog -Name skills } | Should -Throw '*invalid*'
            } finally {
                $script:ResourceRoot = $originalRoot
            }
        }
        It 'rejects concurrent access to the project vault' {
            $vault = Get-IacVault -Root $script:root
            Initialize-IacVault -Vault $vault
            $lock = [IO.File]::Open("$vault/operation.lock", 'OpenOrCreate', 'ReadWrite', 'None')
            try {
                { Invoke-IacTransaction -Root $script:root -Changes $changes } | Should -Throw
                Test-Path -LiteralPath $script:root | Should -BeFalse
            } finally {
                $lock.Dispose()
            }
        }
        It 'prevents linked output directories' {
            $externalDirectory = Join-Path $TestDrive 'other'
            $null = [IO.Directory]::CreateDirectory($externalDirectory)
            $null = [IO.Directory]::CreateDirectory($script:root)
            $linkType = if ($IsWindows) {
                'Junction'
            } else {
                'SymbolicLink'
            }
            $null = New-Item -ItemType $linkType -Path "$script:root/.agents" -Target $externalDirectory
            { Initialize-IacProject $script:root -Provider OpenAICodex } | Should -Throw '*linked*'
            [IO.Directory]::GetFileSystemEntries($externalDirectory).Length | Should -Be 0
        }
        It 'validates legacy inventories and requires an explicit ID' {
            $backupId = [guid]::NewGuid().ToString('N')
            $legacyBackup = "$script:root/.iac-ai-toolkit/backups/$backupId"
            $null = [IO.Directory]::CreateDirectory($legacyBackup)
            [IO.File]::WriteAllText("$legacyBackup/manifest.json", '{"schemaVersion":1,"files":["AGENTS.md"]}')
            [IO.File]::WriteAllText("$legacyBackup/AGENTS.md", 'previous')
            { Restore-IacAITooling $script:root } | Should -Throw
            $null = Restore-IacAITooling $script:root -BackupId $backupId
            [IO.File]::ReadAllText("$script:root/AGENTS.md") | Should -Be 'previous'
        }
        It 'blocks ordinary writes until pending changes are recovered' {
            $backupId = Invoke-IacTransaction -Root $script:root -Changes $changes
            $vault = Get-IacVault -Root $script:root
            [IO.File]::Move("$vault/$backupId/manifest.json", "$vault/$backupId/pending.json")
            { Initialize-IacProject $script:root -Force } | Should -Throw '*Interrupted*'
            $null = Restore-IacAITooling $script:root -BackupId $backupId
            Test-Path -LiteralPath "$script:root/AGENTS.md" | Should -BeFalse
        }
        It 'rejects damaged original bytes before writing' {
            $null = [IO.Directory]::CreateDirectory($script:root)
            [IO.File]::WriteAllBytes("$script:root/CLAUDE.md", @(1))
            Add-IacChange -Changes $changes -Name CLAUDE.md -Before @(1) -After @(2)
            $backupId = Invoke-IacTransaction -Root $script:root -Changes $changes
            $vault = Get-IacVault -Root $script:root
            $backupFile = Get-ChildItem -LiteralPath "$vault/$backupId" -Filter '*.bin'
            [IO.File]::WriteAllBytes($backupFile.FullName, @(3))
            { Restore-IacAITooling $script:root -BackupId $backupId } | Should -Throw '*integrity*'
            Test-Path -LiteralPath "$script:root/AGENTS.md" | Should -BeTrue
        }
        It 'validates catalog dependencies and rejects cycles' {
            $skills = @(Read-IacCatalog -Name skills)
            $skills[0].dependencies = @('missing')
            { Resolve-IacSkillSet -Skills $skills -Names $skills.name } | Should -Throw '*unknown*'
            $skills[0].dependencies = @($skills[1].name)
            $skills[1].dependencies = @($skills[0].name)
            { Resolve-IacSkillSet -Skills $skills -Names $skills.name } | Should -Throw '*cyclic*'
        }
        It 'merges supported settings and preserves ambiguous input' {
            $existing = '{"other":1,"recommendations":["a"]}'
            $result = Merge-IacSetting -Existing $existing -Generated '{"recommendations":["a","b"]}'
            ($result | ConvertFrom-Json).other | Should -Be 1
            ($result | ConvertFrom-Json).recommendations.Count | Should -Be 2
            Merge-IacSetting -Existing '{/*a*/}' -Generated '{}' | Should -BeNullOrEmpty
        }
        It 'restores original bytes and rejects extra inventory' {
            $null = [IO.Directory]::CreateDirectory($script:root)
            [IO.File]::WriteAllBytes("$script:root/CLAUDE.md", @(255, 0, 254))
            Add-IacChange -Changes $changes -Name CLAUDE.md -Before @(255, 0, 254) -After @(4)
            $backupId = Invoke-IacTransaction -Root $script:root -Changes $changes
            $restorePlan = Read-IacRestore -Root $script:root -BackupId $backupId
            $null = Invoke-IacTransaction -Root $script:root @restorePlan
            Test-Path -LiteralPath "$script:root/AGENTS.md" | Should -BeFalse
            [Convert]::ToHexString([IO.File]::ReadAllBytes("$script:root/CLAUDE.md")) | Should -Be 'FF00FE'
            $vault = Get-IacVault -Root $script:root
            [IO.File]::WriteAllText("$vault/$backupId/extra", 'unexpected')
            { Read-IacRestore -Root $script:root -BackupId $backupId } | Should -Throw '*Unexpected backup*'
        }
    }
}
