# Fictional support scenarios

The outputs are synthetic examples for interview practice. Windows provider steps remain lab exercises with mocked validation. Use the commands with appropriate permissions on a designated test system. Names under `example.test` and IP addresses in `192.0.2.0/24` are documentation placeholders.

## A Windows update fails and free space is low

```powershell
Import-Module ./HelpDeskToolkit.psd1
Get-EndpointHealth -LowDiskPercent 15 | ConvertTo-Json -Depth 4
Get-WindowsEventSummary -Log System -Hours 4 -Limit 80 | ConvertTo-Json -Depth 4
Get-SupportSoftwareInventory | Where-Object DisplayName -eq 'Example PDF Reader'
```

A fictional 256 GiB drive with 25.09 GiB free reports 9.8% free and `LowSpace: true`. Confirm the update's space requirement and correlate the event provider and ID with the ticket window. Check the inventory when a managed application upgrade depends on a specific installed version. If the event sample reaches 80, narrow the lookback before drawing conclusions.

## A service name resolves but the site will not open

```powershell
Test-SupportConnectivity -Target support.example.test -Port 443 -TimeoutMs 2500 -IncludeAddresses
Test-M365SupportConnectivity -Scenario OutlookWeb
```

Use the service hostname for your authorised lab. A fictional result of `DNS: Resolved`, `TCP: Failed` and `TCPReason: ConnectionRefused` justifies checking whether the service is listening. A timeout can justify a comparison from a known-good device. If multiple records are returned, the tool can try the other address family with its own time budget. Review direct and proxy paths separately. For Microsoft 365, compare sign-in and Outlook results. If both accept TCP, look separately at the applicable service health, proxy, TLS or authentication evidence. Share the address list only within the authorised ticket channel.

## A print queue has stalled

```powershell
Get-PrinterDiagnostics | ConvertTo-Json -Depth 4
```

For a running spooler with two jobs waiting on one queue, establish whether other users and queues are affected before escalating that printer. Review the device and driver state through approved procedures. `JobCountStatus: Unavailable` means the count could not be collected.

## An authorised lab account cannot sign in

```powershell
Import-Module ./experimental/ActiveDirectoryLab.psm1
Get-LabAdAccountStatus -SamAccountName lab-user -LabServer dc.example.test -ConfirmAuthorizedLab
```

This experimental command has mock-only coverage. Use it only against an authorised lab controller with a synthetic account. If `LockedOut` is true, use the result to guide identity verification and the lab's lockout workflow. Check the expiry flags before attributing the incident to lockout alone. The command reads the four flags using the caller's permissions.

## A Linux or macOS job stops writing files

```bash
bash bash/check-disk.sh 85 "$HOME"
# On macOS, check the Data volume explicitly if the ticket concerns user storage.
bash bash/check-disk.sh 85 /System/Volumes/Data
bash bash/check-process.sh "$$"
```

Replace `"$HOME"` with the affected job's absolute output directory and `$$` with a PID obtained through the approved service workflow. The macOS root can show a lower percentage because it is the System volume. For writable data, check the affected path or Data volume. Review available KiB and separately check quotas, inodes and mount writability. A fictional disk response is `WARNING: Filesystem usage 90% meets or exceeds threshold 85%.` with exit code 1. Confirm the specific mount and review what is using the capacity before taking action. A fictional `WARNING: PID 4321 is stopped.` also exits 1. Correlate the PID with the service manager and confirm the process has not been replaced. For exit 2, confirm that the path or PID is valid and that the platform can collect the requested evidence.
