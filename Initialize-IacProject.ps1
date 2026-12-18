#Requires -Version 7.6

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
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
    [string[]]$Provider = @('GitHubCopilot', 'ClaudeCode', 'OpenAICodex', 'Antigravity')
)

$ErrorActionPreference = 'Stop'

Import-Module (Join-Path $PSScriptRoot 'IacAiToolkit/IacAiToolkit.psd1') -Force

Initialize-IacProject @PSBoundParameters
