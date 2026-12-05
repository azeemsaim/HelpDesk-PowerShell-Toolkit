BeforeAll {
    Import-Module "$PSScriptRoot/../HelpDeskToolkit.psd1" -Force
}

Describe 'Endpoint health' {
    It 'flags disks below the threshold and converts memory to MiB' {
        Mock Assert-Windows -ModuleName HelpDeskToolkit
        Mock Read-EndpointCim -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ Caption = 'Fictional Windows'; BuildNumber = '12345'; LastBootUpTime = (Get-Date).AddHours(-2); FreePhysicalMemory = 2048; TotalVisibleMemorySize = 8192 }
        }
        Mock Read-FixedDisks -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ DeviceID = 'C:'; FreeSpace = 14GB; Size = 100GB }
            [pscustomobject]@{ DeviceID = 'D:'; FreeSpace = 15GB; Size = 100GB }
        }
        $result = Get-EndpointHealth
        $result.FreeMemoryMiB | Should -Be 2
        $result.TotalMemoryMiB | Should -Be 8
        $result.FixedDrives[0].CapacityGiB | Should -Be 100
        $result.FixedDrives[0].FreeGiB | Should -Be 14
        $result.FixedDrives[0].LowSpace | Should -BeTrue
        $result.FixedDrives[1].LowSpace | Should -BeFalse
        $result.UptimeHours | Should -Be 2
    }
    It 'skips a zero-size provider result without dividing by zero' {
        Mock Assert-Windows -ModuleName HelpDeskToolkit
        Mock Read-EndpointCim -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ Caption = 'Fictional Windows'; BuildNumber = '12345'; LastBootUpTime = Get-Date; FreePhysicalMemory = 2048; TotalVisibleMemorySize = 8192 }
        }
        Mock Read-FixedDisks -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ DeviceID = 'C:'; FreeSpace = 0; Size = 0 }
        }
        (Get-EndpointHealth).FixedDrives.Count | Should -Be 0
    }
}

Describe 'Connectivity' {
    It 'connects to a real loopback TCP listener' {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try {
            $result = Test-SupportConnectivity -Target 127.0.0.1 -Port $listener.LocalEndpoint.Port
            $result.DNS | Should -Be 'Literal'
            $result.TCP | Should -Be 'Connected'
        } finally {
            $listener.Stop()
        }
    }

    It 'resolves localhost and connects to a listening port on the same machine' {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try {
            $result = Test-SupportConnectivity -Target localhost -Port $listener.LocalEndpoint.Port -IncludeAddresses
            $result.DNS | Should -Be 'Resolved'
            $result.TCP | Should -Be 'Connected'
            $result.Addresses | Should -Contain '127.0.0.1'
        } finally {
            $listener.Stop()
        }
    }

    It 'keeps resolved addresses out of the default report and deduplicates optional output' {
        Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit { ([ipaddress]'192.0.2.1'), ([ipaddress]'192.0.2.1') }
        Mock Test-SupportTcp -ModuleName HelpDeskToolkit { [pscustomobject]@{ Status = 'TimedOut'; Reason = 'TimedOut'; Attempts = 1 } }
        $default = Test-SupportConnectivity -Target 'support.example.test'
        $default.PSObject.Properties.Name | Should -Not -Contain 'Addresses'
        $diagnostic = Test-SupportConnectivity -Target 'support.example.test' -IncludeAddresses
        $diagnostic.Addresses.Count | Should -Be 1
        $diagnostic.Addresses[0] | Should -Be '192.0.2.1'
        $diagnostic.TCP | Should -Be 'TimedOut'
    }

    It 'rejects malformed hostnames, out-of-range ports and an invalid timeout' {
        { Test-SupportConnectivity -Target 'wrong..example.test' } | Should -Throw '*hostname*'
        { Test-SupportConnectivity -Target 'wrong.example.test:443' } | Should -Throw '*IPv6*'
        { Test-SupportConnectivity -Target 'localhost' -Port 0 } | Should -Throw
        { Test-SupportConnectivity -Target 'localhost' -TimeoutMs 99 } | Should -Throw
    }

    It 'distinguishes DNS resolution failures from TCP failures' {
        Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit { throw 'Synthetic DNS error' }
        Mock Test-SupportTcp -ModuleName HelpDeskToolkit { 'Unexpected' }
        $result = Test-SupportConnectivity -Target 'support.example.test'
        $result.DNS | Should -Be 'Failed'
        $result.TCP | Should -Be 'NotAttempted'
        Should -Invoke Test-SupportTcp -ModuleName HelpDeskToolkit -Times 0 -Exactly
    }

    It 'reports a TCP failure after successful DNS resolution' {
        Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit { [ipaddress]'192.0.2.1' }
        Mock Test-SupportTcp -ModuleName HelpDeskToolkit { [pscustomobject]@{ Status = 'Failed'; Reason = 'ConnectionRefused'; Attempts = 1 } }
        $result = Test-SupportConnectivity -Target 'support.example.test'
        $result.DNS | Should -Be 'Resolved'
        $result.TCP | Should -Be 'Failed'
        $result.TCPReason | Should -Be 'ConnectionRefused'
    }

    It 'omits TCP checks when the resolver returns no addresses before timeout' {
        Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit
        $result = Test-SupportConnectivity -Target 'support.example.test'
        $result.DNS | Should -Be 'NoResultWithinTimeout'
        $result.TCP | Should -Be 'NotAttempted'
    }

    It 'checks only the sign-in endpoint in the sign-in scenario' {
        Mock Test-SupportConnectivity -ModuleName HelpDeskToolkit { $Target }
        @(Test-M365SupportConnectivity -Scenario SignIn) | Should -Be @('login.microsoftonline.com')
        Should -Invoke Test-SupportConnectivity -ModuleName HelpDeskToolkit -Exactly -Times 1
    }

    It 'rejects ambiguous IP spellings before DNS or TCP can run' -ForEach @(
        @{ Address = '10.1' }
        @{ Address = '0127.0.0.1' }
        @{ Address = '127.000.0.1' }
        @{ Address = '2130706433' }
        @{ Address = '0x7f000001' }
        @{ Address = '0x7f.0.0.1' }
        @{ Address = '127.0.0.999' }
        @{ Address = '127.0.0.1.' }
        @{ Address = '::ffff:127.0.00.1' }
    ) {
        Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit { throw 'Unexpected DNS' }
        Mock Invoke-SupportTcpAttempt -ModuleName HelpDeskToolkit { throw 'Unexpected TCP' }
        { Test-SupportConnectivity -Target $Address } | Should -Throw '*address*'
        Should -Invoke Resolve-SupportAddress -ModuleName HelpDeskToolkit -Exactly -Times 0
        Should -Invoke Invoke-SupportTcpAttempt -ModuleName HelpDeskToolkit -Exactly -Times 0
    }

    It 'falls back from a timed-out IPv6 address to a real IPv4 listener' {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try {
            Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit {
                [ipaddress]'2001:db8::1'
                [ipaddress]'2001:db8::2'
                [ipaddress]'127.0.0.1'
            }
            Mock Invoke-SupportTcpAttempt -ModuleName HelpDeskToolkit { 'TimedOut' } -ParameterFilter {
                $Address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetworkV6
            }
            $result = Test-SupportConnectivity -Target 'support.example.test' -Port $listener.LocalEndpoint.Port
            $result.TCP | Should -Be 'Connected'
            $result.TCPAttempts | Should -Be 2
            Should -Invoke Invoke-SupportTcpAttempt -ModuleName HelpDeskToolkit -Exactly -Times 1 -ParameterFilter {
                $Address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetworkV6
            }
        } finally {
            $listener.Stop()
        }
    }

    It 'falls back from a timed-out IPv4 address to the IPv6 family' {
        Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit {
            [ipaddress]'192.0.2.1'
            [ipaddress]'192.0.2.2'
            [ipaddress]'2001:db8::1'
        }
        Mock Invoke-SupportTcpAttempt -ModuleName HelpDeskToolkit {
            if ($Address.AddressFamily -eq [Net.Sockets.AddressFamily]::InterNetworkV6) { 'Connected' }
            else { 'TimedOut' }
        }
        $result = Test-SupportConnectivity -Target 'support.example.test'
        $result.TCP | Should -Be 'Connected'
        $result.TCPAttempts | Should -Be 2
    }

    It 'uses a fresh attempt on the next address when all records use the same family' {
        Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit {
            [ipaddress]'192.0.2.1'
            [ipaddress]'192.0.2.2'
        }
        Mock Invoke-SupportTcpAttempt -ModuleName HelpDeskToolkit {
            if ($Address.ToString() -eq '192.0.2.1') { 'TimedOut' }
            else { 'Connected' }
        }
        $result = Test-SupportConnectivity -Target 'support.example.test'
        $result.TCP | Should -Be 'Connected'
        $result.TCPAttempts | Should -Be 2
    }

    It 'caps a single DNS target at eight distinct addresses and reports incomplete coverage' {
        Mock Resolve-SupportAddress -ModuleName HelpDeskToolkit {
            1..9 | ForEach-Object { [ipaddress]"192.0.2.$_" }
            [ipaddress]'192.0.2.1'
        }
        Mock Invoke-SupportTcpAttempt -ModuleName HelpDeskToolkit { 'ConnectionRefused' }
        $result = Test-SupportConnectivity -Target 'support.example.test'
        $result.TCP | Should -Be 'Failed'
        $result.TCPAttempts | Should -Be 8
        $result.TCPReason | Should -Be 'ConnectionRefused, AddressLimitReached'
    }

    It 'reports the socket refusal on a closed loopback port' {
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try {
            $port = $listener.LocalEndpoint.Port
        } finally {
            $listener.Stop()
        }
        $result = Test-SupportConnectivity -Target 127.0.0.1 -Port $port -TimeoutMs 5000
        $result.TCP | Should -Be 'Failed'
        $result.TCPReason | Should -Be 'ConnectionRefused'
    }

    It 'accepts an unambiguous IPv4-mapped IPv6 literal and connects over IPv4' {
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try {
            $result = Test-SupportConnectivity -Target '::ffff:127.0.0.1' -Port $listener.LocalEndpoint.Port
            $result.DNS | Should -Be 'Literal'
            $result.TCP | Should -Be 'Connected'
        } finally {
            $listener.Stop()
        }
    }

    It 'connects to a real IPv6 loopback listener' -Skip:(-not [Net.Sockets.Socket]::OSSupportsIPv6) {
        $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::IPv6Loopback, 0)
        $listener.Start()
        try {
            $result = Test-SupportConnectivity -Target ::1 -Port $listener.LocalEndpoint.Port
            $result.TCP | Should -Be 'Connected'
            $result.DNS | Should -Be 'Literal'
        } finally {
            $listener.Stop()
        }
    }

    It 'checks sign-in and Outlook web separately' {
        Mock Test-SupportConnectivity -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ Target = $Target; Port = $Port }
        }
        $report = @(Test-M365SupportConnectivity -Scenario OutlookWeb)
        $report.Count | Should -Be 2
        $report.Target | Should -Contain 'login.microsoftonline.com'
        $report.Target | Should -Contain 'outlook.office.com'
        $report.Port | Select-Object -Unique | Should -Be 443
    }
}

Describe 'Windows event summary' {
    BeforeEach { Mock Assert-Windows -ModuleName HelpDeskToolkit }

    It 'groups by provider, ID and severity without exposing the message body' {
        Mock Read-WindowsEvents -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ ProviderName = 'Example'; Id = 10; Level = 2; TimeCreated = [datetime]'2026-01-01T01:10:00Z'; Message = 'private body' }
            [pscustomobject]@{ ProviderName = 'Example'; Id = 10; Level = 2; TimeCreated = [datetime]'2026-01-01T01:05:00Z'; Message = 'private body' }
            [pscustomobject]@{ ProviderName = 'Example'; Id = 10; Level = 3; TimeCreated = $null; Message = 'private body' }
        }
        $result = Get-WindowsEventSummary -Limit 3
        $result.SampleCount | Should -Be 3
        $result.LimitReached | Should -BeTrue
        $result.Groups.Count | Should -Be 2
        $result.Groups[0].Level | Should -Be 2
        $result.Groups[0].Count | Should -Be 2
        $result.Groups[0].FirstSeenUtc.ToString('HH:mm') | Should -Be '01:05'
        $result.Groups[0].LastSeenUtc.ToString('HH:mm') | Should -Be '01:10'
        $result.Groups[1].FirstSeenUtc | Should -BeNullOrEmpty
        $result | ConvertTo-Json -Depth 5 | Should -Not -Match 'private body'
    }

    It 'returns a valid empty summary' {
        Mock Read-WindowsEvents -ModuleName HelpDeskToolkit
        $result = Get-WindowsEventSummary
        $result.SampleCount | Should -Be 0
        $result.Groups.Count | Should -Be 0
    }

    It 'reports the configured lookback and limit and sends a bounded filter to the provider' {
        Mock Read-WindowsEvents -ModuleName HelpDeskToolkit
        $result = Get-WindowsEventSummary -Log Application -Hours 2 -Limit 30
        $result.LookbackHours | Should -Be 2
        $result.SampleLimit | Should -Be 30
        $result.LimitReached | Should -BeFalse
        Should -Invoke Read-WindowsEvents -ModuleName HelpDeskToolkit -Exactly -Times 1 -ParameterFilter {
            $Filter.LogName -eq 'Application' -and ($Filter.Level -join ',') -eq '1,2,3' -and $Limit -eq 30
        }
    }

    It 'propagates provider errors instead of returning a misleading empty result' {
        Mock Read-WindowsEvents -ModuleName HelpDeskToolkit { throw 'Synthetic access denied' }
        { Get-WindowsEventSummary } | Should -Throw '*access denied*'
    }
}

Describe 'Software inventory' {
    It 'deduplicates display records and drops uninstall commands' {
        Mock Assert-Windows -ModuleName HelpDeskToolkit
        Mock Read-UninstallRegistry -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ DisplayName = 'Example App'; DisplayVersion = '1.0'; Publisher = 'Example'; UninstallString = 'sensitive' }
            [pscustomobject]@{ DisplayName = 'Example App'; DisplayVersion = '1.0'; Publisher = 'Example' }
            [pscustomobject]@{ DisplayVersion = '0.1' }
        }
        $result = @(Get-SupportSoftwareInventory)
        $result.Count | Should -Be 1
        $result[0].DisplayName | Should -Be 'Example App'
        $result[0].PSObject.Properties.Name | Should -Not -Contain 'UninstallString'
    }
}

Describe 'Printer diagnostics' {
    BeforeEach { Mock Assert-Windows -ModuleName HelpDeskToolkit }

    It 'returns queue counts and marks denied reads as unavailable' {
        Mock Read-SpoolerStatus -ModuleName HelpDeskToolkit { 'Running' }
        Mock Read-PrintQueues -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ Name = 'Lab A'; PrinterStatus = 'Normal' }
            [pscustomobject]@{ Name = 'Lab B'; PrinterStatus = 'Error' }
        }
        Mock Read-QueueJobs -ModuleName HelpDeskToolkit {
            if ($Queue.Name -eq 'Lab B') { throw 'Denied' }
            [pscustomobject]@{ DocumentName = 'Private title' }
        }
        $result = Get-PrinterDiagnostics
        $result.Queues[0].JobCount | Should -Be 1
        $result.Queues[1].JobCount | Should -BeNullOrEmpty
        $result.Queues[1].JobCountStatus | Should -Be 'Unavailable'
        $result | ConvertTo-Json -Depth 5 | Should -Not -Match 'Private title'
    }

    It 'distinguishes an empty queue from a failed read' {
        Mock Read-SpoolerStatus -ModuleName HelpDeskToolkit { 'Running' }
        Mock Read-PrintQueues -ModuleName HelpDeskToolkit { [pscustomobject]@{ Name = 'Lab A'; PrinterStatus = 'Normal' } }
        Mock Read-QueueJobs -ModuleName HelpDeskToolkit
        $queue = (Get-PrinterDiagnostics).Queues[0]
        $queue.JobCount | Should -Be 0
        $queue.JobCountStatus | Should -Be 'Read'
    }

    It 'reports a stopped service without asking for queues' {
        Mock Read-SpoolerStatus -ModuleName HelpDeskToolkit { 'Stopped' }
        Mock Read-PrintQueues -ModuleName HelpDeskToolkit { throw 'Unexpected queue read' }
        (Get-PrinterDiagnostics).Queues.Count | Should -Be 0
        Should -Invoke Read-PrintQueues -ModuleName HelpDeskToolkit -Exactly -Times 0
    }
}

Describe 'Experimental Active Directory lab' {
    BeforeAll { Import-Module "$PSScriptRoot/../experimental/ActiveDirectoryLab.psm1" -Force }

    It 'keeps the AD command out of the regular toolkit module' {
        (Get-Module HelpDeskToolkit).ExportedCommands.Keys | Should -Not -Contain 'Get-LabAdAccountStatus'
    }
    It 'requires authorization before querying' {
        Mock Read-LabAccount -ModuleName ActiveDirectoryLab { throw 'Unexpected query' }
        { Get-LabAdAccountStatus -SamAccountName lab-user -LabServer dc.example.test } |
            Should -Throw '*authorization*'
        Should -Invoke Read-LabAccount -ModuleName ActiveDirectoryLab -Exactly -Times 0
    }

    It 'returns only the diagnostic flags for a synthetic lab account' {
        Mock Assert-DirectoryLabPlatform -ModuleName ActiveDirectoryLab
        Mock Read-LabAccount -ModuleName ActiveDirectoryLab {
            [pscustomobject]@{ Enabled = $true; LockedOut = $true; PasswordExpired = $false; AccountExpirationDate = (Get-Date).AddDays(-1); DistinguishedName = 'private DN' }
        }
        $result = Get-LabAdAccountStatus -SamAccountName lab-user -LabServer dc.example.test -ConfirmAuthorizedLab
        $result.LockedOut | Should -BeTrue
        $result.AccountExpired | Should -BeTrue
        $result.PSObject.Properties.Name | Should -Not -Contain 'DistinguishedName'
    }
}
