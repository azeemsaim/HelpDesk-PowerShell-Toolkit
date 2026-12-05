#Requires -Version 7.4

Set-StrictMode -Version Latest

function Assert-DirectoryLabPlatform {
    if (-not $IsWindows) { throw 'This experimental diagnostic requires Windows, PowerShell 7.4 and RSAT.' }
}

function Read-LabAccount {
    param([string]$Identity, [string]$Server)

    Import-Module ActiveDirectory -ErrorAction Stop
    Get-ADUser -Identity $Identity -Server $Server -Properties LockedOut, PasswordExpired, AccountExpirationDate -ErrorAction Stop
}

function Get-LabAdAccountStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidatePattern('\A[A-Za-z0-9_.-]{1,20}\z')][string]$SamAccountName,
        [Parameter(Mandatory)][ValidatePattern('\A(?=.{1,253}\z)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}\z')][string]$LabServer,
        [switch]$ConfirmAuthorizedLab
    )

    if (-not $ConfirmAuthorizedLab) { throw 'Confirm authorization for the isolated lab and synthetic account.' }
    Assert-DirectoryLabPlatform
    $user = Read-LabAccount $SamAccountName $LabServer
    [pscustomobject]@{
        Enabled = $user.Enabled
        LockedOut = $user.LockedOut
        PasswordExpired = $user.PasswordExpired
        AccountExpired = $null -ne $user.AccountExpirationDate -and $user.AccountExpirationDate -le (Get-Date)
    }
}

Export-ModuleMember -Function Get-LabAdAccountStatus
