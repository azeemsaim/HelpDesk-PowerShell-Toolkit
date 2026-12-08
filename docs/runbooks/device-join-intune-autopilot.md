# Device join, Intune and Autopilot

Evidence: `ConvertFrom-DsregcmdStatus` is tested with five fictional `dsregcmd` fixtures. `Get-DeviceJoinDiagnostics` runs the parser on live output; the hosted Windows smoke has been added and has not yet been run. Intune and Autopilot portal steps are a **reference procedure**.

## 1. Reported problem

"My new laptop has been stuck on *Setting up your device* for an hour," or "Company Portal says my device is not compliant, so I can't open Outlook."

## 2. Information to collect

- The provisioning path the organisation expects: Autopilot user-driven, pre-provisioned, hybrid join, or manual Entra join.
- The screen the device is stuck on (device preparation, device setup, or account setup), with any error code.
- Serial number and asset tag from the ticket system (not from the user's personal notes).
- Whether the user has an Intune licence and is in the right enrolment group.

## 3. Isolate the cause

1. **Registration.** Is the device's hardware hash registered in Autopilot and assigned a profile? Without that, it goes through the normal consumer setup.
2. **Join.** After setup, is the device actually Entra-joined or hybrid-joined?
3. **Enrolment.** Is the device enrolled in Intune and checking in? Confirm in *Access work or school* or on the Intune device record. `dsregcmd`'s `MdmUrl` shows that automatic enrolment is configured, not that enrolment succeeded.
4. **Compliance.** Which compliance setting failed: encryption, OS version, firewall, Defender?

## 4. Commands and tools

```powershell
Import-Module ./HelpDeskToolkit.psd1
Get-DeviceJoinDiagnostics | Format-List          # wraps dsregcmd /status, keeps only state fields
Get-BitLockerSummary                             # encryption is a common compliance failure (elevated)
Get-PendingRebootStatus                          # policies often wait for a restart
```

Reference on-device tools: **Settings → Accounts → Access work or school → Info → Sync** forces an MDM check-in. `mdmdiagnosticstool.exe -area "DeviceEnrollment;DeviceProvisioning;Autopilot" -cab C:\Temp\diag.cab` collects logs for escalation. Event Viewer: *Applications and Services Logs → Microsoft → Windows → DeviceManagement-Enterprise-Diagnostics-Provider → Admin*.

Reference admin steps: **Intune admin centre → Devices → Windows → Enrollment → Devices** (Autopilot registration and profile status), and the device's **Device compliance** blade for the failing setting.

## 5. Interpret the results

| `JoinType` / finding | Meaning |
| --- | --- |
| `NotJoined` | Setup completed without joining. The device was not registered for Autopilot or the user chose a personal setup. |
| `DomainJoinedOnly` | Hybrid join is incomplete. Device sync to Entra and the *Automatic-Device-Join* scheduled task are the usual suspects; a sync cycle can take time. |
| `EntraJoined` with `MdmUrlPresent: False` | Automatic MDM enrolment doesn't appear to be configured for this user (MDM user scope, licence). Confirm actual enrolment on the Intune device record. |
| `OnPremisesDrsJoined` | Registered with an on-premises Device Registration Service (AD FS), not Entra ID. Escalate to the identity team. |
| `Unknown` / `Unsupported` | Flags the tool doesn't recognise (for example localised output) or an unsupported combination. Read the raw `dsregcmd /status` output. |
| `DeviceAuthStatus: FAILED. Device is either disabled or deleted` | The device object was disabled or deleted in Entra. Escalate; do not re-join without approval. |
| `DeviceAuthStatus: FAILED. ERROR` | The check couldn't run (often no connectivity to Entra ID). It says nothing about the device object. Re-run when online, then escalate with the raw output if it persists. |
| `Signals: WindowsUpdate` | A restart is needed before compliance re-evaluates. |

## 6. Safe remediation

- Restart and force a sync after confirming the user's work is saved.
- If the device was never registered, stop and route it to the team that owns Autopilot registration. Re-imaging without registration repeats the problem.
- Never remove the device from Entra or Intune just to make it "start again". It can orphan BitLocker recovery keys and break the user's access.

## 7. When to escalate

Hardware hash registration, profile assignment, enrolment restrictions, compliance policy changes, and anything requiring Intune or Entra admin rights beyond service desk scope.

## 8. Document the resolution

Record the provisioning path, the phase or error code, the `Get-DeviceJoinDiagnostics` output, the compliance setting that failed and what fixed it. Attach the diagnostics CAB to the escalation, not to the user-visible ticket.
