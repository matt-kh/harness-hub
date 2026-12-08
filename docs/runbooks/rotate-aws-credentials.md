# Runbook: rotate AWS credentials

Where they live: `~/.aws/` — `config` (profiles, SSO settings), `sso/cache/` (short-lived SSO
tokens) and, only if you use long-lived keys, `credentials`. The AWS CLI writes them
(`aws configure sso`, `aws sso login`); the hub never reads them, and `awsx` never opens a
file there. Never paste a key into a chat, a command line or a file you commit.

## SSO profiles (recommended)

Nothing to rotate by hand: the tokens expire on their own.

1. When `awsx whoami` says `not logged in` or `Token has expired`, run
   `aws sso login --profile <profile>` yourself.
2. To end a session early (a lost laptop, a shared screen), run `aws sso logout` and revoke the
   session in IAM Identity Center (*Users → <you> → Active sessions*).
3. Verify: `awsx whoami --profile <profile>` shows the expected account.

## Long-lived access keys (avoid)

1. Prefer moving the profile to SSO (`aws configure sso`) and deleting the key.
2. If a key must stay, create the new key in the IAM console (*Users → <you> → Security
   credentials → Create access key*). Then write it with `aws configure --profile <profile>`
   in your own terminal (it prompts; the key never enters your shell history).
3. Check `awsx whoami --profile <profile>`, then deactivate and delete the old key in the same
   console page.

If one command answers `AccessDenied` while `awsx whoami` works, the credentials are fine and
the role lacks that permission: do not rotate for that.

Verify: `harness doctor` shows the `aws-cli` and `aws-identity` checks PASS.
