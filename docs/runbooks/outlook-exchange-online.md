# Outlook and Exchange Online

Evidence: `Test-M365SupportConnectivity` is tested (mocked routing plus an earlier live run recorded in the review archive). Exchange admin steps are a **reference procedure**.

## 1. Reported problem

"Outlook says *Disconnected*," or "I'm not receiving emails from a supplier."

## 2. Information to collect

- Outlook desktop, Outlook on the web, or mobile? Does Outlook on the web work? That single question splits client problems from mailbox or service problems.
- For missing mail: sender address, approximate send time, subject, and whether *other* senders get through.
- Error text, and whether the mailbox is near its quota.

## 3. Isolate the cause

| Outlook on the web | Desktop Outlook | Focus |
| --- | --- | --- |
| Works | Fails | Client: profile, cached mode OST, add-ins, credentials, proxy |
| Fails | Fails | Account, licence, mailbox or service health |
| Mail missing in both | — | Mail flow: message trace, junk, rules, quarantine |

## 4. Commands and tools

```powershell
Import-Module ./HelpDeskToolkit.psd1
Test-M365SupportConnectivity -Scenario OutlookWeb
```

Client (reference): start `outlook.exe /safe` to rule out add-ins. Check **File → Account Settings** and inbox rules. Create a new profile only after the simpler checks.

Admin (reference, Exchange Online PowerShell with delegated rights):

```powershell
Connect-ExchangeOnline
Get-EXOMailboxStatistics -Identity user@example.test | Select-Object DisplayName, TotalItemSize, ItemCount
Get-InboxRule -Mailbox user@example.test        # look for forwarding or move-to-folder rules
```

Message trace: **Exchange admin centre → Mail flow → Message trace** by sender and time range.

## 5. Interpret the results

- Web works and safe mode fixes desktop: an add-in. Disable it and confirm.
- Trace shows *Delivered* but the user can't see it: rules, Focused Inbox, junk, or a shared mailbox view.
- Trace shows *Quarantined* or *Failed*: route to the messaging or security team with the trace details.
- An inbox rule forwarding to an external address the user didn't create is a **security incident** (possible compromised account), not a mail problem.

## 6. Safe remediation

Disable the add-in, repair or rebuild the profile with the user's agreement, release a quarantined message only if policy allows the service desk to do so.

## 7. When to escalate

Unknown forwarding rules, transport rule changes, connector problems, quarantine release outside your role, quota increases needing licence changes, or many users affected.

## 8. Document the resolution

Record client vs service split, trace result (message ID, not message content), and the fix. Avoid pasting message bodies into the ticket.
