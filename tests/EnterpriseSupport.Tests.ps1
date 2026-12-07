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
        $r.MdmEnrollmentUrlPresent | Should -BeTrue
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
        $r.MdmEnrollmentUrlPresent | Should -BeFalse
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
        ($text | ConvertFrom-DsregcmdStatus).PrimaryRefreshToken | Should -BeNullOrEmpty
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
        $r[0].Findings[0] | Should -BeLike '*suspended*'
        $r[1].Findings[0] | Should -BeLike '*not protected*'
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
