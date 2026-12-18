function Initialize-IacProject {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,
        [ValidateSet(
            'Ansible',
            'AWS',
            'Azure',
            'GCP',
            'GitHubActions',
            'Linux',
            'OpenTofu',
            'Packer',
            'PowerShell',
            'RESTAPI',
            'ServiceNow',
            'Terraform',
            'VMware',
            'VMwareCloudDirector',
            'VMwareCloudFoundation',
            'Windows'
        )]
        [ValidateNotNullOrEmpty()]
        [string[]]$Stack = @('PowerShell', 'Terraform', 'Azure'),
        [ValidateSet(
            'Preserve',
            'Replace',
            'ReplaceManaged'
        )]
        [string]$MergeMode = 'Preserve',
        [switch]$Force,
        [switch]$Detect,
        [ValidateSet(
            'Antigravity',
            'ClaudeCode',
            'GitHubCopilot',
            'OpenAICodex'
        )]
        [ValidateNotNullOrEmpty()]
        [string[]]$Provider = @('GitHubCopilot', 'ClaudeCode', 'OpenAICodex', 'Antigravity')
    )
    $context = Read-IacContext -Root (Resolve-IacProjectRoot -Path $Path)
    if ($Force) {
        $MergeMode = 'Replace'
    }
    $context.State.initialized = $true
    $context.State.providers = @($context.Providers.name | Where-Object { $_ -in $Provider })
    if ($Detect -and [IO.Directory]::Exists($context.Root)) {
        $Stack += (Get-IacDetectedStack -ProjectRoot $context.Root).Stack
    }
    $context.State.stack = @($script:Stacks | Where-Object { $_ -in $Stack })
    $approval = {
        param(
            $Target
        )
        $PSCmdlet.ShouldProcess($Target, 'Commit toolkit changes')
    }
    Invoke-IacPlan -Approve $approval -Context $context -Mode $MergeMode
}

function Sync-IacAITooling {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,
        [ValidateSet(
            'Preserve',
            'ReplaceManaged'
        )]
        [string]$MergeMode = 'Preserve',
        [switch]$Detect
    )
    $approval = {
        param(
            $Target
        )
        $PSCmdlet.ShouldProcess($Target, 'Commit toolkit changes')
    }
    Invoke-IacSync -Path $Path -Detect:$Detect -MergeMode $MergeMode -Approve $approval
}

function Update-IacAITooling {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,
        [switch]$Detect
    )
    $approval = {
        param(
            $Target
        )
        $PSCmdlet.ShouldProcess($Target, 'Commit toolkit changes')
    }
    Invoke-IacSync -Path $Path -Detect:$Detect -MergeMode ReplaceManaged -Approve $approval
}

function Test-IacAITooling {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )
    (Get-IacAIToolingReport -Path $Path).Test
}

function Get-IacAIToolingReport {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Path
    )
    $root = Resolve-IacProjectRoot -Path $Path
    $issues = [Collections.Generic.List[string]]::new()
    $outdatedFiles = [Collections.Generic.List[string]]::new()
    $state = $null
    try {
        $context = Read-IacContext -Root $root
        if ($null -eq $context.Original) {
            $issues.Add('Toolkit state is missing.')
        } else {
            $state = $context.State
            $expectedFiles = Get-IacOutput -Context $context
            foreach ($name in $context.Conflicts) {
                $issues.Add("Unconfirmed file ownership: $name")
            }
            foreach ($name in $state.managedFiles) {
                $fileBytes = Read-IacFile -Path (Resolve-IacFile -Root $root -Name $name)
                if ($null -eq $fileBytes) {
                    $issues.Add("Missing managed file: $name")
                    continue
                }
                if ((Get-IacHash -Bytes $fileBytes) -cne $state.hashes[$name]) {
                    $issues.Add("Modified managed file: $name")
                }
                if ($name.EndsWith('.json') -and
                    !(Test-Json -Json ([Text.Encoding]::UTF8.GetString($fileBytes)) -ErrorAction SilentlyContinue)) {
                    $issues.Add("Invalid JSON: $name")
                }
                $expectedHash = if ($expectedFiles.Contains($name)) {
                    Get-IacHash -Bytes ([Text.Encoding]::UTF8.GetBytes($expectedFiles[$name]))
                }
                if ($expectedHash -cne $state.hashes[$name]) {
                    $outdatedFiles.Add($name)
                }
            }
        }
    } catch {
        $issues.Add('Invalid state, catalog or managed file. Check paths, permissions and schema versions.')
    }
    [pscustomobject]@{
        ProjectRoot = $root
        Initialized = [bool]$state.initialized
        State       = $state
        Test        = [pscustomobject]@{
            IsValid    = $issues.Count -eq 0
            DriftCount = $issues.Count
            Issues     = @($issues)
            Outdated   = @($outdatedFiles)
        }
    }
}

function Restore-IacAITooling {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory, Position = 0)]
        [ValidateNotNullOrEmpty()]
        [string]$Path,
        [ValidatePattern('^[a-fA-F0-9]{32}\z')]
        [string]$BackupId
    )
    $root = Resolve-IacProjectRoot -Path $Path
    $originalState = Read-IacFile -Path (Resolve-IacFile -Root $root -Name $script:StateName)
    $restore = Read-IacRestore -Root $root -BackupId $BackupId
    if ($PSCmdlet.ShouldProcess("$root ($($restore.Changes.Keys -join ', '))", 'Restore backup')) {
        Invoke-IacTransaction -Root $root -OriginalState $originalState @restore
    }
}
