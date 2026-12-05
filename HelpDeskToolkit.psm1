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

Export-ModuleMember -Function Get-EndpointHealth, Test-SupportConnectivity, Get-WindowsEventSummary,
    Get-SupportSoftwareInventory, Get-PrinterDiagnostics, Test-M365SupportConnectivity
