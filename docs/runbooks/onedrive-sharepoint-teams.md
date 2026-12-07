# OneDrive, SharePoint and Teams access

Evidence: **reference procedure** only. No tenant was used.

## 1. Reported problem

"OneDrive has a red X and won't sync," or "I get *You need permission to access this item* on the team's SharePoint folder."

## 2. Information to collect

- The exact file or folder path and the error shown in the OneDrive activity centre.
- For access issues: the full URL, who shared it, and whether colleagues in the same team can open it.
- Whether the user recently changed role, team or name.

## 3. Isolate the cause

**Sync:** common causes are invalid characters, path length (the full decoded path must stay within 400 characters), files open or locked, storage full, or a sign-in problem (see [sign-in runbook](sign-in-mfa-conditional-access.md)).

**Access:** decide whether the user *should* have access. Access to a team's files usually comes from Microsoft 365 group or Teams membership, not individual sharing. If colleagues can open it, compare group memberships.

## 4. Commands and tools

Reference:

- OneDrive client: *Help & Settings → View sync problems*. A reset can be done with `%localappdata%\Microsoft\OneDrive\onedrive.exe /reset` and then restarting OneDrive. Warn the user first that the resync can take time.
- SharePoint: **Site → Settings → Site permissions** and *Advanced permissions → Check permissions* for the user.
- Teams: confirm the user is a member of the team and, for private channels, of that channel.

## 5. Interpret the results

- A single file with an invalid name or very deep path: rename or move it.
- The user isn't in the team or group: it's an **access request**, not a fault. Route it to the data owner for approval.
- *Check permissions* shows access but the user still gets denied: sign-in or cached credentials, or a Conditional Access session restriction on unmanaged devices.

## 6. Safe remediation

Fix naming and path issues, restart or reset the client, and add a member **only with owner approval**. Avoid "share with everyone" links as a shortcut.

## 7. When to escalate

Permission changes the service desk isn't authorised to make, sensitivity-labelled content, external sharing requests, and suspected data loss (check the recycle bin and version history first and record what you saw).

## 8. Document the resolution

Record the path (not file contents), the cause category (naming, path, quota, membership, sign-in), the approver for any access change, and verification.
