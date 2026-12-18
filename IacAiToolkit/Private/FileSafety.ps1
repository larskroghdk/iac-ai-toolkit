function Resolve-IacProjectRoot {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [string]$Path
    )
    if ([string]::IsNullOrWhiteSpace($Path)) {
        throw 'A filesystem directory is required.'
    }
    $provider = $fileSystemDrive = $null
    $resolvedPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath(
        $Path, [ref]$provider, [ref]$fileSystemDrive
    )
    if ($provider.Name -ne 'FileSystem') {
        throw 'Expected a filesystem path.'
    }
    $root = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($resolvedPath))
    if ($root -eq [IO.Path]::GetPathRoot($root)) {
        throw 'A volume root cannot be a project.'
    }
    Assert-IacPath -Path $root -Directory
    return $root
}

function Assert-IacPath {
    param(
        [string]$Path,
        [switch]$Directory
    )
    $item = [IO.FileInfo]::new($Path)
    while ($item) {
        $attributes = $item.Attributes
        if ($attributes -ne -1) {
            if ($attributes.HasFlag([IO.FileAttributes]::ReparsePoint)) {
                throw "Linked path rejected: $Path"
            }
            if ($attributes.HasFlag([IO.FileAttributes]::Directory) -ne [bool]$Directory) {
                throw "Unexpected path type: $Path"
            }
        }
        $Directory = $true
        $item = [IO.Directory]::GetParent($item.FullName)
    }
}

function Resolve-IacFile {
    [OutputType([string])]
    param(
        [string]$Root,
        [string]$Name
    )
    if ($Name -cnotmatch ('^(AGENTS\.md|CLAUDE\.md|GEMINI\.md|\.github/copilot-instructions\.md|\.vscode/(settings|extensions)\.json|\.iac-ai-toolkit/(state|mcp-selected)\.json|\.(github|agents|claude)/skills/[a-z0-9]+(-[a-z0-9]+)*/SKILL\.md)\z')) {
        throw 'Unexpected toolkit file path.'
    }
    $path = [IO.Path]::Combine($Root, $Name.Replace('/', [IO.Path]::DirectorySeparatorChar))
    Assert-IacPath -Path $path
    return $path
}

function Get-IacHash {
    [OutputType([string])]
    param(
        [byte[]]$Bytes
    )
    if ($null -ne $Bytes) {
        return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes))
    }
}

function Read-IacFile {
    param(
        [string]$Path
    )
    if ([IO.File]::Exists($Path)) {
        return , ([IO.File]::ReadAllBytes($Path))
    }
}

function Get-IacVault {
    param(
        [string]$Root
    )
    $normalizedRoot = if ($IsWindows) {
        $Root.ToUpperInvariant()
    } else {
        $Root
    }
    $projectId = Get-IacHash -Bytes ([Text.Encoding]::UTF8.GetBytes($normalizedRoot))
    $backupRoot = [IO.Path]::GetFullPath($script:BackupRoot)
    $separator = [IO.Path]::DirectorySeparatorChar
    if (($backupRoot + $separator).StartsWith($Root + $separator, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Backup storage must be outside the project.'
    }
    $vault = [IO.Path]::Combine($backupRoot, $projectId)
    Assert-IacPath -Path $vault -Directory
    return $vault
}

function Initialize-IacVault {
    param(
        [string]$Vault
    )
    if ($IsWindows) {
        $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
        try {
            $currentUser = $identity.User
        } finally {
            $identity.Dispose()
        }
        $directorySecurity = [Security.AccessControl.DirectorySecurity]::new()
        $directorySecurity.SetAccessRuleProtection($true, $false)
        $directorySecurity.SetOwner($currentUser)
        $directorySecurity.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($currentUser, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow'))
        $vaultDirectory = [IO.Directory]::CreateDirectory($Vault)
        [IO.FileSystemAclExtensions]::SetAccessControl($vaultDirectory, $directorySecurity)
    } else {
        $ownerPermissions = [IO.UnixFileMode]'UserRead,UserWrite,UserExecute'
        $null = [IO.Directory]::CreateDirectory($Vault, $ownerPermissions)
        [IO.File]::SetUnixFileMode($Vault, $ownerPermissions)
    }
}
