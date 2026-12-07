@{
    RootModule = 'HelpDeskToolkit.psm1'
    ModuleVersion = '0.2.0'
    PowerShellVersion = '7.4'
    FunctionsToExport = @(
        'Get-EndpointHealth'
        'Test-SupportConnectivity'
        'Get-WindowsEventSummary'
        'Get-SupportSoftwareInventory'
        'Get-PrinterDiagnostics'
        'Test-M365SupportConnectivity'
        'ConvertFrom-DsregcmdStatus'
        'Get-DeviceJoinDiagnostics'
        'Get-BitLockerSummary'
        'Get-PendingRebootStatus'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
