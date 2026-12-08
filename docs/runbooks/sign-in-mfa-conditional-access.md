# Sign-in, MFA and Conditional Access

Evidence: `ConvertFrom-DsregcmdStatus` is tested with fixtures. Entra admin centre steps are a **reference procedure** and have not been run against a real tenant here.

## 1. Reported problem

"Teams and Outlook keep asking me to sign in" or "I get *You can't get there from here* on my laptop but my phone works."

## 2. Information to collect

- Exact error text, screenshot and time (with time zone). Entra error codes such as `AADSTS53003` are more useful than "it failed".
- Which app, which device, and whether it is a managed or personal device.
- Whether this is one user or many, and whether anything changed recently: a new phone, a password reset, travel, a new laptop.
- The **request ID / correlation ID** shown on the error page. It finds the exact entry in the sign-in log.

## 3. Isolate the cause

Work from outside in:

1. **Service.** Check Microsoft 365 service health. If many users are affected, it is not a single-user ticket.
2. **Network path.** Can the device reach the identity endpoints at all?
3. **Identity.** Does the sign-in log show the attempt? What was the failure reason?
4. **Device.** If Conditional Access requires a compliant or joined device, is the device joined and does the user have a Primary Refresh Token (PRT)?

## 4. Commands and tools

```powershell
Import-Module ./HelpDeskToolkit.psd1
Test-M365SupportConnectivity -Scenario SignIn           # DNS and TCP 443 to login.microsoftonline.com
dsregcmd /status | ConvertFrom-DsregcmdStatus           # run in the affected user's session
```

Admin side (reference): **Entra admin centre → Users → Sign-in logs**. Filter by user and time, open the entry and review the *Basic info*, *Authentication details* and *Conditional Access* tabs.

## 5. Interpret the results

| Evidence | Likely meaning |
| --- | --- |
| `AADSTS50126` | Invalid username or password. |
| `AADSTS50053` | Sign-in blocked: the account is locked by smart lockout after repeated bad passwords, or the attempt came from an IP address flagged as malicious. See [account lockout](account-lockout.md). |
| `AADSTS50076` | MFA is required for this sign-in (for example by Conditional Access or location) and wasn't completed. |
| `AADSTS50079` | The user must register MFA or other security information before continuing. |
| `AADSTS53003` | Blocked by a Conditional Access policy. The CA tab shows which policy and which condition failed. |
| `AADSTS53000` | Device is not compliant or not managed as required. |
| `PrimaryRefreshToken: False` on an Entra-joined device | SSO cannot work, so apps prompt repeatedly and device-based CA can fail. |
| No sign-in log entry | Check the **non-interactive** sign-ins tab too, and allow a few minutes for the log to update. If there's still nothing, the request may not have reached Entra, so check the network, proxy and time sync, and whether the user is signing in with a different account. |

## 6. Safe remediation

- Guide the user to re-register MFA through the approved self-service flow after **identity verification**. Never accept MFA approval codes or passwords over the phone or chat.
- If the PRT is missing, sign out and back in to Windows with the work account, confirm network access to Entra, then re-run `dsregcmd /status`.
- Clear cached credentials only in the affected app. Avoid resetting the whole profile as a first step.

## 7. When to escalate

- Any request to exclude a user from a Conditional Access policy, change MFA methods for someone else, or reset a privileged account.
- Risky sign-in or unfamiliar location flags: send to security with the request ID. Do not "fix" it by resetting the password and closing the ticket.
- Many users affected at once.

## 8. Document the resolution

Record the error code, request ID, which policy or check failed, what was changed and how the user confirmed access. Do not paste tokens, full device IDs or MFA phone numbers into the ticket.
