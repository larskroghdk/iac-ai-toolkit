function Read-IacContext {
    param(
        [string]$Root
    )
    $statePath = Resolve-IacFile -Root $Root -Name $script:StateName
    $stateBytes = Read-IacFile -Path $statePath
    $state = [ordered]@{
        schemaVersion  = 2
        toolkitVersion = $ExecutionContext.SessionState.Module.Version.ToString()
        initialized    = $false
        stack          = @()
        providers      = @('GitHubCopilot', 'ClaudeCode', 'OpenAICodex')
        skills         = @()
        excludedSkills = @()
        mcp            = @()
        mcpProviders   = @()
        managedFiles   = @()
        hashes         = [ordered]@{}
    }
    $context = @{
        Root         = $Root
        State        = $state
        Original     = $stateBytes
        InitialCount = 0
        Providers    = @(Read-IacCatalog -Name providers)
        Skills       = @(Read-IacCatalog -Name skills)
        Conflicts    = [Collections.Generic.List[string]]::new()
    }
    if ($null -eq $stateBytes) {
        return $context
    }
    try {
        $savedState = [Text.Encoding]::UTF8.GetString($stateBytes) | ConvertFrom-Json -AsHashtable -DateKind String
    } catch {
        throw 'Malformed toolkit state.'
    }
    if ($savedState -isnot [Collections.IDictionary] -or
        $savedState.schemaVersion -isnot [long] -or
        $savedState.schemaVersion -notin 1, 2) {
        throw 'Unsupported toolkit state version.'
    }
    Read-IacSelection -Context $context -SavedState $savedState
    Read-IacOwnership -Context $context -SavedState $savedState
    return $context
}

function Read-IacSelection {
    param(
        $Context,
        $SavedState
    )
    $state = $Context.State
    $isLegacy = $SavedState.schemaVersion -eq 1
    if ($isLegacy) {
        $state.initialized = $true
        $selectionFields = 'stack', 'providers', 'managedFiles'
    } else {
        if ($SavedState.initialized -isnot [bool] -or $SavedState.hashes -isnot [Collections.IDictionary]) {
            throw 'Invalid state fields.'
        }
        $state.initialized = $SavedState.initialized
        $selectionFields = 'stack', 'providers', 'skills', 'excludedSkills', 'mcp', 'mcpProviders', 'managedFiles'
    }
    foreach ($key in $selectionFields) {
        $values = $SavedState[$key]
        if ($values -isnot [array] -or @($values | Sort-Object -Unique).Count -ne $values.Count) {
            throw "Invalid state field: $key"
        }
        foreach ($value in $values) {
            if ($value -isnot [string] -or !$value) {
                throw "Invalid state value: $key"
            }
        }
        $state[$key] = $values
    }
    if (!$state.providers.Count -or ($state.initialized -and !$state.stack.Count)) {
        throw 'Incomplete project selections.'
    }
    foreach ($stack in $state.stack) {
        if ($stack -notin $script:Stacks) {
            throw 'Invalid stack.'
        }
    }
    foreach ($provider in $state.providers + $state.mcpProviders) {
        if ($provider -notin $Context.Providers.name) {
            throw 'Invalid provider.'
        }
    }
    foreach ($name in $state.skills + $state.excludedSkills) {
        if ($name -notin $Context.Skills.name) {
            throw 'Invalid skill.'
        }
    }
    if ([bool]$state.mcp.Count -ne [bool]$state.mcpProviders.Count) {
        throw 'Incomplete MCP selection.'
    }
    if ($state.mcp.Count) {
        $servers = @(Read-IacCatalog -Name mcp-servers)
        $Context.Servers = $servers
        foreach ($name in $state.mcp) {
            $server = $servers.Where({ $_.name -eq $name }, 'First')[0]
            if (!$server -or $state.mcpProviders.Where({ $_ -notin $server.providerSupport }).Count) {
                throw 'Invalid MCP selection.'
            }
        }
    }
    if (!$isLegacy) {
        if ($SavedState.toolkitVersion -isnot [string] -or $SavedState.updatedAt -isnot [string] -or
            $SavedState.toolkitVersion -notmatch '^\d+\.\d+\.\d+(\.\d+)?\z' -or
            $SavedState.updatedAt -notmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{7}Z\z') {
            throw 'Invalid state metadata.'
        }
        $state.toolkitVersion = $SavedState.toolkitVersion
        $state.updatedAt = $SavedState.updatedAt
    }
}

function Read-IacOwnership {
    param(
        $Context,
        $SavedState
    )
    $state = $Context.State
    $isLegacy = $SavedState.schemaVersion -eq 1
    if (!$isLegacy -and $SavedState.hashes.Count -ne $state.managedFiles.Count) {
        throw 'Invalid ownership inventory.'
    }
    $vault = Get-IacVault -Root $Context.Root
    $receiptPath = "$vault/state.sha256"
    Assert-IacPath -Path $receiptPath
    $hasTrustedState = !$isLegacy -and [IO.File]::Exists($receiptPath) -and
    [IO.File]::ReadAllText($receiptPath) -ceq (Get-IacHash -Bytes $Context.Original)
    if (!$hasTrustedState) {
        $expectedFiles = Get-IacOutput -Context $Context
    }
    foreach ($name in $state.managedFiles) {
        $path = Resolve-IacFile -Root $Context.Root -Name $name
        if ($name -eq $script:StateName) {
            throw 'State cannot own itself.'
        }
        if ($name -match '/skills/([^/]+)/SKILL.md$' -and $Matches[1] -cnotin $Context.Skills.name) {
            throw 'Unknown managed skill.'
        }
        if (!$isLegacy) {
            $hash = $SavedState.hashes[$name]
            if ($hash -isnot [string] -or $hash -cnotmatch '^[A-F0-9]{64}\z') {
                throw 'Invalid ownership hash.'
            }
        }
        if (!$hasTrustedState) {
            $hash = Get-IacHash -Bytes (Read-IacFile -Path $path)
            if (!$expectedFiles.Contains($name) -or
                $hash -cne (Get-IacHash -Bytes ([Text.Encoding]::UTF8.GetBytes($expectedFiles[$name])))) {
                $Context.Conflicts.Add($name)
                continue
            }
        }
        $state.hashes[$name] = $hash
    }
    $state.managedFiles = @($state.hashes.Keys)
    $Context.InitialCount = $state.managedFiles.Count
}

function Invoke-IacPlan {
    param(
        [scriptblock]$Approve,
        $Context,
        [string]$Mode = 'ReplaceManaged',
        [string[]]$Remove = @(),
        [switch]$McpOnly,
        [switch]$SkillOnly
    )
    $state = $Context.State
    $root = $Context.Root
    $changes = [ordered]@{}
    $generatedFiles = Get-IacOutput -Context $Context
    $previousFiles = @($state.managedFiles | Where-Object { !$generatedFiles.Contains($_) })
    foreach ($name in @($generatedFiles.Keys) + $previousFiles) {
        if ($McpOnly -and $name -ne $script:McpName) {
            continue
        }
        if (!$McpOnly -and $name -eq $script:McpName) {
            continue
        }
        if ($SkillOnly -and $name.StartsWith('.vscode/')) {
            continue
        }
        $path = Resolve-IacFile -Root $root -Name $name
        $existingBytes = Read-IacFile -Path $path
        $hash = Get-IacHash -Bytes $existingBytes
        $isManaged = $state.hashes.Contains($name)
        if (!$generatedFiles.Contains($name)) {
            if ($name -notmatch '/skills/([^/]+)/SKILL.md$' -or $Matches[1] -notin $Remove) {
                continue
            }
            if ($hash -and $hash -cne $state.hashes[$name]) {
                throw "Modified skill cannot be removed: $name"
            }
            Add-IacChange -Changes $changes -Name $name -Before $existingBytes
            $state.hashes.Remove($name)
            continue
        }
        $hasLocalContent = $hash -and (!$isManaged -or $hash -cne $state.hashes[$name])
        if ($Mode -ne 'Replace' -and ($name -in $Context.Conflicts -or $hasLocalContent)) {
            if ($name -notin $Context.Conflicts) {
                $Context.Conflicts.Add($name)
            }
            continue
        }
        if ($hash -and $Mode -eq 'Preserve') {
            continue
        }
        $content = $generatedFiles[$name]
        if ($hash -and $Mode -eq 'ReplaceManaged' -and $name.StartsWith('.vscode/')) {
            $content = Merge-IacSetting -Existing ([Text.Encoding]::UTF8.GetString($existingBytes)) -Generated $content
            if (!$content) {
                $Context.Conflicts.Add($name)
                continue
            }
        }
        $generatedBytes = [Text.Encoding]::UTF8.GetBytes($content)
        Add-IacChange -Changes $changes -Name $name -Before $existingBytes -After $generatedBytes
        $state.hashes[$name] = Get-IacHash -Bytes $generatedBytes
        $null = $Context.Conflicts.Remove($name)
    }
    if (($McpOnly -or $SkillOnly) -and $Context.Conflicts.Count) {
        throw 'Selection conflicts with existing files. No changes applied.'
    }
    $state.managedFiles = @($state.hashes.Keys)
    $state.toolkitVersion = $ExecutionContext.SessionState.Module.Version.ToString()
    $serializedState = [Text.Encoding]::UTF8.GetBytes(($state | ConvertTo-Json -Depth 10))
    if ($changes.Count -or (Get-IacHash -Bytes $serializedState) -cne (Get-IacHash -Bytes $Context.Original)) {
        $state.updatedAt = [datetime]::UtcNow.ToString('o')
        $stateBytes = [Text.Encoding]::UTF8.GetBytes(($state | ConvertTo-Json -Depth 10))
        Add-IacChange -Changes $changes -Name $script:StateName -Before $Context.Original -After $stateBytes
    }
    $backupId = if ($changes.Count -and (& $Approve "$root ($($changes.Keys -join ', '))")) {
        Invoke-IacTransaction -Root $root -Changes $changes -OriginalState $Context.Original
    }
    $applied = !$changes.Count -or [bool]$backupId
    [pscustomobject]@{
        ProjectRoot      = $root
        Stack            = $state.stack
        Providers        = $state.providers
        ManagedFileCount = if ($applied) {
            $state.managedFiles.Count
        } else {
            $Context.InitialCount
        }
        MergeMode        = $Mode
        Applied          = $applied
        BackupId         = $backupId
        Changes          = @($changes.Keys)
        Conflicts        = @($Context.Conflicts)
    }
}

function Invoke-IacSync {
    param(
        $Path,
        [switch]$Detect,
        $MergeMode,
        $Approve
    )
    $context = Read-IacContext -Root (Resolve-IacProjectRoot -Path $Path)
    if (!$context.State.initialized) {
        throw 'Run Initialize-IacProject first.'
    }
    if ($Detect) {
        $combinedStacks = $context.State.stack + (Get-IacDetectedStack -ProjectRoot $context.Root).Stack
        $context.State.stack = @($script:Stacks | Where-Object { $_ -in $combinedStacks })
    }
    Invoke-IacPlan -Approve $Approve -Context $context -Mode $MergeMode
}

function Invoke-IacSkillInstall {
    param(
        $Path,
        $Name,
        $Approve
    )
    $context = Read-IacContext -Root (Resolve-IacProjectRoot -Path $Path)
    foreach ($requestedName in $Name) {
        if ($requestedName -notin $context.Skills.name) {
            throw 'Unknown skill.'
        }
    }
    $state = $context.State
    $requiredSkills = @(Resolve-IacSkillSet -Skills $context.Skills -Names $Name)
    $state.skills = @($context.Skills.name | Where-Object { $_ -in $Name -or $_ -in $state.skills })
    $state.excludedSkills = @($state.excludedSkills | Where-Object { $_ -notin $requiredSkills.name })
    Invoke-IacPlan -Approve $Approve -Context $context -SkillOnly
}
