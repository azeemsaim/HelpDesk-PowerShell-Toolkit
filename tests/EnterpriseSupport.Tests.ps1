BeforeAll {
    Import-Module "$PSScriptRoot/../HelpDeskToolkit.psd1" -Force
    $script:fixtures = Join-Path $PSScriptRoot 'fixtures/dsregcmd'
    function Read-Fixture([string]$Name) { Get-Content -Raw -LiteralPath (Join-Path $script:fixtures $Name) }
}

Describe 'dsregcmd /status parsing' {
    It 'classifies a hybrid-joined device without a PRT and explains the SSO impact' {
        $r = Read-Fixture 'hybrid-no-prt.txt' | ConvertFrom-DsregcmdStatus
        $r.JoinType | Should -Be 'HybridEntraJoined'
        $r.PrimaryRefreshToken | Should -BeFalse
        $r.MdmUrlPresent | Should -BeTrue
        $r.DeviceAuthStatus | Should -Be 'SUCCESS'
        $r.Findings.Count | Should -Be 1
        $r.Findings[0] | Should -BeLike '*Primary Refresh Token*'
    }

    It 'reports no findings for a healthy Entra-joined, Intune-enrolled device' {
        $r = Read-Fixture 'entra-healthy.txt' | ConvertFrom-DsregcmdStatus
        $r.JoinType | Should -Be 'EntraJoined'
        $r.WindowsHelloProvisioned | Should -BeTrue
        $r.Findings.Count | Should -Be 0
    }

    It 'flags a domain-only device as incomplete hybrid join' {
        $r = Read-Fixture 'domain-only.txt' | ConvertFrom-DsregcmdStatus
        $r.JoinType | Should -Be 'DomainJoinedOnly'
        $r.Findings[0] | Should -BeLike '*Automatic-Device-Join*'
    }

    It 'surfaces failed device authentication and a missing MDM enrolment together' {
        $r = Read-Fixture 'entra-unenrolled-auth-failed.txt' | ConvertFrom-DsregcmdStatus
        $r.DeviceAuthStatus | Should -Be 'FAILED'
        $r.MdmUrlPresent | Should -BeFalse
        ($r.Findings -join ' ') | Should -BeLike '*disabled or deleted*'
        ($r.Findings -join ' ') | Should -BeLike '*Intune*'
        ($r.Findings -join ' ') | Should -BeLike '*Primary Refresh Token*'
    }

    It 'identifies a device that is not joined at all' {
        $r = Read-Fixture 'not-joined.txt' | ConvertFrom-DsregcmdStatus
        $r.JoinType | Should -Be 'NotJoined'
        $r.Findings[0] | Should -BeLike '*provisioning path*'
    }

    It 'warns when the SSO section is missing, as happens when run as another account' {
        $text = (Read-Fixture 'entra-healthy.txt') -replace '(?s)\| SSO State.*$', ''
        $r = $text | ConvertFrom-DsregcmdStatus
        $r.PrimaryRefreshToken | Should -BeNullOrEmpty
        ($r.Findings -join ' ') | Should -BeLike '*affected user*'
    }

    It 'never copies device, tenant or certificate identifiers into the report' {
        $json = Read-Fixture 'hybrid-no-prt.txt' | ConvertFrom-DsregcmdStatus | ConvertTo-Json -Depth 3
        $json | Should -Not -Match '00000000-0000'
        $json | Should -Not -Match 'Example Lab'
        $json | Should -Not -Match 'LAB-WS-014'
        $json | Should -Not -Match 'enrollment\.manage'
    }

    It 'accepts line-by-line pipeline input such as native command output' {
        $r = (Read-Fixture 'entra-healthy.txt') -split "`n" | ConvertFrom-DsregcmdStatus
        $r.JoinType | Should -Be 'EntraJoined'
    }

    It 'rejects text that is not dsregcmd output instead of guessing' {
        { 'hello world' | ConvertFrom-DsregcmdStatus } | Should -Throw '*Device State*'
    }

    It 'treats unexpected flag values as unknown rather than false' {
        $text = (Read-Fixture 'entra-healthy.txt') -replace 'AzureAdPrt : YES', 'AzureAdPrt : MAYBE'
        $r = $text | ConvertFrom-DsregcmdStatus
        $r.PrimaryRefreshToken | Should -BeNullOrEmpty
        $r.Findings.Count | Should -Be 0   # present but unrecognised is not the same as 'run in the user session'
    }

    It 'classifies EnterpriseJoined as on-premises DRS rather than not joined' {
        $text = (Read-Fixture 'not-joined.txt') -replace 'EnterpriseJoined : NO', 'EnterpriseJoined : YES'
        $r = $text | ConvertFrom-DsregcmdStatus
        $r.JoinType | Should -Be 'OnPremisesDrsJoined'
        $r.EnterpriseJoined | Should -BeTrue
        $r.Findings[0] | Should -BeLike '*on-premises Device Registration Service*'
    }

    It 'refuses to interpret an unsupported EnterpriseJoined plus AzureAdJoined combination' {
        $text = (Read-Fixture 'entra-healthy.txt') -replace 'EnterpriseJoined : NO', 'EnterpriseJoined : YES'
        $r = $text | ConvertFrom-DsregcmdStatus
        $r.JoinType | Should -Be 'Unsupported'
        ($r.Findings -join ' ') | Should -Not -BeLike '*Primary Refresh Token*'
    }

    It 'reports Unknown for localised or unexpected join flags instead of NotJoined' {
        $text = (Read-Fixture 'entra-healthy.txt') -replace 'AzureAdJoined : YES', 'AzureAdJoined : JA'
        $r = $text | ConvertFrom-DsregcmdStatus
        $r.JoinType | Should -Be 'Unknown'
        $r.Findings.Count | Should -Be 1
        $r.Findings[0] | Should -BeLike '*AzureAdJoined*raw output*'
    }

    It 'bounds DeviceAuthStatus to known values and never copies free text' {
        $text = (Read-Fixture 'entra-healthy.txt') -replace 'DeviceAuthStatus : SUCCESS', 'DeviceAuthStatus : PENDING contact admin@example.test'
        $r = $text | ConvertFrom-DsregcmdStatus
        $r.DeviceAuthStatus | Should -Be 'Unrecognised'
        ($r | ConvertTo-Json -Depth 3) | Should -Not -Match 'admin@example'
    }

    It 'reports DeviceAuthStatus ERROR as a check that could not run, not as FAILED' {
        $text = (Read-Fixture 'entra-healthy.txt') -replace 'DeviceAuthStatus : SUCCESS', 'DeviceAuthStatus : ERROR. Device authentication test could not be performed'
        $r = $text | ConvertFrom-DsregcmdStatus
        $r.DeviceAuthStatus | Should -Be 'ERROR'
        ($r.Findings -join ' ') | Should -BeLike '*could not be completed*'
        ($r.Findings -join ' ') | Should -Not -BeLike '*disabled or deleted*'
    }

    It 'reports documented DeviceAuthStatus FAILED. ERROR as a check that could not run' {
        $text = (Read-Fixture 'entra-healthy.txt') -replace 'DeviceAuthStatus : SUCCESS', 'DeviceAuthStatus : FAILED. ERROR'
        $r = $text | ConvertFrom-DsregcmdStatus
        $r.DeviceAuthStatus | Should -Be 'ERROR'
        ($r.Findings -join ' ') | Should -BeLike '*could not be completed*'
        ($r.Findings -join ' ') | Should -Not -BeLike '*disabled or deleted*'
    }

    It 'does not treat MdmUrl as proof of enrolment' {
        $r = Read-Fixture 'entra-unenrolled-auth-failed.txt' | ConvertFrom-DsregcmdStatus
        ($r.Findings -join ' ') | Should -BeLike '*does not prove enrolment*'
    }
}

Describe 'Device join diagnostics provider' {
    It 'passes native dsregcmd output through the parser' {
        Mock Assert-Windows -ModuleName HelpDeskToolkit
        Mock Read-DsregcmdStatus -ModuleName HelpDeskToolkit { Get-Content -Raw -LiteralPath (Join-Path $PSScriptRoot 'fixtures/dsregcmd/domain-only.txt') }
        (Get-DeviceJoinDiagnostics).JoinType | Should -Be 'DomainJoinedOnly'
    }

    It 'refuses to run off Windows' -Skip:$IsWindows {
        { Get-DeviceJoinDiagnostics } | Should -Throw '*requires Windows*'
    }
}

Describe 'BitLocker summary' {
    BeforeEach { Mock Assert-Windows -ModuleName HelpDeskToolkit }

    It 'reports protector types only and never recovery passwords' {
        Mock Read-BitLockerVolumes -ModuleName HelpDeskToolkit {
            [pscustomobject]@{
                MountPoint = 'C:'; VolumeType = 'OperatingSystem'; ProtectionStatus = 'On'; VolumeStatus = 'FullyEncrypted'; EncryptionPercentage = 100
                KeyProtector = @(
                    [pscustomobject]@{ KeyProtectorType = 'Tpm'; KeyProtectorId = '{FICTIONAL-ID}' }
                    [pscustomobject]@{ KeyProtectorType = 'RecoveryPassword'; KeyProtectorId = '{FICTIONAL-ID-2}'; RecoveryPassword = '111111-222222-333333-444444-555555-666666-777777-888888' }
                )
            }
        }
        $r = @(Get-BitLockerSummary)
        $r[0].KeyProtectorTypes | Should -Be @('RecoveryPassword', 'Tpm')
        $r[0].Findings.Count | Should -Be 0
        $json = $r | ConvertTo-Json -Depth 4
        $json | Should -Not -Match '111111'
        $json | Should -Not -Match 'FICTIONAL-ID'
    }

    It 'distinguishes suspended protection on an encrypted disk from an unprotected disk' {
        Mock Read-BitLockerVolumes -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ MountPoint = 'C:'; VolumeType = 'OperatingSystem'; ProtectionStatus = 'Off'; VolumeStatus = 'FullyEncrypted'; EncryptionPercentage = 100; KeyProtector = @() }
            [pscustomobject]@{ MountPoint = 'C:'; VolumeType = 'OperatingSystem'; ProtectionStatus = 'Off'; VolumeStatus = 'FullyDecrypted'; EncryptionPercentage = 0; KeyProtector = @() }
        }
        $r = @(Get-BitLockerSummary)
        $r[0].Findings[0] | Should -BeLike '*protection is Off*'
        $r[0].Findings[0] | Should -BeLike '*may be suspended*'
        $r[0].Findings[0] | Should -Not -BeLike '*(suspended)*'
        $r[1].Findings[0] | Should -BeLike '*not encrypted*'
    }

    It 'flags missing recovery escrow and TPM protectors on a protected OS volume' {
        Mock Read-BitLockerVolumes -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ MountPoint = 'C:'; VolumeType = 'OperatingSystem'; ProtectionStatus = 'On'; VolumeStatus = 'FullyEncrypted'; EncryptionPercentage = 100
                KeyProtector = @([pscustomobject]@{ KeyProtectorType = 'Password' }) }
        }
        $f = (Get-BitLockerSummary).Findings -join ' '
        $f | Should -BeLike '*recovery password*'
        $f | Should -BeLike '*TPM*'
    }

    It 'does not apply OS-volume expectations to a data volume and notes encryption in progress' {
        Mock Read-BitLockerVolumes -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ MountPoint = 'D:'; VolumeType = 'Data'; ProtectionStatus = 'On'; VolumeStatus = 'EncryptionInProgress'; EncryptionPercentage = 42
                KeyProtector = @([pscustomobject]@{ KeyProtectorType = 'ExternalKey' }) }
        }
        $r = Get-BitLockerSummary
        $r.Findings.Count | Should -Be 1
        $r.Findings[0] | Should -BeLike '*in progress*'
    }

    It 'handles a null KeyProtector collection without failing under StrictMode' {
        Mock Read-BitLockerVolumes -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ MountPoint = 'E:'; VolumeType = 'Data'; ProtectionStatus = 'Off'; VolumeStatus = 'FullyDecrypted'; EncryptionPercentage = 0; KeyProtector = $null }
        }
        $r = Get-BitLockerSummary
        $r.KeyProtectorTypes.Count | Should -Be 0
        $r.Findings.Count | Should -Be 0
    }

    It 'separates encryption progress from protection status' {
        Mock Read-BitLockerVolumes -ModuleName HelpDeskToolkit {
            [pscustomobject]@{ MountPoint = 'C:'; VolumeType = 'OperatingSystem'; ProtectionStatus = 'Off'; VolumeStatus = 'EncryptionInProgress'; EncryptionPercentage = 30; KeyProtector = @([pscustomobject]@{ KeyProtectorType = 'Tpm' }) }
            [pscustomobject]@{ MountPoint = 'C:'; VolumeType = 'OperatingSystem'; ProtectionStatus = 'Off'; VolumeStatus = 'DecryptionInProgress'; EncryptionPercentage = 60; KeyProtector = @() }
            [pscustomobject]@{ MountPoint = 'C:'; VolumeType = 'OperatingSystem'; ProtectionStatus = 'Unknown'; VolumeStatus = 'FullyEncrypted'; EncryptionPercentage = 100; KeyProtector = @() }
        }
        $r = @(Get-BitLockerSummary)
        $r[0].Findings.Count | Should -Be 1
        $r[0].Findings[0] | Should -BeLike '*Encryption is in progress*'
        $r[1].Findings[0] | Should -BeLike '*Decryption is in progress*'
        $r[2].Findings.Count | Should -Be 1
        $r[2].Findings[0] | Should -BeLike '*locked*'
    }

    It 'propagates provider errors such as a non-elevated session' {
        Mock Read-BitLockerVolumes -ModuleName HelpDeskToolkit { throw 'Access denied' }
        { Get-BitLockerSummary } | Should -Throw '*Access denied*'
    }
}

Describe 'Pending reboot status' {
    BeforeEach { Mock Assert-Windows -ModuleName HelpDeskToolkit }

    It 'reports no reboot when no signal is present' {
        Mock Test-SupportRegistryKey -ModuleName HelpDeskToolkit { $false }
        Mock Read-SupportRegistryValue -ModuleName HelpDeskToolkit { $null }
        $r = Get-PendingRebootStatus
        $r.RebootPending | Should -BeFalse
        $r.Signals.Count | Should -Be 0
    }

    It 'names each signal that requires a reboot' {
        Mock Test-SupportRegistryKey -ModuleName HelpDeskToolkit { $Path -like '*WindowsUpdate*' }
        Mock Read-SupportRegistryValue -ModuleName HelpDeskToolkit { @('\??\C:\Temp\fictional.dll', '') }
        $r = Get-PendingRebootStatus
        $r.RebootPending | Should -BeTrue
        $r.Signals | Should -Be @('WindowsUpdate', 'PendingFileRename')
    }

    It 'ignores an empty PendingFileRenameOperations value' {
        Mock Test-SupportRegistryKey -ModuleName HelpDeskToolkit { $false }
        Mock Read-SupportRegistryValue -ModuleName HelpDeskToolkit { @('') }
        (Get-PendingRebootStatus).RebootPending | Should -BeFalse
    }
}
