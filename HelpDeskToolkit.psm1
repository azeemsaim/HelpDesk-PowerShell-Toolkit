#Requires -Version 7.4

Set-StrictMode -Version Latest

function Assert-Windows {
    if (-not $IsWindows) { throw 'This diagnostic requires Windows and PowerShell 7.' }
}

function Read-EndpointCim {
    Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
}

function Read-FixedDisks {
    Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3 AND Size>0' -ErrorAction Stop
}

function Get-EndpointHealth {
    [CmdletBinding()]
    param([ValidateRange(1, 99)][int]$LowDiskPercent = 15)

    Assert-Windows
    $os = Read-EndpointCim
    $uptime = [Math]::Max(0, ([datetime]::UtcNow - $os.LastBootUpTime.ToUniversalTime()).TotalHours)
    $drives = @(Read-FixedDisks | Where-Object { $_.Size -gt 0 } | ForEach-Object {
        $freePercent = 100.0 * $_.FreeSpace / $_.Size
        [pscustomobject]@{
            Drive = $_.DeviceID
            FreePercent = [Math]::Round($freePercent, 1)
            LowSpace = $freePercent -lt $LowDiskPercent
            CapacityGiB = [Math]::Round($_.Size / 1GB, 2)
            FreeGiB = [Math]::Round($_.FreeSpace / 1GB, 2)
        }
    })
    [pscustomobject]@{
        OS = $os.Caption
        Build = $os.BuildNumber
        UptimeHours = [Math]::Round($uptime, 1)
        FreeMemoryMiB = [Math]::Round($os.FreePhysicalMemory / 1KB)
        TotalMemoryMiB = [Math]::Round($os.TotalVisibleMemorySize / 1KB)
        FixedDrives = $drives
    }
}

function Resolve-SupportAddress {
    param([string]$Target, [int]$TimeoutMs)

    $task = [System.Net.Dns]::GetHostAddressesAsync($Target)
    if (-not $task.Wait($TimeoutMs)) { return }
    $task.GetAwaiter().GetResult()
}

function Invoke-SupportTcpAttempt {
    param([System.Net.IPAddress]$Address, [int]$Port, [int]$TimeoutMs)

    $client = $null
    try {
        $client = [System.Net.Sockets.TcpClient]::new($Address.AddressFamily)
        $task = $client.ConnectAsync($Address, $Port)
        if (-not $task.Wait($TimeoutMs)) { return 'TimedOut' }
        'Connected'
    } catch {
        $cause = $_.Exception.GetBaseException()
        if ($cause -is [System.Net.Sockets.SocketException]) {
            return $cause.SocketErrorCode.ToString()
        }
        'ProbeFailed'
    } finally {
        if ($null -ne $client) { $client.Dispose() }
    }
}

function Test-SupportTcp {
    param([System.Net.IPAddress[]]$Address, [int]$Port, [int]$TimeoutMs)

    $unique = @($Address | ForEach-Object {
        if ($_.IsIPv4MappedToIPv6) { $_.MapToIPv4() } else { $_ }
    } | Select-Object -Unique)
    $first = $unique[0]
    $alternate = $unique | Where-Object AddressFamily -ne $first.AddressFamily | Select-Object -First 1
    if ($null -ne $alternate) {
        $unique = @($first, $alternate) + @($unique | Select-Object -Skip 1 | Where-Object {
            -not $_.Equals($alternate)
        })
    }

    $limit = 8
    $failures = @()
    foreach ($ip in ($unique | Select-Object -First $limit)) {
        $outcome = Invoke-SupportTcpAttempt -Address $ip -Port $Port -TimeoutMs $TimeoutMs
        if ($outcome -eq 'Connected') {
            return [pscustomobject]@{ Status = 'Connected'; Reason = $null; Attempts = $failures.Count + 1 }
        }
        $failures += $outcome
    }
    $reasons = @($failures | Select-Object -Unique)
    if ($unique.Count -gt $limit) { $reasons += 'AddressLimitReached' }
    $status = if ($failures -contains 'TimedOut') { 'TimedOut' } else { 'Failed' }
    [pscustomobject]@{ Status = $status; Reason = $reasons -join ', '; Attempts = $failures.Count }
}

function Test-SupportConnectivity {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateLength(1, 254)][ValidatePattern('\A[A-Za-z0-9.:-]+\z')][string]$Target,
        [ValidateRange(1, 65535)][int]$Port = 443,
        [ValidateRange(100, 10000)][int]$TimeoutMs = 2500,
        [switch]$IncludeAddresses
    )

    $decimal = '(?:0|[1-9][0-9]{0,2})'
    $dotted = "\A$decimal(?:\.$decimal){3}\z"
    $literal = $null
    $dns = 'Literal'
    if ($Target.Contains(':')) {
        if (($Target.Contains('.') -and ($Target.Split(':')[-1] -notmatch $dotted)) -or
            -not [System.Net.IPAddress]::TryParse($Target, [ref]$literal) -or
            $literal.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
            throw 'Use an unscoped IPv6 address with no brackets or port.'
        }
    } elseif ($Target -match '\A(?:[0-9]+|0x[0-9a-f]+)(?:\.(?:[0-9]+|0x[0-9a-f]+))*\.?\z') {
        if ($Target -notmatch $dotted -or -not [System.Net.IPAddress]::TryParse($Target, [ref]$literal)) {
            throw 'Use a four-part decimal IPv4 address without leading zeros.'
        }
    }

    $addresses = @()
    if ($null -ne $literal) {
        $addresses = @($literal)
    } else {
        $label = '[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?'
        if ($Target.TrimEnd('.').Length -gt 253 -or $Target -notmatch "\A$label(?:\.$label)*\.?\z") {
            throw 'Target must be a single IP address or DNS hostname.'
        }
        try {
            $addresses = @(Resolve-SupportAddress $Target $TimeoutMs)
            $dns = if ($addresses.Count) { 'Resolved' } else { 'NoResultWithinTimeout' }
        } catch {
            $dns = 'Failed'
        }
    }

    $tcp = if ($addresses.Count) {
        Test-SupportTcp $addresses $Port $TimeoutMs
    } else {
        [pscustomobject]@{ Status = 'NotAttempted'; Reason = $null; Attempts = 0 }
    }
    $report = [ordered]@{
        Target = $Target
        Port = $Port
        DNS = $dns
        TCP = $tcp.Status
        TCPReason = $tcp.Reason
        TCPAttempts = $tcp.Attempts
    }
    if ($IncludeAddresses) {
        $report.Addresses = @($addresses | ForEach-Object { $_.ToString() } | Select-Object -Unique)
    }
    [pscustomobject]$report
}

function Read-WindowsEvents {
    param([hashtable]$Filter, [int]$Limit)

    try {
        Get-WinEvent -FilterHashtable $Filter -MaxEvents $Limit -ErrorAction Stop
    } catch {
        if (($_.FullyQualifiedErrorId -split ',', 2)[0] -ne 'NoMatchingEventsFound') { throw }
    }
}

function Get-WindowsEventSummary {
    [CmdletBinding()]
    param(
        [ValidateSet('System', 'Application')][string]$Log = 'System',
        [ValidateRange(1, 168)][int]$Hours = 24,
        [ValidateRange(1, 1000)][int]$Limit = 200
    )

    Assert-Windows
    $filter = @{ LogName = $Log; StartTime = (Get-Date).AddHours(-$Hours); Level = @(1, 2, 3) }
    $events = @(Read-WindowsEvents $filter $Limit)
    $groups = $events | Group-Object -Property ProviderName, Id, Level | ForEach-Object {
        $first = $_.Group[0]
        $times = @($_.Group | Where-Object TimeCreated | ForEach-Object { $_.TimeCreated.ToUniversalTime() } | Sort-Object)
        [pscustomobject]@{
            Provider = $first.ProviderName
            EventId = $first.Id
            Level = $first.Level
            Count = $_.Count
            FirstSeenUtc = if ($times.Count) { $times[0] }
            LastSeenUtc = if ($times.Count) { $times[-1] }
        }
    } | Sort-Object Level, @{ Expression = 'Count'; Descending = $true }, Provider, EventId
    [pscustomobject]@{
        Log = $Log
        SampleCount = $events.Count
        LimitReached = $events.Count -eq $Limit
        Groups = @($groups)
        LookbackHours = $Hours
        SampleLimit = $Limit
    }
}

function Read-UninstallRegistry {
    $paths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($path in $paths) {
        $parent = $path.Substring(0, $path.Length - 2)
        if (Test-Path -LiteralPath $parent -ErrorAction Stop) {
            Get-ItemProperty -Path $path -ErrorAction Stop
        }
    }
}

function Get-SupportSoftwareInventory {
    [CmdletBinding()]
    param()

    Assert-Windows
    Read-UninstallRegistry |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName } |
        Select-Object DisplayName, DisplayVersion, Publisher |
        Sort-Object DisplayName, DisplayVersion, Publisher -Unique
}

function Read-PrintQueues {
    Get-Printer -ErrorAction Stop
}

function Read-QueueJobs {
    param($Queue)

    Get-PrintJob -PrinterObject $Queue -ErrorAction Stop
}

function Read-SpoolerStatus {
    (Get-Service -Name Spooler -ErrorAction Stop).Status.ToString()
}

function Get-PrinterDiagnostics {
    [CmdletBinding()]
    param()

    Assert-Windows
    $spooler = Read-SpoolerStatus
    $queues = @()
    if ($spooler -eq 'Running') {
        $queues = @(Read-PrintQueues | ForEach-Object {
            $jobCount = $null
            $jobStatus = 'Unavailable'
            try {
                $jobCount = @(Read-QueueJobs $_).Count
                $jobStatus = 'Read'
            } catch {
                Write-Verbose 'Unable to read job count for a queue.'
            }
            [pscustomobject]@{ Queue = $_.Name; Status = [string]$_.PrinterStatus; JobCount = $jobCount; JobCountStatus = $jobStatus }
        })
    }
    [pscustomobject]@{ Spooler = $spooler; Queues = $queues }
}

function Test-M365SupportConnectivity {
    [CmdletBinding()]
    param([ValidateSet('SignIn', 'OutlookWeb')][string]$Scenario = 'SignIn')

    $targets = @{
        SignIn = @('login.microsoftonline.com')
        OutlookWeb = @('login.microsoftonline.com', 'outlook.office.com')
    }
    foreach ($target in $targets[$Scenario]) {
        Test-SupportConnectivity -Target $target -Port 443
    }
}

function ConvertFrom-DsregcmdStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory, ValueFromPipeline)][AllowEmptyString()][string[]]$InputObject)

    begin { $lines = [System.Collections.Generic.List[string]]::new() }
    process { foreach ($chunk in $InputObject) { $lines.AddRange([string[]]($chunk -split '\r?\n')) } }
    end {
        # Only state fields are kept. Device, tenant and certificate identifiers are
        # deliberately never read so the report is safe to paste into a ticket.
        $wanted = 'AzureAdJoined', 'EnterpriseJoined', 'DomainJoined', 'WorkplaceJoined',
            'DeviceAuthStatus', 'AzureAdPrt', 'NgcSet', 'MdmUrl'
        $fields = @{}
        foreach ($line in $lines) {
            if ($line -match '^\s*([A-Za-z][A-Za-z0-9]*)\s+:\s?(.*)$' -and $Matches[1] -in $wanted -and
                -not $fields.ContainsKey($Matches[1])) {
                $fields[$Matches[1]] = $Matches[2].Trim()
            }
        }
        if (-not $fields.ContainsKey('AzureAdJoined') -or -not $fields.ContainsKey('DomainJoined')) {
            throw 'Input does not look like dsregcmd /status output (Device State fields missing).'
        }
        function Get-Flag([string]$Name) {
            if (-not $fields.ContainsKey($Name)) { return $null }
            switch ($fields[$Name]) { 'YES' { $true } 'NO' { $false } default { $null } }
        }
        $entra = Get-Flag 'AzureAdJoined'
        $domain = Get-Flag 'DomainJoined'
        $enterprise = Get-Flag 'EnterpriseJoined'
        $workplace = Get-Flag 'WorkplaceJoined'
        $prt = Get-Flag 'AzureAdPrt'
        $prtPresent = $fields.ContainsKey('AzureAdPrt')
        $mdm = if ($fields.ContainsKey('MdmUrl')) { [bool]$fields['MdmUrl'] } else { $null }
        # Only known status words are copied; anything else becomes 'Unrecognised' so free text
        # from the tool can never flow into the report.
        $auth = if (-not $fields.ContainsKey('DeviceAuthStatus')) { $null }
            elseif ($fields['DeviceAuthStatus'] -match '^SUCCESS\b') { 'SUCCESS' }
            elseif ($fields['DeviceAuthStatus'] -eq 'FAILED. ERROR' -or $fields['DeviceAuthStatus'] -match '^ERROR\b') { 'ERROR' }
            elseif ($fields['DeviceAuthStatus'] -match '^FAILED\b') { 'FAILED' }
            else { 'Unrecognised' }

        $unknownFlags = @('AzureAdJoined', 'DomainJoined', 'EnterpriseJoined', 'WorkplaceJoined' | Where-Object {
            $fields.ContainsKey($_) -and $fields[$_] -notin 'YES', 'NO'
        })
        $joinType = if ($unknownFlags.Count) { 'Unknown' }
            elseif ($enterprise -and $entra) { 'Unsupported' }
            elseif ($enterprise) { 'OnPremisesDrsJoined' }
            elseif ($entra -and $domain) { 'HybridEntraJoined' }
            elseif ($entra) { 'EntraJoined' }
            elseif ($domain) { 'DomainJoinedOnly' }
            elseif ($workplace) { 'WorkplaceRegistered' }
            else { 'NotJoined' }

        $findings = [System.Collections.Generic.List[string]]::new()
        switch ($joinType) {
            'Unknown' { $findings.Add("Unrecognised value for $($unknownFlags -join ', '). The output may be localised or from an unsupported Windows build; read the raw output instead of relying on this summary.") }
            'Unsupported' { $findings.Add('EnterpriseJoined and AzureAdJoined are both YES, which this tool does not interpret. Escalate with the raw output.') }
            'OnPremisesDrsJoined' { $findings.Add('EnterpriseJoined is YES: the device is registered with an on-premises Device Registration Service (AD FS), not Entra ID. The Entra SSO and Intune checks here do not apply; escalate to the identity team.') }
            'NotJoined' { $findings.Add('Device is not joined or registered. Confirm the expected provisioning path (Autopilot, manual Entra join or domain join) before troubleshooting sign-in.') }
            'DomainJoinedOnly' { $findings.Add('Domain joined but not Entra joined. If hybrid join is expected, check device sync scope, the service connection point and the Automatic-Device-Join scheduled task.') }
        }
        if ($auth -eq 'FAILED') {
            $findings.Add('Device authentication failed. The device object may be disabled or deleted in Entra ID; escalate to the identity team rather than re-joining.')
        } elseif ($auth -eq 'ERROR') {
            $findings.Add('The device authentication check could not be completed (ERROR). This says nothing about the device object; re-run dsregcmd /status when the device can reach Entra ID, and escalate with the raw output if it persists.')
        } elseif ($auth -eq 'Unrecognised') {
            $findings.Add('DeviceAuthStatus has an unrecognised value; review the raw output.')
        }
        if ($joinType -in 'EntraJoined', 'HybridEntraJoined') {
            if ($prt -eq $false) {
                $findings.Add('No Primary Refresh Token for this user session. Expect SSO prompts and device-based Conditional Access failures. Confirm a work account sign-in and reachability of login.microsoftonline.com.')
            } elseif (-not $prtPresent) {
                $findings.Add('SSO State was not present. Run dsregcmd /status in the affected user''s session, not as SYSTEM or another admin.')
            }
            if ($mdm -eq $false) {
                $findings.Add('MdmUrl is empty, so automatic MDM enrolment does not appear to be configured for this user. MdmUrl does not prove enrolment either way; confirm in Settings > Accounts > Access work or school, or on the Intune device record.')
            }
        }

        [pscustomobject]@{
            JoinType = $joinType
            EntraJoined = $entra
            DomainJoined = $domain
            EnterpriseJoined = $enterprise
            WorkplaceRegistered = $workplace
            DeviceAuthStatus = $auth
            PrimaryRefreshToken = $prt
            WindowsHelloProvisioned = Get-Flag 'NgcSet'
            MdmUrlPresent = $mdm
            Findings = @($findings)
        }
    }
}

function Read-DsregcmdStatus {
    $output = & dsregcmd.exe /status 2>&1
    if ($LASTEXITCODE -ne 0) { throw "dsregcmd exited with code $LASTEXITCODE." }
    $output -join "`n"
}

function Get-DeviceJoinDiagnostics {
    [CmdletBinding()]
    param()

    Assert-Windows
    Read-DsregcmdStatus | ConvertFrom-DsregcmdStatus
}

function Read-BitLockerVolumes {
    Get-BitLockerVolume -ErrorAction Stop
}

function Get-BitLockerSummary {
    [CmdletBinding()]
    param()

    Assert-Windows
    @(Read-BitLockerVolumes) | ForEach-Object {
        # Only protector types are reported. Recovery passwords and key IDs are never read into the output.
        # KeyProtector can be null (for example on a volume that is not encrypted), so filter nulls first.
        $types = @(@($_.KeyProtector) | Where-Object { $null -ne $_ } |
            ForEach-Object { [string]$_.KeyProtectorType } | Sort-Object -Unique)
        $isOs = [string]$_.VolumeType -eq 'OperatingSystem'
        $protection = [string]$_.ProtectionStatus
        $volumeStatus = [string]$_.VolumeStatus
        $findings = [System.Collections.Generic.List[string]]::new()
        # Encryption state (VolumeStatus) and protection state (ProtectionStatus) are separate:
        # a fully encrypted volume with protection Off has its key stored in the clear. Suspension is
        # the common cause, but this data alone cannot establish it.
        switch -Regex ($volumeStatus) {
            '^FullyEncrypted$' {
                if ($protection -eq 'Off') {
                    $findings.Add('Fully encrypted but protection is Off: the key is available in the clear, so the data is not protected at rest. Protection may be suspended (common during firmware or BIOS updates); confirm the cause and change window, then restore protection through the approved process.')
                } elseif ($protection -eq 'Unknown') {
                    $findings.Add('Protection status is Unknown, which usually means the volume is locked. Unlock it before drawing conclusions.')
                }
            }
            '^EncryptionInProgress$' { $findings.Add('Encryption is in progress; protection may not be On until it completes. Keep the device powered and re-check.') }
            '^DecryptionInProgress$' { $findings.Add('Decryption is in progress. Confirm this was an approved change; managed devices are not normally decrypted.') }
            '^FullyDecrypted$' { if ($isOs) { $findings.Add('Operating system volume is not encrypted. Check the device compliance policy and encryption deployment status.') } }
            '^(Encryption|Decryption)Paused$' { $findings.Add("$volumeStatus. Encryption state is changing but paused; find out why before escalating.") }
        }
        if ($isOs -and $volumeStatus -eq 'FullyEncrypted' -and $protection -eq 'On') {
            if ($types -notcontains 'RecoveryPassword') {
                $findings.Add('No recovery password protector. Recovery key escrow cannot be confirmed; check the escrow record before the user needs it.')
            }
            if (-not ($types -match '^Tpm')) {
                $findings.Add('No TPM-based protector on the OS volume; unexpected for a managed laptop. Check the TPM state and policy.')
            }
        }
        [pscustomobject]@{
            MountPoint = $_.MountPoint
            VolumeType = [string]$_.VolumeType
            ProtectionStatus = $protection
            VolumeStatus = $volumeStatus
            EncryptionPercentage = $_.EncryptionPercentage
            KeyProtectorTypes = $types
            Findings = @($findings)
        }
    }
}

function Test-SupportRegistryKey {
    param([string]$Path)
    Test-Path -LiteralPath $Path
}

function Read-SupportRegistryValue {
    param([string]$Path, [string]$Name)
    $item = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue
    if ($null -ne $item) { $item.$Name }
}

function Get-PendingRebootStatus {
    [CmdletBinding()]
    param()

    Assert-Windows
    $signals = [ordered]@{
        ComponentServicing = Test-SupportRegistryKey 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
        WindowsUpdate = Test-SupportRegistryKey 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
        PendingFileRename = [bool]@(@(Read-SupportRegistryValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'PendingFileRenameOperations') | Where-Object { $_ }).Count
    }
    [pscustomobject]@{
        RebootPending = [bool]($signals.Values -contains $true)
        Signals = @($signals.Keys | Where-Object { $signals[$_] })
    }
}

Export-ModuleMember -Function Get-EndpointHealth, Test-SupportConnectivity, Get-WindowsEventSummary,
    Get-SupportSoftwareInventory, Get-PrinterDiagnostics, Test-M365SupportConnectivity,
    ConvertFrom-DsregcmdStatus, Get-DeviceJoinDiagnostics, Get-BitLockerSummary, Get-PendingRebootStatus
