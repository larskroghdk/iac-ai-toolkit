function Read-IacCatalog {
    param(
        [ValidateSet(
            'mcp-servers',
            'profiles',
            'providers',
            'skills'
        )]
        [string]$Name
    )
    $catalogJson = [IO.File]::ReadAllText("$script:ResourceRoot/Catalog/$Name.json")
    try {
        $schemaPath = "$script:ResourceRoot/schemas/$Name.schema.json"
        if (!(Test-Json -Json $catalogJson -SchemaFile $schemaPath -ErrorAction Stop)) {
            throw 'Invalid schema.'
        }
        $catalog = $catalogJson | ConvertFrom-Json -DateKind String
    } catch {
        throw "Invalid $Name catalog. Check the packaged JSON schema."
    }
    $collectionName = if ($Name -eq 'mcp-servers') {
        'servers'
    } else {
        $Name
    }
    $records = $catalog.$collectionName
    if (@($records.name | Sort-Object -Unique).Count -ne $records.Count) {
        throw "Duplicate $Name identifier."
    }
    if ($Name -eq 'skills') {
        foreach ($skill in $records) {
            if ($skill.name -match '^(con|prn|aux|nul|com[1-9]|lpt[1-9])$') {
                throw 'Reserved skill name.'
            }
            foreach ($stack in $skill.stack) {
                if ($stack -cne 'Common' -and $stack -cnotin $script:Stacks) {
                    throw 'Unknown skill stack.'
                }
            }
        }
        $null = Resolve-IacSkillSet -Skills $records -Names $records.name
    }
    if ($Name -eq 'providers') {
        if ($records.Count -ne 4) {
            throw 'Missing provider.'
        }
        foreach ($provider in $records) {
            if ($provider.agentSkills -ne ($provider.skills.Count -gt 0) -or
                ('CLAUDE.md' -in $provider.instructions -and 'AGENTS.md' -notin $provider.instructions)) {
                throw 'Inconsistent provider output.'
            }
        }
    }
    if ($Name -eq 'profiles') {
        $skills = (Read-IacCatalog -Name skills).name
        $servers = (Read-IacCatalog -Name mcp-servers).name
        foreach ($catalogProfile in $records) {
            foreach ($stack in $catalogProfile.stacks) {
                if ($stack -cnotin $script:Stacks) {
                    throw 'Unknown profile stack.'
                }
            }
            foreach ($skill in $catalogProfile.skills) {
                if ($skill -cnotin $skills) {
                    throw 'Unknown profile skill.'
                }
            }
            foreach ($server in $catalogProfile.mcp) {
                if ($server -cnotin $servers) {
                    throw 'Unknown profile server.'
                }
            }
        }
    }
    return $records
}

function Resolve-IacSkillSet {
    param(
        $Skills,
        [string[]]$Names
    )
    $remainingNames = @($Names | Sort-Object -Unique)
    $resolvedSkills = @{}
    while ($remainingNames.Count) {
        $unresolvedNames = foreach ($name in $remainingNames) {
            $skill = $Skills.Where({ $_.name -eq $name }, 'First')[0]
            if (!$skill) {
                throw 'Unknown skill or dependency.'
            }
            if ($skill.dependencies.Where({ !$resolvedSkills.ContainsKey($_) }).Count) {
                $skill.name
                $skill.dependencies
            } else {
                $resolvedSkills[$skill.name] = $true
            }
        }
        $pendingNames = @($unresolvedNames | Where-Object { !$resolvedSkills.ContainsKey($_) } | Sort-Object -Unique)
        if ($pendingNames.Count -and ($pendingNames -join ',') -eq ($remainingNames -join ',')) {
            throw 'Cyclic skill dependency.'
        }
        $remainingNames = $pendingNames
    }
    $Skills | Where-Object { $resolvedSkills.ContainsKey($_.name) }
}
