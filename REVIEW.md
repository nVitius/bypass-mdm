# Upstream review · December 19, 2026

Reviewed the 11 open pull requests against [upstream main at fc91fec](https://github.com/assafdori/bypass-mdm/tree/fc91fec59eabf4fdda67599cde7caeb375ca47d0). The fork adapts selected safeguards. No entire pull request was merged.

## What the update reports show

Apple lists [Tahoe 26.7.4 and Golden Gate 27.3](https://support.apple.com/en-us/100100) as of this review. [macOS 27 requires Apple silicon](https://support.apple.com/en-us/127255). The latest compatible release can change.

- In [issue #202](https://github.com/assafdori/bypass-mdm/issues/202), several users reported successful upgrades from 26.6.x to 27.0. One also saw an enrollment reminder after signing in.
- The [27.3 report in issue #232](https://github.com/assafdori/bypass-mdm/issues/232#issuecomment-7820722150) describes a 27.2.1 to 27.3 update.
- None of the reviewed PRs establish that a Mac running early Tahoe will keep access after updating to either release. A successful boot cannot establish that an organization released the device.

## Decisions by pull request

| Upstream PR and reviewed revision | Decision |
| --- | --- |
| [#174](https://github.com/assafdori/bypass-mdm/pull/174) · `5365994` | Adapted APFS group comparison, review before writing, and tests for mismatched volumes. The standalone check has a simulated demo. Excluded external installation support and the preview that shows passwords. The author reports testing on 26.5.1. |
| [#170](https://github.com/assafdori/bypass-mdm/pull/170) · `6ea013e` | Adopted the rule against reusing existing accounts. Setup stops if an ordinary user, occupied home or unreadable account database is found. The proposed v3 changes extend beyond account protection. The author cites 26.5.1. |
| [#144](https://github.com/assafdori/bypass-mdm/pull/144) · `fc1ba3b` | Kept v2 diagnostics on standard error. Omitted automatic disk mounting and passphrase handling. The proposed unlock action puts a secret in a process argument. |
| [#173](https://github.com/assafdori/bypass-mdm/pull/173) · `89d4126` | Excluded. The optional account replacement can recursively delete a home directory. The included backup does not cover personal files. |
| [#177](https://github.com/assafdori/bypass-mdm/pull/177) · `01e23fb` and [#178](https://github.com/assafdori/bypass-mdm/pull/178) · `a1d81d6` | Excluded cross-account file deletion and disk unlock handling. Checking FileVault status requires neither. |
| [#213](https://github.com/assafdori/bypass-mdm/pull/213) · `8b23573` | Excluded disk unlocking and additional file deletion. Testing the disk lookup on 27.2 does not establish upgrade compatibility. |
| [#229](https://github.com/assafdori/bypass-mdm/pull/229) · `c5a8a39` | Excluded additional network blocking. It cannot change server-side registration. |
| [#74](https://github.com/assafdori/bypass-mdm/pull/74) · `2d8bbe4` | Excluded the dual-boot workflow. It targets a separate installation. |
| [#49](https://github.com/assafdori/bypass-mdm/pull/49) · `2d5ad77` and [#26](https://github.com/assafdori/bypass-mdm/pull/26) · `d7a701e` | Excluded silent reuse of existing home directories and manual volume-name overrides. Both changes apply to the legacy script. |

## Test scope

The tests use Bash, fixture plists, mock commands and temporary directories. They cover unavailable status, inconsistent enrollment output, redaction, APFS mismatches, changed mount identities and account collisions. They do not exercise a real upgrade, Recovery, account creation, disk unlocking or enrollment. Setup operations can still fail partway through and have no automatic rollback.
