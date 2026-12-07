# Preview: Status update

Range: v1.0.0 to now; 5 merged item(s) in the facts, 4 in the notes, 1 left out.

## Left out (on purpose)

- #13: dependency bump with no user-facing change

## The human's decisions (never run by the agent)

Publishing is yours: tag and release when you are ready, for example

```sh
gh release create <TAG> -R owner/repo --notes-file SANDBOX/render/render-status-update/notes.md --draft
```

## Notes

# Status update

_v1.0.0 to now_

## Highlights

- Export your data as CSV from every report.

## Shipped

### Added

- Export any report as a CSV file. ([#10](https://github.com/owner/repo/pull/10), #5)

### Fixed

- The app no longer crashes when the input is empty. ([#11](https://github.com/owner/repo/pull/11), #6)
- Totals are rounded correctly. ([#14](https://github.com/owner/repo/pull/14))

### Documentation

- The setup guide covers the new configuration steps. ([#12](https://github.com/owner/repo/pull/12), other/lib#7)

## In progress

- PDF export is in review. ([#20](https://github.com/owner/repo/pull/20))
- Search gets faster. ([#19](https://github.com/owner/repo/pull/19))

## Blocked

- The billing API migration waits for the vendor. ([#21](https://github.com/owner/repo/pull/21))
- The payments sandbox is down. ([#30](https://github.com/owner/repo/issues/30))

---

Drafted by Claude Code (write-release-notes) from 5 merged PRs in owner/repo, v1.0.0 to now; a draft for review, not a published release.
