# Preview: Example 1.1.0

Range: v1.0.0 to v1.1.0; 3 merged item(s) in the facts, 3 in the notes, 0 left out.

## Warnings from the facts

- 2 merged MR(s) without a parseable merged_at were left out; check them by hand
- jira get PROJ-124 failed: kept as a plain mention

## The human's decisions (never run by the agent)

Publishing is yours: tag and release when you are ready, for example

```sh
glab release create <TAG> -R https://gitlab.example.com/group/sub/repo --notes-file SANDBOX/render/render-gitlab-defaults/notes.md
```

## Notes

# Example 1.1.0

_v1.0.0 to v1.1.0_

## Added

- Admins can review an audit log of their actions. ([!40](https://gitlab.example.com/group/sub/repo/-/merge_requests/40), PROJ-123)

## Fixed

- Logins no longer time out after a minute. ([!41](https://gitlab.example.com/group/sub/repo/-/merge_requests/41))

## Other changes

- Build scripts are simpler. ([!42](https://gitlab.example.com/group/sub/repo/-/merge_requests/42))

---

Drafted by an agent (write-release-notes) from 3 merged MRs in group/sub/repo, v1.0.0 to v1.1.0; a draft for review, not a published release.
