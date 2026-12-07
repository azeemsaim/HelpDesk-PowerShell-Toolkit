# Onboarding and offboarding

Evidence: **reference procedure** checklists. They are written as a generic example, not copied from any employer process. Order and responsibilities vary by organisation; HR and the line manager own the request.

## 1. Reported problem

"New starter on Monday needs a laptop and access," or "Contractor finishes Friday at 5 pm."

## 2. Information to collect

- An **approved request** from HR or the manager: name, start or end date and time, role, manager, location, licence type.
- For a role-based access model, the role template. Avoid "copy permissions from Alex", which spreads excessive access.
- For leavers: any legal hold, mailbox delegation, or data handover requirements.

## 3. Isolate risks

Onboarding risk is too much access too early, or a device not ready on day one. Offboarding risk is access that remains after the person leaves, especially in cloud apps, shared accounts and personal devices.

## 4. Checklists

**Onboarding**

- [ ] Account created from the approved request, with role-based group membership.
- [ ] Licence assigned through the group, if group-based licensing is used.
- [ ] Device assigned to the user and registered for Autopilot. Check readiness with `Get-DeviceJoinDiagnostics` after first sign-in.
- [ ] MFA registration path explained, ideally using a Temporary Access Pass issued after identity verification.
- [ ] Welcome note with the service desk contact and how to verify the service desk is genuine (anti-phishing).

**Offboarding (at the agreed time)**

- [ ] Block sign-in and **revoke sessions** (disabling the account alone does not end existing sessions immediately).
- [ ] Reset password, remove MFA methods and remove from groups, roles, distribution lists and shared mailboxes.
- [ ] Convert the mailbox or set up delegation and forwarding **only as approved**, and time-limit it.
- [ ] Wipe or retire the device through Intune. Collect hardware.
- [ ] Rotate shared credentials the person knew. Review third-party SaaS accounts not connected to SSO.
- [ ] Remove the licence after the data retention step.

## 5. Interpret

A checklist item that can't be completed is a finding, not a skip. Record why, for example "SaaS app not covered by SSO, owner notified".

## 6. Safe remediation

Follow the approved request exactly. Get approval for exceptions (early access, extended mailbox access) in writing.

## 7. When to escalate

No approval, privileged or admin accounts, legal hold, or a hostile departure (coordinate timing with HR and security).

## 8. Document

Link the approval, list completed items with timestamps, and record exceptions with owners.
