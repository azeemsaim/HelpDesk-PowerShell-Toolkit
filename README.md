# Help Desk PowerShell Toolkit

[![Toolkit tests on main](https://github.com/azeemsaim/HelpDesk-PowerShell-Toolkit/actions/workflows/tests.yml/badge.svg?branch=main)](https://github.com/azeemsaim/HelpDesk-PowerShell-Toolkit/actions/workflows/tests.yml?query=branch%3Amain)

Read-only diagnostics for service desk and desktop support. Use the cross-platform PowerShell connectivity check and Bash storage and process checks to collect evidence before changing a system. Hosted Windows smoke tests cover endpoint health, the System event log and software inventory. Printer provider coverage uses mocks. The Active Directory command is isolated as an experimental lab module.

[Support runbooks](docs/runbooks/README.md) · [Walk through a fictional support ticket](docs/support-scenarios.md) · [See example output](examples/fictional-output.json) · [Run the tests](#tests)

Version 0.2 adds Entra and Intune device-join diagnostics, a BitLocker summary that never reads recovery keys, and pending-reboot detection. Nine runbooks cover sign-in and Conditional Access, Autopilot, BitLocker recovery, lockouts, Outlook, OneDrive and SharePoint, onboarding and offboarding, updates and VPN. Each separates tested toolkit evidence from reference procedures that have not been run against a real tenant.

## Quick start

Run from the repository root. Import the module in PowerShell 7.4 or newer and point it at a service you are authorised to troubleshoot.

```powershell
Import-Module ./HelpDeskToolkit.psd1
Test-SupportConnectivity -Target localhost -Port 443
Test-M365SupportConnectivity -Scenario SignIn
```

A hostname can resolve while TCP fails. Use the port of a known listener for a success check. Direct TCP results show reachability from the test device. Proxy-only access, TLS and service health are separate checks.

```bash
bash bash/check-disk.sh 85
bash bash/check-disk.sh 85 "$HOME"
bash bash/check-process.sh "$$"
```

On a modern macOS startup volume group the default checks the Data volume. An explicit `/` request reports the System volume and labels it separately. To check the Data volume directly, pass `/System/Volumes/Data`. Use the affected path when investigating an external volume or a particular job. The report shows available KiB and the percentage for the selected filesystem.

## Commands

| Command | Support decision |
| --- | --- |
| `Test-SupportConnectivity` | Separate resolver status from TCP reachability to a single authorised hostname or IP and a single port. Check the socket reason and number of attempts before escalating. |
| `Test-M365SupportConnectivity` | Check direct DNS and TCP 443 for sign-in and, optionally, Outlook on the web. Investigate proxy policy, service health or identity separately. |
| `bash/check-disk.sh` | Check space for the filesystem containing an absolute path, using a configurable 1–100% used-space threshold. |
| `bash/check-process.sh` | Check whether a known local PID is visible, stopped, defunct or waiting on I/O, without collecting its arguments. |
| `Get-EndpointHealth` | On a Windows lab machine, compare OS build, uptime, available memory and fixed-drive headroom with the incident. |
| `Get-WindowsEventSummary` | On Windows, group bounded System or Application events by severity, provider and ID. First and last seen UTC refer to events within the sample. |
| `Get-SupportSoftwareInventory` | Inspect a combined inventory of machine entries and the caller's current-user entries. Elevation as a different user changes the current-user view. A provider error stops the inventory. Portable and Store apps may be absent. |
| `ConvertFrom-DsregcmdStatus` | Turn `dsregcmd /status` text into a join type (Entra, hybrid, domain-only, on-premises DRS, registered, none, or `Unknown`/`Unsupported` for flags it can't interpret) with PRT, MDM URL and device-auth findings. Device, tenant and certificate identifiers are never copied into the result. Works on any platform with saved output. |
| `Get-DeviceJoinDiagnostics` | Run `dsregcmd /status` on Windows and parse it. Run in the affected user's session: SSO state is per user. |
| `Get-BitLockerSummary` | Report encryption state and protection status separately, plus key protector *types* per volume. Flags encrypted volumes with protection off, locked volumes, unencrypted OS volumes, encryption or decryption in progress, and missing recovery-password or TPM protectors. Needs elevation. Recovery passwords are never read into the output. |
| `Get-PendingRebootStatus` | Report which of the servicing, Windows Update and pending file-rename signals are present before blaming an installer or update. |
| `Get-PrinterDiagnostics` | Distinguish a stopped Windows spooler, an empty queue and unreadable job counts. Review a reported queue or spooler state in the context of the incident. |

## Behaviour and limits

- Network inputs accept DNS hostnames, four-part decimal IPv4 and unscoped IPv6 literals. Brackets, ports appended to hostnames, ambiguous numeric spellings and scoped IPv6 are rejected. Use `-Port` for the service port.
- DNS has its own caller timeout. TCP tries up to eight distinct resolved addresses, trying the first address of the other family next when present. Each connection has its own timeout budget. The default TCP wait can therefore reach 20 seconds for eight failed attempts. `TCPReason` reports socket failures or incomplete coverage when the limit is reached. `-IncludeAddresses` is for an authorised ticket where the IPs are needed.
- Bash exits `0` for a below-threshold filesystem or a visible process (including an I/O-wait notice), `1` for a capacity warning or unavailable/stopped/defunct PID, and `2` for an input or inspection error. A visible PID is a point-in-time result. Check quotas, inodes and read-only mounts separately when writes fail.
- The event summary omits message bodies and indicates when the cap is reached. Reports may still identify addresses, software, providers and printers. Use fictional examples when sharing evidence.

## Experimental Active Directory lab

`experimental/ActiveDirectoryLab.psm1` requires an explicit import. It reads four state flags from one synthetic account in an authorised isolated AD lab with RSAT. Validation uses mocks only. The confirmation switch records the caller's assertion of authority. See the [lab scenario](docs/support-scenarios.md#an-authorised-lab-account-cannot-sign-in).

## Tests

```powershell
Install-Module Pester -RequiredVersion 5.7.1 -Scope CurrentUser
Import-Module Pester -RequiredVersion 5.7.1
Invoke-Pester -Path ./tests -CI -Output Detailed
```

```bash
(
  for script in bash/*.sh tests/bash/*.sh; do bash -n "$script" || exit; done
  bash tests/bash/test-diagnostics.sh
)
```

On 6 December 2026, Pester 5.7.1 passed on macOS 14.5 (PowerShell 7.4.4) and Ubuntu 22.04 (PowerShell 7.4.6), covering real IPv4 and IPv6 loopback, fallback and mocked Windows and directory providers. Bash passed on macOS 14.5 and Ubuntu 24.04.5 with native `df` and `ps` and synthetic failures. On macOS, synthetic APFS cases exercised volume selection and a separate native check confirmed the default, System and Data labels. Example capacity figures are fictional.

**Version 0.2 (local, 9 December 2026):** 67 Pester tests passed on macOS 14.5 (PowerShell 7.4.4) and in a network-isolated Ubuntu 22.04 container (PowerShell 7.4.6). The 29 new tests use fictional `dsregcmd` fixtures and mocked BitLocker and registry providers. They include checks that identifiers and recovery passwords never reach the output. The Windows native smoke now also runs `dsregcmd` and the pending-reboot check, but has not yet run on a hosted runner. The hosted results below are for version 0.1.

GitHub Actions passed all five jobs on 6 December 2026. Pester ran on Windows, Ubuntu and macOS, and the Bash suite ran on Ubuntu and macOS. The Windows runner recorded **38 Pester tests passed, zero failures and zero skips**. Its separate native smoke step passed for CIM endpoint health, the System event log and uninstall registry inventory. [Hosted workflow run](https://github.com/azeemsaim/HelpDesk-PowerShell-Toolkit/actions/runs/47563168216) · [Windows job and smoke step](https://github.com/azeemsaim/HelpDesk-PowerShell-Toolkit/actions/runs/47563168216/job/145808861753)

Native printer validation, BitLocker on an encrypted device and an authorised Active Directory lab run remain outstanding. The printer and BitLocker provider tests use mocks. Active Directory remains experimental with mock-only coverage. Microsoft 365 checks cover transport reachability without a tenant session.

AI engineering agents wrote and tested this code: Codex for version 0.1, and Claude Code for version 0.2, which Codex reviewed independently. I set the requirements and boundaries, reviewed the evidence and findings, and approved the release. The examples are for portfolio and lab use. The existing [MIT licence](LICENSE) retains its attribution.

[Apple APFS volume groups](https://support.apple.com/en-ie/guide/disk-utility/dskua9e6a110/mac) · [Microsoft 365 endpoints](https://learn.microsoft.com/en-us/microsoft-365/enterprise/urls-and-ip-address-ranges)
