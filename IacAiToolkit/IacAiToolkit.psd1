@{
    RootModule           = 'IacAiToolkit.psm1'
    ModuleVersion        = '1.0.0'
    GUID                 = 'b2dbd1d5-2d4e-4f6d-8f9a-2ce5fb13f5de'
    Author               = 'larskroghdk'
    CompanyName          = 'larskroghdk'
    Copyright            = '(c) larskroghdk'
    Description          = 'Initialize and maintain AI-assisted Infrastructure as Code projects in VS Code.'
    PowerShellVersion    = '7.6'
    CompatiblePSEditions = @('Core')
    FunctionsToExport    = @(
        'Initialize-IacProject',
        'Sync-IacAITooling',
        'Test-IacAITooling',
        'Update-IacAITooling',
        'Restore-IacAITooling',
        'Get-IacAIToolingReport',
        'Get-IacSkill',
        'Install-IacSkill',
        'Update-IacSkill',
        'Remove-IacSkill',
        'Test-IacSkill',
        'Get-IacProfile',
        'Get-IacProvider',
        'Get-IacMcpServer',
        'Install-IacMcpServer',
        'Test-IacMcpServer',
        'Get-IacModelRecommendation',
        'Get-IacDetectedStack'
    )
    CmdletsToExport      = @()
    VariablesToExport    = @()
    AliasesToExport      = @()
    PrivateData          = @{
        PSData = @{
            Tags       = @('IaC', 'Terraform', 'OpenTofu', 'Packer', 'Azure', 'AWS', 'GCP', 'VSCode', 'Copilot')
            ProjectUri = 'https://github.com/larskroghdk/iac-ai-toolkit'
        }
    }
}
