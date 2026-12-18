function Add-IacChange {
    param(
        $Changes,
        [string]$Name,
        [byte[]]$Before,
        [byte[]]$After
    )
    $originalHash = Get-IacHash -Bytes $Before
    $replacementHash = Get-IacHash -Bytes $After
    if ($originalHash -cne $replacementHash) {
        $Changes[$Name] = @{
            Before  = $Before
            After   = $After
            OldHash = $originalHash
            NewHash = $replacementHash
        }
    }
}

function Write-IacFile {
    param(
        [string]$Path,
        [byte[]]$Bytes
    )
    Assert-IacPath -Path $Path
    if ($null -eq $Bytes) {
        [IO.File]::Delete($Path)
        return
    }
    $temporaryPath = Write-IacStage -Path $Path -Bytes $Bytes
    try {
        [IO.File]::Move($temporaryPath, $Path, $true)
    } finally {
        [IO.File]::Delete($temporaryPath)
    }
}

function Write-IacStage {
    param(
        [string]$Path,
        [byte[]]$Bytes
    )
    $temporaryPath = "$Path.$([guid]::NewGuid().ToString('N')).tmp"
    $stream = [IO.File]::Open($temporaryPath, 'CreateNew', 'Write', 'None')
    try {
        try {
            if (!$IsWindows) {
                [IO.File]::SetUnixFileMode($temporaryPath, [IO.UnixFileMode]'UserRead,UserWrite')
            } elseif ([IO.File]::Exists($Path)) {
                $fileSecurity = [IO.FileSystemAclExtensions]::GetAccessControl([IO.FileInfo]::new($Path))
                [IO.FileSystemAclExtensions]::SetAccessControl([IO.FileInfo]::new($temporaryPath), $fileSecurity)
            }
            $stream.Write($Bytes)
            $stream.Flush($true)
        } finally {
            $stream.Dispose()
        }
    } catch {
        [IO.File]::Delete($temporaryPath)
        throw
    }
    return $temporaryPath
}

function Write-IacBackup {
    param(
        $Changes,
        [string]$Backup,
        [string]$ProjectId,
        [switch]$TrustedState
    )
    $manifestEntries = foreach ($name in $Changes.Keys) {
        $change = $Changes[$name]
        if ($null -ne $change.Before) {
            [IO.File]::WriteAllBytes("$Backup/$($change.OldHash).bin", $change.Before)
        }
        @{
            path   = $name
            before = $change.OldHash
            after  = $change.NewHash
        }
    }
    $manifest = @{
        schemaVersion = 2
        project       = $ProjectId
        trustedState  = [bool]$TrustedState
        createdAt     = [datetime]::UtcNow.ToString('o')
        files         = @($manifestEntries)
    }
    $manifestBytes = [Text.Encoding]::UTF8.GetBytes(($manifest | ConvertTo-Json -Depth 6))
    Write-IacFile -Path "$Backup/pending.json" -Bytes $manifestBytes
}

function Initialize-IacStage {
    param(
        [string]$Root,
        $Changes,
        $StagedFiles,
        $CreatedDirectories
    )
    foreach ($name in $Changes.Keys) {
        $path = Resolve-IacFile -Root $Root -Name $name
        $change = $Changes[$name]
        if ((Get-IacHash -Bytes (Read-IacFile -Path $path)) -cne $change.OldHash) {
            throw "File changed during planning: $name"
        }
        $parent = [IO.Directory]::GetParent($path)
        $missingDirectories = [Collections.Generic.Stack[string]]::new()
        while ($parent -and !$parent.Exists) {
            $missingDirectories.Push($parent.FullName)
            $parent = $parent.Parent
        }
        foreach ($directory in $missingDirectories) {
            $null = [IO.Directory]::CreateDirectory($directory)
            $CreatedDirectories.Push($directory)
        }
        if ($null -ne $change.After) {
            $StagedFiles[$name] = Write-IacStage -Path $path -Bytes $change.After
        }
    }
}

function Complete-IacStage {
    param(
        [string]$Root,
        $Changes,
        $StagedFiles,
        $CommittedFiles
    )
    foreach ($name in $Changes.Keys) {
        $path = Resolve-IacFile -Root $Root -Name $name
        if ((Get-IacHash -Bytes (Read-IacFile -Path $path)) -cne $Changes[$name].OldHash) {
            throw "File changed before commit: $name"
        }
        if ($StagedFiles.ContainsKey($name)) {
            Assert-IacPath -Path $StagedFiles[$name]
            if ((Get-IacHash -Bytes (Read-IacFile -Path $StagedFiles[$name])) -cne $Changes[$name].NewHash) {
                throw 'Staged content changed before commit.'
            }
            [IO.File]::Move($StagedFiles[$name], $path, $null -ne $Changes[$name].OldHash)
            $StagedFiles.Remove($name)
        } else {
            [IO.File]::Delete($path)
        }
        $CommittedFiles.Push($name)
    }
}

function Invoke-IacTransaction {
    param(
        [string]$Root,
        $Changes,
        [byte[]]$OriginalState,
        [string]$RecoveryId,
        [switch]$UntrustedRestore
    )
    if (!$Changes.Count -and !$RecoveryId) {
        return
    }
    $vault = Get-IacVault -Root $Root
    Initialize-IacVault -Vault $vault
    $lockPath = [IO.Path]::Combine($vault, 'operation.lock')
    Assert-IacPath -Path $lockPath
    $projectLock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
    try {
        $statePath = Resolve-IacFile -Root $Root -Name $script:StateName
        if ((Get-IacHash -Bytes (Read-IacFile -Path $statePath)) -cne (Get-IacHash -Bytes $OriginalState)) {
            throw 'State changed during planning. Retry the operation.'
        }
        foreach ($backupDirectory in [IO.Directory]::EnumerateDirectories($vault)) {
            Assert-IacPath -Path $backupDirectory -Directory
            if ([IO.File]::Exists("$backupDirectory/pending.json") -and
                [IO.Path]::GetFileName($backupDirectory) -ne $RecoveryId) {
                throw "Interrupted transaction. Restore backup $([IO.Path]::GetFileName($backupDirectory)) explicitly."
            }
        }
        if (!$Changes.Count) {
            [IO.File]::Move("$vault/$RecoveryId/pending.json", "$vault/$RecoveryId/recovered.json")
            return
        }
        $receiptPath = "$vault/state.sha256"
        Assert-IacPath -Path $receiptPath
        $previousReceipt = Read-IacFile -Path $receiptPath
        $trustedState = $previousReceipt -and
        [Text.Encoding]::ASCII.GetString($previousReceipt) -ceq (Get-IacHash -Bytes $OriginalState)
        $transactionId = [guid]::NewGuid().ToString('N')
        $backup = [IO.Path]::Combine($vault, $transactionId)
        $null = [IO.Directory]::CreateDirectory($backup)
        $projectId = [IO.Path]::GetFileName($vault)
        Write-IacBackup -Changes $Changes -Backup $backup -ProjectId $projectId -TrustedState:$trustedState
        $stagedFiles = @{}
        $receiptChanged = $false
        $committedFiles = [Collections.Generic.Stack[string]]::new()
        $createdDirectories = [Collections.Generic.Stack[string]]::new()
        try {
            $stageParameters = @{
                Root        = $Root
                Changes     = $Changes
                StagedFiles = $stagedFiles
            }
            Initialize-IacStage @stageParameters -CreatedDirectories $createdDirectories
            Complete-IacStage @stageParameters -CommittedFiles $committedFiles
            if ($Changes.Contains($script:StateName)) {
                $committedStateHash = $Changes[$script:StateName].NewHash
                $receiptBytes = if ($committedStateHash -and !$UntrustedRestore) {
                    [Text.Encoding]::ASCII.GetBytes($committedStateHash)
                }
                Write-IacFile -Path $receiptPath -Bytes $receiptBytes
                $receiptChanged = $true
            }
            [IO.File]::Move("$backup/pending.json", "$backup/manifest.json")
        } catch {
            $failure = $_
            foreach ($temporaryPath in $stagedFiles.Values) {
                [IO.File]::Delete($temporaryPath)
            }
            if ($receiptChanged) {
                Write-IacFile -Path $receiptPath -Bytes $previousReceipt
            }
            foreach ($name in $committedFiles) {
                $path = Resolve-IacFile -Root $Root -Name $name
                if ((Get-IacHash -Bytes (Read-IacFile -Path $path)) -cne $Changes[$name].NewHash) {
                    throw "Rollback conflict. Recovery backup: $transactionId"
                }
                Write-IacFile -Path $path -Bytes $Changes[$name].Before
            }
            foreach ($directory in $createdDirectories) {
                if (![IO.Directory]::GetFileSystemEntries($directory).Length) {
                    [IO.Directory]::Delete($directory)
                }
            }
            [IO.File]::Move("$backup/pending.json", "$backup/rolled-back.json")
            throw $failure
        }
        if ($RecoveryId) {
            [IO.File]::Move("$vault/$RecoveryId/pending.json", "$vault/$RecoveryId/recovered.json")
        }
        return $transactionId
    } finally {
        $projectLock.Dispose()
    }
}

function Read-IacRestore {
    param(
        [string]$Root,
        [string]$BackupId
    )
    $vault = Get-IacVault -Root $Root
    $isLegacy = $false
    if (!$BackupId) {
        if (![IO.Directory]::Exists($vault)) {
            throw 'No toolkit backups found.'
        }
        $latestBackup = Get-ChildItem -LiteralPath $vault -Directory -Force | Where-Object {
            $_.Name -cmatch '^[a-f0-9]{32}\z' -and !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
            [IO.File]::Exists("$($_.FullName)/manifest.json")
        } | Sort-Object -Property LastWriteTimeUtc, Name -Descending | Select-Object -First 1
        if (!$latestBackup) {
            throw 'No completed backup found.'
        }
        $BackupId = $latestBackup.Name
    }
    $directory = "$vault/$BackupId"
    if (![IO.Directory]::Exists($directory)) {
        $directory = "$Root/.iac-ai-toolkit/backups/$BackupId"
        $isLegacy = $true
    }
    Assert-IacPath -Path $directory -Directory
    $isRecovery = !$isLegacy -and [IO.File]::Exists("$directory/pending.json")
    $manifestName = if ($isRecovery) {
        'pending.json'
    } else {
        'manifest.json'
    }
    Assert-IacPath -Path "$directory/$manifestName"
    try {
        $manifest = [IO.File]::ReadAllText("$directory/$manifestName") | ConvertFrom-Json -AsHashtable -DateKind String
    } catch {
        throw 'Missing or invalid backup manifest.'
    }
    if ($manifest.files -isnot [array] -or !$manifest.files.Count) {
        throw 'Empty backup inventory.'
    }
    if ($isLegacy) {
        if ($manifest.schemaVersion -ne 1) {
            throw 'Invalid legacy backup.'
        }
        Write-Warning 'Legacy backups lack integrity hashes. Restore only trusted originals. Review state afterward.'
    } elseif ($manifest.schemaVersion -ne 2 -or $manifest.project -cne [IO.Path]::GetFileName($vault)) {
        throw 'Invalid backup association.'
    }
    $allowedFiles = @($manifestName)
    $changes = [ordered]@{}
    $seenPaths = @{}
    foreach ($entry in $manifest.files) {
        $name = if ($isLegacy) {
            $entry
        } else {
            $entry.path
        }
        if ($name -isnot [string] -or $seenPaths.ContainsKey($name)) {
            throw 'Invalid backup entry.'
        }
        $seenPaths[$name] = $true
        $path = Resolve-IacFile -Root $Root -Name $name
        $currentBytes = Read-IacFile -Path $path
        $originalBytes = $null
        if ($isLegacy) {
            if ($name -eq $script:StateName) {
                throw 'Unexpected legacy state.'
            }
            $originalBytes = [IO.File]::ReadAllBytes((Resolve-IacFile -Root $directory -Name $name))
            $allowedFiles += $name
        } else {
            foreach ($key in 'before', 'after') {
                $digest = $entry[$key]
                if (!$entry.Contains($key) -or
                    ($null -ne $digest -and ($digest -isnot [string] -or $digest -cnotmatch '^[A-F0-9]{64}\z'))) {
                    throw 'Invalid recovery hash.'
                }
            }
            if ($entry.before) {
                $backupFile = "$($entry.before).bin"
                Assert-IacPath -Path "$directory/$backupFile"
                $originalBytes = [IO.File]::ReadAllBytes("$directory/$backupFile")
                if ((Get-IacHash -Bytes $originalBytes) -cne $entry.before) {
                    throw 'Backup integrity check failed.'
                }
                $allowedFiles += $backupFile
            }
            $currentHash = Get-IacHash -Bytes $currentBytes
            if ($currentHash -cne $entry.after -and $currentHash -cne $entry.before) {
                throw "Restore conflict: $name"
            }
        }
        Add-IacChange -Changes $changes -Name $name -Before $currentBytes -After $originalBytes
    }
    foreach ($item in Get-ChildItem -LiteralPath $directory -Recurse -Force) {
        $relativePath = [IO.Path]::GetRelativePath($directory, $item.FullName).Replace('\', '/')
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            (!$item.PSIsContainer -and $relativePath -cnotin $allowedFiles)) {
            throw 'Unexpected backup content.'
        }
    }
    return @{
        Changes          = $changes
        RecoveryId       = if ($isRecovery) {
            $BackupId
        }
        UntrustedRestore = $manifest.trustedState -isnot [bool] -or !$manifest.trustedState
    }
}
