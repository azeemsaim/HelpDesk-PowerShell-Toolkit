# Support runbooks

These runbooks show how I approach common service desk and desktop support incidents. Each one follows the same eight steps: the reported problem, the evidence to collect, how to isolate the cause, commands, how to read the results, safe remediation, when to escalate, and how to document the outcome.

**How to read the evidence labels**

| Label | Meaning |
| --- | --- |
| Tested (fixture) | The toolkit command is covered by automated tests against fictional sample output. |
| Tested (hosted Windows) | The command ran natively on a GitHub-hosted Windows runner. |
| Reference procedure | Admin centre and Microsoft cmdlet steps written from Microsoft documentation and study. They have **not** been run against a real tenant or domain from this portfolio. |

No employer systems, customer data or proprietary scripts are used. Names under `example.test` and addresses in `192.0.2.0/24` are documentation placeholders.

| Runbook | Typical ticket | Toolkit evidence |
| --- | --- | --- |
| [Sign-in, MFA and Conditional Access](sign-in-mfa-conditional-access.md) | "It keeps asking me to sign in" / "Access blocked" | `ConvertFrom-DsregcmdStatus` (tested, fixture) |
| [Device join, Intune and Autopilot](device-join-intune-autopilot.md) | New laptop stuck at setup, device shows non-compliant | `Get-DeviceJoinDiagnostics` (fixture; hosted Windows pending) |
| [BitLocker recovery prompt](bitlocker-recovery.md) | Laptop asks for a recovery key after an update | `Get-BitLockerSummary` (tested, mocked provider) |
| [Account lockout](account-lockout.md) | User locked out repeatedly | Experimental AD lab module (mock only) |
| [Outlook and Exchange Online](outlook-exchange-online.md) | Mail not arriving, Outlook disconnected | `Test-M365SupportConnectivity` (tested) |
| [OneDrive, SharePoint and Teams access](onedrive-sharepoint-teams.md) | Sync stuck, "you need permission" | Reference procedure |
| [Onboarding and offboarding](onboarding-offboarding.md) | New starter Monday, leaver Friday | Reference procedure (checklists) |
| [Windows update and pending reboot](windows-update-pending-reboot.md) | Update fails, device "needs a restart" | `Get-PendingRebootStatus`, `Get-EndpointHealth` (tested) |
| [VPN connected but nothing works](vpn-connected-no-access.md) | VPN says connected, file share unreachable | `Test-SupportConnectivity` (tested, live loopback) |

## Sign-in triage decision tree

```mermaid
flowchart TD
    A[User cannot sign in or keeps being prompted] --> B{One user or many?}
    B -- Many --> C[Check Microsoft 365 service health and recent changes. Raise a major incident if widespread]
    B -- One --> D{Entra sign-in log entry exists?}
    D -- No --> E[Network or client problem: Test-M365SupportConnectivity, proxy, time sync]
    D -- Yes --> F{Failure reason}
    F -- Invalid password / locked --> G[Account lockout runbook]
    F -- MFA required / not completed --> H[Check registered methods, number matching, phone change]
    F -- Blocked by Conditional Access --> I{Which policy failed?}
    I -- Device not compliant / not joined --> J[Device join runbook: dsregcmd, Intune compliance]
    I -- Location / risk --> K[Escalate to identity or security team with sign-in request ID]
```

## Ticket note template

```text
Summary:       <one line, user impact first>
Scope:         <single user / team / site / all>  Priority: <P1-P4 with reason>
Evidence:      <commands run and key output; no passwords, keys or recovery codes>
Cause:         <confirmed | suspected> - <what>
Action taken:  <change made, by whom, under which approval>
Verification:  <how the user confirmed it works>
Follow-up:     <problem record, knowledge article, escalation reference>
```
