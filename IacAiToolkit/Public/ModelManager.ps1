function Get-IacModelRecommendation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateSet(
            'Architecture',
            'CodeReview',
            'Development',
            'SecurityReview'
        )]
        [string]$TaskClass,
        [ValidateSet(
            'Antigravity',
            'ClaudeCode',
            'GitHubCopilot',
            'OpenAICodex'
        )]
        [string]$Provider = 'GitHubCopilot',
        [string]$ManifestPath
    )
    $source = 'No optional ai-model-manager manifest supplied'
    if ($ManifestPath) {
        if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) {
            throw "AI model manifest not found: $ManifestPath"
        }
        try {
            $manifest = Get-Content -LiteralPath $ManifestPath -Raw | ConvertFrom-Json -DateKind String
        } catch {
            throw 'Malformed model manifest.'
        }
        if ($manifest.recommendations -isnot [array]) {
            throw 'Expected a recommendations array.'
        }
        foreach ($record in $manifest.recommendations) {
            if ($null -ne $record.reasoningEffort -and $record.reasoningEffort -isnot [string]) {
                throw 'Invalid reasoning effort.'
            }
            foreach ($key in 'provider', 'taskClass', 'model') {
                if ($record.$key -isnot [string] -or [string]::IsNullOrWhiteSpace($record.$key)) {
                    throw 'Invalid recommendation.'
                }
            }
        }
        $source = 'No matching recommendation'
        $recommendations = @($manifest.recommendations | Where-Object {
                $_.taskClass -eq $TaskClass -and $_.provider -eq $Provider
            })
        if ($recommendations.Count -gt 1) {
            throw 'Ambiguous recommendation.'
        }
        if ($recommendations.Count -eq 1) {
            $record = $recommendations[0]
            return [pscustomobject]@{
                provider        = $Provider
                taskClass       = $TaskClass
                model           = $record.model
                reasoningEffort = $record.reasoningEffort
                source          = 'Local manifest'
            }
        }
    }
    return [pscustomobject]@{
        taskClass       = $TaskClass
        provider        = $Provider
        model           = $null
        reasoningEffort = $null
        source          = $source
    }
}
