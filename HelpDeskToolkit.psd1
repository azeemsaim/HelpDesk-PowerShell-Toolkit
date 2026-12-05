@{
    RootModule = 'HelpDeskToolkit.psm1'
    ModuleVersion = '0.1.0'
    PowerShellVersion = '7.4'
    FunctionsToExport = @(
        'Get-EndpointHealth'
        'Test-SupportConnectivity'
        'Get-WindowsEventSummary'
        'Get-SupportSoftwareInventory'
        'Get-PrinterDiagnostics'
        'Test-M365SupportConnectivity'
    )
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
