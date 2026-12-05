#Requires -Version 7.4
$ErrorActionPreference = 'Stop'

if (-not $IsWindows) { throw 'This smoke test requires a Windows host.' }
Import-Module "$PSScriptRoot/../HelpDeskToolkit.psd1" -Force

$health = Get-EndpointHealth
if (-not $health.OS -or -not $health.Build -or $health.TotalMemoryMiB -le 0) {
    throw 'CIM endpoint data was incomplete.'
}
$events = Get-WindowsEventSummary -Log System -Hours 1 -Limit 10
if ($events.Log -ne 'System' -or $events.SampleCount -gt 10) {
    throw 'System event query returned an invalid summary.'
}
Get-SupportSoftwareInventory | Out-Null
'Native Windows smoke passed: CIM endpoint health, System event log and uninstall registry.'
