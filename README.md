# Before updating a Mac with a management history

If the Mac already starts and you can sign in, use **[check-update.sh](check-update.sh)**. It reports local status without changing the Mac. Neither setup script is an updater. Running setup again can change accounts and files on disk.

## Check the running Mac

Download [check-update.sh](https://github.com/nVitius/bypass-mdm/raw/refs/heads/main/check-update.sh) and review it. In a normal Terminal window, run the following command from the folder where you saved it.

```bash
/bin/bash ./check-update.sh
```

No administrator privileges or passwords are needed. Add `--demo` to see a simulated report without querying the Mac. The script only uses tools included with macOS. It does not request enrollment, unlock disks, install updates, write a report file or send results to a server.

| Report field | How to use it |
| --- | --- |
| macOS and chip family | Check [hardware compatibility](https://support.apple.com/en-us/127255). Software Update shows compatible releases. |
| MDM enrollment | The locally reported management status. If it says Yes, review the installed profiles in [System Settings → General → Device Management](https://support.apple.com/guide/mac-help/mh35474/mac). |
| Enrolled via DEP | Whether macOS reports enrollment through the Device Enrollment Program, now called Automated Device Enrollment. Even two No results cannot establish that an organization released the serial number. |
| FileVault | If enabled, make sure you control a recovery method independent of any organization. The check cannot verify a recovery key. |
| APFS volume group | Matched means the mounted System and Data volumes report the same group ID. It says nothing about management or disk health. For a mismatch, review the volumes in Disk Utility. |

**Unknown** means the information was unavailable or could not be interpreted. A completed report exits with status 0 even with unknown results. It never gives an all-clear to upgrade.

## Protect access before an update

1. Make a [Time Machine backup](https://support.apple.com/en-us/104984) on storage you control. Test restoring a personal file and keep the backup password available away from the Mac.
2. Review Users & Groups for a temporary administrator left by earlier setup. If it still uses a published default password, secure it. Verify your personal administrator and disk recovery access before removing accounts.
3. Verify whether the Mac is still registered to an organization. A manually installed profile alone does not establish this. Apple documents [full-screen enrollment on macOS 14 and later](https://support.apple.com/guide/deployment/dep73069dd57/web) for registered Macs that missed enrollment during initial setup. No local check predicts whether an update will display a prompt.
4. If the organization still has the Mac in Apple Business, request unenrollment without a wipe and confirmation of **Released** status. [Apple's release guide](https://support.apple.com/guide/business/axmec4d28461/web) describes the administrator action and the erase and restore step after release. Do not erase a working Mac to test its status. If you cannot reach an administrator, contact [Apple Business Support](https://support.apple.com/en-us/119895) or the original authorized reseller with proof of purchase. Keep the serial number private.

## About this fork

The [review of all 11 open pull requests](REVIEW.md) explains the selected safeguards and compatibility evidence. The legacy and v2 setup scripts still contain privileged, potentially destructive operations. They are retained for reference and are unsuitable for an existing installation. The read-only checker works on its own.

To run the tests as a regular user on macOS, use the following commands. They use simulated results and temporary directories. They never exercise the setup write path.

```bash
/bin/bash tests/test-update-check.sh
/bin/bash tests/test-setup-guards.sh
```

Based on [assafdori/bypass-mdm](https://github.com/assafdori/bypass-mdm). [MIT license](LICENSE).
