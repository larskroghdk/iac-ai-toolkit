$ErrorActionPreference = 'Stop'
$localAppData = [Environment]::GetFolderPath('LocalApplicationData', 'DoNotVerify')
$script:BackupRoot = Join-Path $localAppData 'IacAiToolkit/backups'
$script:StateName = '.iac-ai-toolkit/state.json'
$script:McpName = '.iac-ai-toolkit/mcp-selected.json'
$script:ResourceRoot = $PSScriptRoot
$script:Stacks = @(
    'Ansible', 'AWS', 'Azure', 'GCP', 'GitHubActions', 'Linux', 'OpenTofu', 'Packer', 'PowerShell', 'RESTAPI',
    'ServiceNow', 'Terraform', 'VMware', 'VMwareCloudDirector', 'VMwareCloudFoundation', 'Windows'
)
$sources = @(
    'Private/FileSafety', 'Private/Transaction', 'Private/Catalog', 'Private/State', 'Private/Rendering',
    'Public/Discovery', 'Public/Core', 'Public/Catalog', 'Public/ModelManager'
)
foreach ($source in $sources) {
    . "$PSScriptRoot/$source.ps1"
}
