function Format-IacSkill {
    param(
        $Skill
    )
    $description = $Skill.description.Replace("'", "''")
    @(
        '---'
        "name: $($Skill.name)"
        "description: '$description'"
        '---'
        ''
        "# $($Skill.name)"
        ''
        $Skill.activation
        foreach ($section in 'prerequisites', 'rules', 'validation') {
            ''
            "## $($section.Substring(0,1).ToUpperInvariant())$($section.Substring(1))"
            ''
            foreach ($line in $Skill.$section) {
                "- $line"
            }
        }
        ''
    ) -join "`n"
}

function Get-IacOutput {
    param(
        $Context
    )
    $state = $Context.State
    $files = [ordered]@{}
    $providers = @($Context.Providers | Where-Object { $_.name -in $state.providers })
    $skillDirectories = @($providers | ForEach-Object { $_.skills } | Select-Object -Unique)
    $skillNames = @($state.skills)
    if ($state.initialized) {
        foreach ($skill in $Context.Skills) {
            if ($skill.name -notin $state.excludedSkills -and
                ('Common' -in $skill.stack -or $skill.stack.Where({ $_ -in $state.stack }).Count)) {
                $skillNames += $skill.name
            }
        }
    }
    $selectedSkills = @(Resolve-IacSkillSet -Skills $Context.Skills -Names $skillNames)
    if (!$skillDirectories.Count -and $state.skills.Count) {
        throw 'No selected provider supports skills.'
    }
    $skillIndex = foreach ($skill in $selectedSkills) {
        if ($skill.name -in $state.excludedSkills) {
            throw "Required skill cannot be removed: $($skill.name)"
        }
        $skillContent = Format-IacSkill -Skill $skill
        foreach ($directory in $skillDirectories) {
            $files["$directory/$($skill.name)/SKILL.md"] = $skillContent
        }
        if ($skillDirectories.Count) {
            "- $($skillDirectories[0])/$($skill.name)/SKILL.md — $($skill.description)"
        }
    }
    if ($state.initialized) {
        $instructions = @(
            '# Project instructions'
            ''
            "Stack: $($state.stack -join ', ')"
            ''
            [IO.File]::ReadAllText("$script:ResourceRoot/standards.md").Trim().ReplaceLineEndings("`n")
            if ($skillIndex) {
                ''
                '## Skills'
                ''
                $skillIndex
            }
            ''
        ) -join "`n"
        foreach ($provider in $providers) {
            foreach ($name in $provider.instructions) {
                $files[$name] = if ($name -eq 'CLAUDE.md') {
                    "@AGENTS.md`n"
                } else {
                    $instructions
                }
            }
        }
        $recommendations = @(
            if ('PowerShell' -in $state.stack) {
                'ms-vscode.powershell'
            }
            if ('Terraform' -in $state.stack -or 'OpenTofu' -in $state.stack) {
                'hashicorp.terraform'
            }
            if ('GitHubCopilot' -in $state.providers) {
                'github.copilot-chat'
            }
        )
        $files['.vscode/extensions.json'] = @{
            recommendations = $recommendations
        } | ConvertTo-Json
        $files['.vscode/settings.json'] = [ordered]@{
            'files.encoding'               = 'utf8'
            'files.insertFinalNewline'     = $true
            'files.trimTrailingWhitespace' = $true
        } | ConvertTo-Json
    }
    if ($state.mcp.Count) {
        $files[$script:McpName] = [ordered]@{
            schemaVersion = 2
            providers     = $state.mcpProviders
            servers       = $state.mcp
        } | ConvertTo-Json
    }
    return $files
}

function Merge-IacSetting {
    param(
        [string]$Existing,
        [string]$Generated
    )
    try {
        $null = [Text.Json.JsonDocument]::Parse($Existing, [Text.Json.JsonDocumentOptions]::new()).Dispose()
        $settings = $Existing | ConvertFrom-Json -AsHashtable -DateKind String
        if ($settings -isnot [Collections.IDictionary]) {
            return
        }
        $defaults = $Generated | ConvertFrom-Json -AsHashtable
        foreach ($key in $defaults.Keys) {
            if (!$settings.Contains($key)) {
                $settings[$key] = $defaults[$key]
            } elseif ($key -eq 'recommendations') {
                if ($settings[$key] -isnot [array] -or $settings[$key].Where({ $_ -isnot [string] }).Count) {
                    return
                }
                $settings[$key] = @($settings[$key] + $defaults[$key] | Select-Object -Unique)
            }
        }
        return $settings | ConvertTo-Json -Depth 100 -WarningAction Stop
    } catch {
        return
    }
}
