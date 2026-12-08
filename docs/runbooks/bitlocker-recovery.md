# BitLocker recovery prompt

Evidence: `Get-BitLockerSummary` is tested with mocked provider data, including a check that recovery passwords never appear in output. It has not been run on a BitLocker-protected machine from this portfolio. Key retrieval steps are a **reference procedure**.

## 1. Reported problem

"After this morning's update my laptop shows a blue screen asking for a BitLocker recovery key."

## 2. Information to collect

- The **Key ID** (first 8 characters) shown on the recovery screen. It identifies which key is needed.
- The device name or asset tag, and what changed: firmware or BIOS update, docking station, TPM reset, hardware repair.
- Proof of identity under the organisation's verification process **before** any key is read out.

## 3. Isolate the cause

A recovery prompt means the TPM no longer trusts the boot measurements. Common triggers are firmware updates applied without suspending BitLocker, boot order changes, booting with a USB device attached, or a motherboard or TPM replacement. If several devices of the same model prompt at once, suspect a firmware rollout and treat it as one incident.

## 4. Commands and tools

After the user has booted (elevated PowerShell):

```powershell
Import-Module ./HelpDeskToolkit.psd1
Get-BitLockerSummary | Format-List       # protection status, encryption state, protector types only
manage-bde -status C:                    # built-in alternative
```

Reference: the recovery key is retrieved from **Entra admin centre → Devices → [device] → BitLocker keys** or **Intune → Devices → [device] → Recovery keys**, or from AD if keys are escrowed there. Reading a key is normally logged and permission-restricted.

## 5. Interpret the results

| Output | Meaning |
| --- | --- |
| `ProtectionStatus: Off`, `VolumeStatus: FullyEncrypted` | The data is encrypted but the key is in the clear, so it isn't protected. Suspension (for example during a firmware update) is the usual cause but isn't confirmed by this output. Find out why. |
| `ProtectionStatus: Unknown` | Usually means the volume is locked. Unlock it before interpreting anything else. |
| `FullyDecrypted` on the OS volume | Not encrypted at all. This is a compliance problem, not a suspension. |
| No `RecoveryPassword` in `KeyProtectorTypes` | There is no recovery password protector, so escrow cannot be assumed. Fix this before the next incident. |
| No `Tpm*` protector on the OS volume | The device is not using the TPM. That is unusual for managed laptops and should be raised with the endpoint team. |
| `EncryptionInProgress` | Normal after enrolment. Protection may stay Off until it completes, so keep the device on power. |
| `DecryptionInProgress` | Someone is decrypting the volume. Confirm that was an approved change. |

## 6. Safe remediation

- Read the key **only** after identity verification and only through the approved channel. Never send it by email or chat.
- After a planned firmware update, confirm that protection has resumed (`Get-BitLockerSummary` should show `On`).
- Recommend key rotation after a key has been disclosed, if policy supports it.

## 7. When to escalate

No escrowed key found (data may be unrecoverable, so do not experiment), repeated prompts after each boot (TPM or firmware fault), or multiple devices affected.

## 8. Document the resolution

Record the trigger, that identity was verified and how, who retrieved the key, and the post-fix protection status. **Never record the recovery key in the ticket.**
