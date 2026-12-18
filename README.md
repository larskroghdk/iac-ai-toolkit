# 🧰 IaC AI Toolkit

PowerShell 7.6 LTS commands for maintaining project instructions, agent skills and VS Code settings in Infrastructure as Code repositories. The module works from a local catalog. It does not authenticate to providers, start MCP servers or deploy infrastructure.

## 🚀 Quick start

From the repository root, choose a project directory you control. Review the preview before applying changes.

```powershell
Import-Module ./IacAiToolkit/IacAiToolkit.psd1
$project = 'C:\Git\Projects\MyIaC'
$options = @{
    Path = $project
    Stack = 'PowerShell', 'Terraform', 'Azure'
    Provider = 'ClaudeCode', 'OpenAICodex', 'Antigravity', 'GitHubCopilot'
}
Initialize-IacProject @options -WhatIf
$result = Initialize-IacProject @options
$result | Select-Object Applied, ManagedFileCount, BackupId, Conflicts
Test-IacAITooling -Path $project
```

On Linux, set `$project` to a local filesystem path. The compatibility wrapper accepts the same initialization arguments from a PowerShell session.

```powershell
./Initialize-IacProject.ps1 @options -Detect -WhatIf
```

## 🛠️ Manage a project

```powershell
Get-IacDetectedStack -ProjectRoot $project
Get-IacAIToolingReport -Path $project
Sync-IacAITooling -Path $project -WhatIf
Update-IacAITooling -Path $project -Detect -WhatIf
```

`Sync-IacAITooling` recreates missing files using saved selections. `Update-IacAITooling` refreshes unchanged managed content. Add `-Detect` to include additional detected stacks. Detection uses file names and paths, skips common build and dependency directories, and reports partial scans.

| Merge mode          | Existing files                                                                                                      |
| ------------------- | ------------------------------------------------------------------------------------------------------------------- |
| Preserve (default)  | Keep existing content and create missing files.                                                                     |
| ReplaceManaged      | Update owned files only when their SHA-256 hashes still match. Merge supported editor defaults and recommendations. |
| Replace or `-Force` | Explicitly replace targeted files, including unowned and edited content. Preview the entire selection first.        |

Inspect `Conflicts` for files the toolkit left alone. Local edits, including JSON with comments, are preserved during managed updates. Changing a provider or stack leaves obsolete files in place. Review `Outdated` in the test result before removing them.

Keep `.iac-ai-toolkit/` out of version control. State contains selections, paths and hashes. A protected per-user digest checks ownership. When migrating version 1 state, moving a checkout or losing the digest, only exact generated matches qualify for adoption. Back up incomplete legacy state separately and reinitialize with known selections if it lacks stack or provider data.

## ♻️ Recovery

Changes return a `BackupId`. No-op operations create no backups. Use the ID from the change to undo. Restoring the first initialization can remove its generated files.

```powershell
if ($result.BackupId) {
    Restore-IacAITooling -Path $project -BackupId $result.BackupId -WhatIf
}
```

Omit `-WhatIf` after reviewing the targets. Omitting the ID selects the latest completed backup for this checkout. Restore refuses conflicting edits. An interrupted operation reports the ID needed for explicit recovery. A legacy project-local backup requires its explicit ID and a trusted manifest because it has no integrity hashes. Recheck state after legacy restore.

Backups contain original bytes and can include secrets. They are access-restricted, not encrypted by the toolkit. Locate the per-user backup root with the following command.

```powershell
Join-Path ([Environment]::GetFolderPath('LocalApplicationData', 'DoNotVerify')) 'IacAiToolkit/backups'
```

Keep the ownership digest and pending recovery records. Remove completed backup directories manually only after confirming they are no longer needed. Use a local filesystem and avoid other writers during updates.

## 🔌 Providers and catalogs

| Provider      | Instruction files                          | Skill roots    |
| ------------- | ------------------------------------------ | -------------- |
| GitHubCopilot | AGENTS.md, .github/copilot-instructions.md | .agents/skills |
| ClaudeCode    | CLAUDE.md imports AGENTS.md                | .claude/skills |
| OpenAICodex   | AGENTS.md                                  | .agents/skills |
| Antigravity   | AGENTS.md                                  | .agents/skills |

Initialization defaults to all four providers. [Copilot](https://docs.github.com/en/copilot/concepts/customizations/agent-skills) and [Antigravity](https://antigravity.google/docs/skills/) read the same skills as Codex.

```powershell
Get-IacProvider
Get-IacProfile -Name Terraform
Get-IacSkill -Stack Terraform
Test-IacSkill -Name terraform-development
Install-IacSkill -Path $project -Name linux-automation -WhatIf
Update-IacSkill -Path $project -Name linux-automation -WhatIf
Remove-IacSkill -Path $project -Name linux-automation -WhatIf
Get-IacMcpServer
Test-IacMcpServer -Name microsoft-learn
Install-IacMcpServer -Path $project -Name microsoft-learn -WhatIf
Get-IacModelRecommendation -TaskClass CodeReview
```

Profiles describe reusable selections. Skills include required dependencies. Removal preserves neighboring content and refuses to remove required or edited files. Standalone skill installs target Copilot, Claude Code and Codex until project initialization sets providers.

MCP selection writes identifiers to `.iac-ai-toolkit/mcp-selected.json`. Every selected provider must support every selected server. Write-capable entries require `-AllowWriteAccess`. Configure credentials separately in your provider. The optional model manifest supplies a `recommendations` array with one record per provider and task class, including a model name and optional reasoning effort.

See [development and validation](.github/CONTRIBUTING.md) and [Chocolatey packaging](docs/chocolatey.md).
