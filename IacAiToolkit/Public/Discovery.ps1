function Get-IacDetectedStack {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ProjectRoot
    )
    $root = Resolve-IacProjectRoot -Path $ProjectRoot
    if (![IO.Directory]::Exists($root)) {
        throw 'Project directory does not exist.'
    }
    $patterns = [ordered]@{
        PowerShell    = '\.ps(m1|d1|1)$'
        Terraform     = '(\.tf(\.json)?|^\.terraform\.lock\.hcl)$'
        Packer        = '\.pkr\.(hcl|json)$'
        Azure         = '(\.bicep(param)?|^azure\.yaml)$'
        Ansible       = '^(ansible\.cfg|playbook.*\.ya?ml)$'
        GitHubActions = '^\.github/workflows/[^/]+\.ya?ml$'
        RESTAPI       = '^(openapi|swagger).*\.(json|ya?ml)$'
        Linux         = '(^Dockerfile|^docker-compose\.ya?ml|\.sh)$'
    }
    $evidenceByStack = @{}
    $pendingDirectories = [Collections.Generic.Stack[string]]::new()
    $pendingDirectories.Push($root)
    $incompleteScan = $false
    while ($pendingDirectories.Count) {
        $directory = $pendingDirectories.Pop()
        try {
            $items = [IO.DirectoryInfo]::new($directory).GetFileSystemInfos()
        } catch [UnauthorizedAccessException], [IO.IOException] {
            $incompleteScan = $true
            Write-Warning "Could not enumerate $directory"
            continue
        }
        foreach ($item in $items) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                continue
            }
            $relativePath = [IO.Path]::GetRelativePath($root, $item.FullName).Replace('\', '/')
            if ($item -is [IO.DirectoryInfo]) {
                if ($item.Name -in '.git', '.iac-ai-toolkit', '.terraform', 'node_modules',
                    '.venv', 'bin', 'obj', 'artifacts', 'dist') {
                    continue
                }
                $pendingDirectories.Push($item.FullName)
                if ($item.Name -ne 'roles') {
                    continue
                }
                $matchesForItem = @('Ansible')
            } else {
                $matchesForItem = foreach ($stackName in $patterns.Keys) {
                    $candidate = if ($stackName -eq 'GitHubActions') {
                        $relativePath
                    } else {
                        $item.Name
                    }
                    if ($candidate -match $patterns[$stackName]) {
                        $stackName
                    }
                }
            }
            foreach ($stackName in $matchesForItem) {
                if (!$evidenceByStack[$stackName] -or
                    [string]::CompareOrdinal($relativePath, $evidenceByStack[$stackName]) -lt 0) {
                    $evidenceByStack[$stackName] = $relativePath
                }
            }
        }
    }
    $stack = @($patterns.Keys | Where-Object { $evidenceByStack.ContainsKey($_) })
    [pscustomobject]@{
        Stack      = $stack
        Evidence   = @($stack | ForEach-Object { "$($_): $($evidenceByStack[$_])" })
        Confidence = if ($incompleteScan) {
            'Partial'
        } elseif ($stack.Count) {
            'Evidence-based'
        } else {
            'None'
        }
    }
}
