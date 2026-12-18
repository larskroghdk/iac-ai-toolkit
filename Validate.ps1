#Requires -Version 7.6

[CmdletBinding()]
param(
    [ValidateSet(
        'All',
        'Analysis',
        'Tests'
    )]
    [string]$Check = 'All'
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Minor -ne 6 -or $PSVersionTable.PSVersion.Major -ne 7) {
    throw 'Use PowerShell 7.6 LTS.'
}

if ($Check -ne 'Tests') {
    Import-Module PSScriptAnalyzer -RequiredVersion 1.25.0
    $settingsPath = Join-Path $PSScriptRoot 'PSScriptAnalyzerSettings.psd1'
    $configuration = Import-PowerShellDataFile -LiteralPath $settingsPath
    $rules = Get-ScriptAnalyzerRule
    foreach ($name in $configuration.Rules.Keys + $configuration.ExcludeRules) {
        $rule = $rules | Where-Object RuleName -EQ $name
        if (!$rule) {
            throw "Unknown rule $name"
        }
        $properties = (($rule.ImplementingType -as [type]).GetProperties() | Where-Object CanWrite).Name
        foreach ($key in $configuration.Rules[$name].Keys) {
            if ($key -notin $properties) {
                throw "Invalid rule setting $name.$key"
            }
        }
    }
    $null = Test-ModuleManifest -Path "$PSScriptRoot/IacAiToolkit/IacAiToolkit.psd1"
    $encoding = [Text.UTF8Encoding]::new($false, $true)
    $files = @(
        Get-ChildItem -LiteralPath $PSScriptRoot -File
        foreach ($name in '.github', '.vscode', 'docs', 'IacAiToolkit', 'packaging', 'tests') {
            Get-ChildItem -LiteralPath "$PSScriptRoot/$name" -Recurse -File -Force
        }
    )
    foreach ($file in $files) {
        $text = $encoding.GetString([IO.File]::ReadAllBytes($file.FullName))
        if ($text.StartsWith([char]0xfeff)) {
            throw "Unexpected BOM in $file"
        }
        if ($file.Extension -eq '.json' -and !(Test-Json -Json $text)) {
            throw "Invalid JSON in $file"
        }
        if ($file.Extension -in '.ps1', '.psd1', '.psm1') {
            $parseErrors = $null
            $tokens = $null
            $syntaxTree = [Management.Automation.Language.Parser]::ParseFile(
                $file.FullName, [ref]$tokens, [ref]$parseErrors
            )
            if ($parseErrors.Count) {
                throw "Parser failure in $file"
            }
            $separator = $tokens.Where({ $_.Kind -eq 'Semi' }, 'First')
            if ($separator.Count) {
                throw "Use a newline instead of a semicolon in $file at line $($separator[0].Extent.StartLineNumber)."
            }
            $blocks = $syntaxTree.FindAll({
                    param(
                        $node
                    )
                    $node -is [Management.Automation.Language.ParamBlockAst] -or $node -is [Management.Automation.Language.HashtableAst]
                }, $true)
            foreach ($block in $blocks) {
                $previousLine = $block.Extent.StartLineNumber
                $entries = if ($block -is [Management.Automation.Language.ParamBlockAst]) {
                    $block.Parameters
                } else {
                    $block.KeyValuePairs | ForEach-Object { $_.Item1 }
                }
                foreach ($entry in $entries) {
                    $line = $entry.Extent.StartLineNumber
                    if ($line -le $previousLine -or $line -eq $block.Extent.EndLineNumber) {
                        throw "Place each parameter or hashtable key on its own line in $file at line $line."
                    }
                    $previousLine = $entry.Extent.EndLineNumber
                }
            }
        }
    }
    $lookupRules = @('PSUseCorrectCasing', 'PSShouldProcess', 'PSAvoidUsingPositionalParameters', 'PSAvoidUsingCmdletAliases', 'PSUseCmdletCorrectly')
    $configuration.ExcludeRules += $lookupRules
    $issues = @(
        Invoke-ScriptAnalyzer -Path $PSScriptRoot -Settings $configuration -Recurse -ErrorAction Stop
        foreach ($ruleName in $lookupRules) {
            Invoke-ScriptAnalyzer -Path $PSScriptRoot -Settings $settingsPath -IncludeRule $ruleName -Recurse
        }
    )
    if ($issues.Count) {
        $issues | Format-Table -Property RuleName, ScriptName, Line, Message -Wrap | Out-Host
        throw "$($issues.Count) analyzer findings."
    }
    Write-Information 'Static analysis passed.' -InformationAction Continue
}
if ($Check -ne 'Analysis') {
    Import-Module Pester -RequiredVersion 6.3.0
    $testResult = Invoke-Pester -Path "$PSScriptRoot/tests" -PassThru -Output Normal
    if (!$testResult.TotalCount -or $testResult.Result -ne 'Passed' -or $testResult.FailedContainersCount) {
        throw 'Pester validation failed.'
    }
}
