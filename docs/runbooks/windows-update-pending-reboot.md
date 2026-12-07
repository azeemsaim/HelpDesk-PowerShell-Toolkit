# Windows update and pending reboot

Evidence: `Get-PendingRebootStatus` is tested with mocked registry reads. `Get-EndpointHealth`, `Get-WindowsEventSummary` and `Get-SupportSoftwareInventory` passed a native smoke on a GitHub-hosted Windows runner. The pending-reboot native smoke has been added and has not yet been run.

## 1. Reported problem

"Updates keep failing," "My laptop says it needs a restart every day," or "The new app won't install."

## 2. Information to collect

Device name, OS build, last restart, the update or app that fails, the exact error code, and whether the device is on VPN or the office network.

## 3. Isolate the cause

Check in this order, from cheapest to most invasive:

1. **Pending restart.** Many installers and updates refuse to run until a previous change finishes.
2. **Free space.** Feature updates need tens of GiB.
3. **Event log.** Which provider and event ID, and when did it start?
4. **Management.** Is the update deferred or paused by policy? If so, this is expected behaviour, not a fault.

## 4. Commands

```powershell
Import-Module ./HelpDeskToolkit.psd1
Get-PendingRebootStatus
Get-EndpointHealth -LowDiskPercent 15 | ConvertTo-Json -Depth 3
Get-WindowsEventSummary -Log System -Hours 24 -Limit 200 | ConvertTo-Json -Depth 4
```

## 5. Interpret

| Signal | Source registry location | Meaning |
| --- | --- | --- |
| `ComponentServicing` | `CBS\RebootPending` | Servicing stack work is waiting for a restart. |
| `WindowsUpdate` | `WindowsUpdate\Auto Update\RebootRequired` | An installed update needs a restart. |
| `PendingFileRename` | `Session Manager\PendingFileRenameOperations` | Files will be replaced at boot. Often benign and created by app installers, so it is weaker evidence than the other two. |

`UptimeHours` in the hundreds together with a pending signal usually explains it. Users "restart" with Fast Startup, which doesn't reset uptime the same way. A full restart (Start → Restart) is required.

## 6. Safe remediation

Agree a restart time with the user. Free space with Storage Sense or by removing the user's own temporary files with consent. Don't delete system folders by hand.

## 7. When to escalate

The same update fails after a clean restart with adequate space, the error is a servicing corruption code, or many devices fail the same update.

## 8. Document

Record the signals, uptime, free space, event provider and ID, the action and the outcome after restart.
