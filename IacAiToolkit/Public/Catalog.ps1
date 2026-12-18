function Get-IacSkill {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Name,
        [ValidateNotNullOrEmpty()]
        [string[]]$Stack
    )
    foreach ($record in Read-IacCatalog -Name skills) {
        if ($Name -and $record.name -ne $Name) {
            continue
        }
        if ($Stack -and 'Common' -notin $record.stack -and !$record.stack.Where({ $_ -in $Stack }).Count) {
            continue
        }
        $record
    }
}

function Test-IacSkill {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )
    $issues = @()
    $records = @()
    try {
        $records = @(Get-IacSkill @PSBoundParameters)
        if (!$records.Count) {
            $issues += 'No matching skills found.'
        }
    } catch {
        $issues += 'Catalog validation failed.'
    }
    [pscustomobject]@{
        IsValid    = !$issues.Count
        SkillCount = $records.Count
        Issues     = $issues
    }
}

function Get-IacMcpServer {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )
    foreach ($record in Read-IacCatalog -Name mcp-servers) {
        if ($Name -and $record.name -ne $Name) {
            continue
        }
        $record
    }
}

function Test-IacMcpServer {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )
    $issues = @()
    $records = @()
    try {
        $records = @(Get-IacMcpServer @PSBoundParameters)
        if (!$records.Count) {
            $issues += 'No matching MCP servers found.'
        }
    } catch {
        $issues += 'Catalog validation failed.'
    }
    [pscustomobject]@{
        IsValid     = !$issues.Count
        ServerCount = $records.Count
        Issues      = $issues
    }
}

function Get-IacProvider {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )
    foreach ($record in Read-IacCatalog -Name providers) {
        if ($Name -and $record.name -ne $Name) {
            continue
        }
        $record
    }
}

function Get-IacProfile {
    [CmdletBinding()]
    param(
        [ValidateNotNullOrEmpty()]
        [string]$Name
    )
    foreach ($record in Read-IacCatalog -Name profiles) {
        if ($Name -and $record.name -ne $Name) {
            continue
        }
        $record
    }
}

function Install-IacSkill {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$Path,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name
    )
    $approval = {
        param(
            $Target
        )
        $PSCmdlet.ShouldProcess($Target, 'Commit toolkit changes')
    }
    Invoke-IacSkillInstall -Path $Path -Name $Name -Approve $approval
}

function Remove-IacSkill {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$Path,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name
    )
    $context = Read-IacContext -Root (Resolve-IacProjectRoot -Path $Path)
    foreach ($requestedName in $Name) {
        if ($requestedName -notin $context.Skills.name) {
            throw 'Unknown skill.'
        }
    }
    $state = $context.State
    $state.skills = @($state.skills | Where-Object { $_ -notin $Name })
    $state.excludedSkills = @($context.Skills.name | Where-Object { $_ -in $Name -or $_ -in $state.excludedSkills })
    $approval = {
        param(
            $Target
        )
        $PSCmdlet.ShouldProcess($Target, 'Commit toolkit changes')
    }
    Invoke-IacPlan -Approve $approval -Context $context -SkillOnly -Remove $Name
}

function Update-IacSkill {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$Path,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name
    )
    $approval = {
        param(
            $Target
        )
        $PSCmdlet.ShouldProcess($Target, 'Commit toolkit changes')
    }
    Invoke-IacSkillInstall -Path $Path -Name $Name -Approve $approval
}

function Install-IacMcpServer {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [string]$Path,
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Name,
        [ValidateSet(
            'Antigravity',
            'ClaudeCode',
            'GitHubCopilot',
            'OpenAICodex'
        )]
        [ValidateNotNullOrEmpty()]
        [string[]]$Provider = @('GitHubCopilot'),
        [switch]$AllowWriteAccess
    )
    $context = Read-IacContext -Root (Resolve-IacProjectRoot -Path $Path)
    $servers = $context.Servers ?? @(Read-IacCatalog -Name mcp-servers)
    foreach ($requestedName in $Name) {
        $server = $servers.Where({ $_.name -eq $requestedName }, 'First')[0]
        if (!$server) {
            throw 'Unknown MCP server.'
        }
        if ($server.writeAccess -and !$AllowWriteAccess) {
            throw 'Write-capable servers require -AllowWriteAccess.'
        }
        foreach ($target in $Provider) {
            if ($target -notin $server.providerSupport) {
                throw 'Unsupported server and provider combination.'
            }
        }
    }
    $context.State.mcp = @($servers.name | Where-Object { $_ -in $Name })
    $context.State.mcpProviders = @($context.Providers.name | Where-Object { $_ -in $Provider })
    $approval = {
        param(
            $Target
        )
        $PSCmdlet.ShouldProcess($Target, 'Commit toolkit changes')
    }
    Invoke-IacPlan -Approve $approval -Context $context -McpOnly
}
