# Account lockout

Evidence: the experimental `Get-LabAdAccountStatus` command has **mock-only** coverage. AD and Entra steps are a **reference procedure** and have not been validated in a live domain from this portfolio.

## 1. Reported problem

"I've been locked out three times today, and I'm definitely typing the right password."

## 2. Information to collect

- Times of each lockout, the user's devices (laptop, phone, tablet), and whether the password was changed recently.
- Whether the account is on-premises AD, cloud-only Entra ID, or synced (hybrid).
- Identity verification before any unlock or reset.

## 3. Isolate the cause

Repeated lockouts after a password change usually come from **a stale credential somewhere else**: a phone mail profile, a mapped drive with saved credentials, a scheduled task, a service account using the person's account, or an old session on another PC. The lockout *source* tells you which.

## 4. Commands and tools

Reference (RSAT on an admin workstation, appropriate rights):

```powershell
Get-ADUser lab-user -Properties LockedOut, lockoutTime, badPwdCount, PasswordLastSet
# Event 4740 is logged on the PDC emulator; "Caller Computer Name" is the source
$pdc = (Get-ADDomain).PDCEmulator
Get-WinEvent -ComputerName $pdc -FilterHashtable @{ LogName = 'Security'; Id = 4740 } -MaxEvents 20
```

Lab command from this repository (mock-tested only):

```powershell
Import-Module ./experimental/ActiveDirectoryLab.psm1
Get-LabAdAccountStatus -SamAccountName lab-user -LabServer dc.example.test -ConfirmAuthorizedLab
```

For cloud accounts: check the **Entra sign-in logs** for `AADSTS50053` and review the client app and IP of the failed attempts.

## 5. Interpret the results

- 4740 with a caller computer that is the user's own laptop points to a local cached credential or saved drive mapping.
- A caller that is an Exchange or mail server, or a sign-in log client of "Exchange ActiveSync", points to the phone mail app.
- A caller of a server the user doesn't use suggests a scheduled task or service, so escalate to its owner.
- Many accounts locking from one source at once is not a help desk problem. It can be password spraying, so see [Defensive Log Triage](https://github.com/azeemsaim/defensive-log-triage).

## 6. Safe remediation

Unlock only after identity verification. Remove the stale credential at the source (update the phone password, clear the saved drive credential in Credential Manager, sign out the old session). Then confirm the `badPwdCount` stays at zero.

## 7. When to escalate

Lockouts from unknown sources or external IPs, service accounts involved, privileged accounts, or a pattern across many users (security team).

## 8. Document the resolution

Record the lockout source, the stale credential found, how it was removed, and the verification. Never record the password.
