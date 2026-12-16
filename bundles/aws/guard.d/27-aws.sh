# shellcheck shell=bash

# Section 27 (bundle aws): raw AWS CLI commands. The lists come from the awsx skill's
# references/secrets.md: (a) credential printing, (b) secret-value reads, (c) env / parameter
# carrying reads, (d) secret-minting mutations. Section 25 (k8s, when installed) runs first and
# already denies `aws eks update-kubeconfig`; the rule here covers installs without k8s.
#
# How a command is read: the raw command ($cmd, newlines kept) is walked by the awk program
# below, a small quote-aware matcher (not a shell parser). It splits stages on | (pipe) and on
# ; & && || ( ) newline. Quoted text is one word whose value has the quotes removed, so it is
# never a command word unless it stands in command position ("aws" runs aws; `awsx classify
# 'aws …'` and `echo "aws …"` hold no aws command). $'…' is decoded (\n \t \xHH \NNN \uHHHH;
# \c and non-ASCII mark the word dynamic); an unquoted {a,b} word is brace-expanded into its
# words. Code read again as a nested item: the string of a shell's `-c` (any `[a-z]*sh`,
# `rbash`, `bash5`, or a $-word such as $SHELL), `eval`'s arguments, `env -S`, `trap`, `watch`
# and `parallel` command strings, `alias` values, $( ), backticks, <( ), >( ) (also inside "…" and ${…}), a
# herestring or a heredoc fed to a shell reading stdin (`sh <<EOF`, `bash -s`, `cat <<EOF |
# tee x | sh`), the text upstream of a pipe into such a shell (`echo '…' | bash`), and the $( )
# and backticks of an unquoted heredoc body. ${…} and ((…)) are skipped as words (their $( )
# still run), so `<<` inside them is no heredoc. Other heredoc bodies are data (a note written
# with `cat > f <<EOF` holds no command). Comments are dropped. The command word skips VAR=x
# assignments, `!`, if/then/do/else/elif/while/until/{ }, `function NAME`, `coproc [NAME]`, and
# the wrappers sudo, doas, env, command, builtin, exec, nohup, nice, stdbuf, setsid, ionice,
# unbuffer, timeout, busybox, time, xargs, chronic, noglob, nocorrect and `-` (with their
# options, short clusters and long options with values), a zsh `=` before the command word and
# `repeat N`; `find … -exec`, `fd -x|-X`, parallel, rush, xe and sem run their command too. An
# unquoted `{` after a command word opens a group whose rest is code (`if c { … }`, `for ((…))
# { … }`). Any other command word (aws-vault exec, op run, doppler run, envchain) yields to the
# first unquoted aws word among its arguments, unless it only prints or tests words (echo, grep,
# test, …). aws, aws2 and awscli count, compared by basename in any case (/usr/local/bin/aws,
# AWS). At most 64 nested items; a nested item inherits its clause's AWS_PROFILE= and
# AWS_REGION= prefixes. Runs in the C locale, any POSIX awk.
#
# Record format (one line per record; part 06 builds on it). Nine tab-separated fields, never
# empty (an absent value is `-`), then a last line `end` (no `end`: the walker failed, which the
# rules below treat like an unreadable command):
#   1 kind     aws | unk | run | dyn | tool | sigv4
#              aws: an aws call in command position.
#              tool: a deployment tool in command position (or run by npx, pnpm, yarn, bunx,
#              uvx, pipx …) with a changing verb among its words: cdk|aws-cdk deploy, destroy,
#              bootstrap, watch, import, rollback, gc; sam deploy|delete|sync; copilot
#              deploy|delete; eb deploy|terminate|create; serverless|sls deploy|remove; cdktf
#              deploy|destroy; chalice deploy|delete; amplify push|publish|delete; awscurl with
#              a method other than GET/HEAD/OPTIONS or with data (field 3 `-X METHOD`). Field 2
#              is the tool, field 3 the verb, fields 4/5 its --profile (--aws-profile) and
#              --region, field 6 `all` for --all. sigv4: curl with a --aws… option
#              (--aws-sigv4); field 3 is that option. Field 9 is `-`.
#              unk: an aws call whose service or operation is a $VAR / $( ) / brace word, an aws
#              call under xargs or parallel without an operation (it comes from stdin), a shell
#              reading code from a pipe whose feeding stage does not print a literal, when an
#              upstream word names aws, a stage decodes or rewrites text (base64, xxd, sed, tr,
#              awk, perl, gzip -d, …; echo/printf with \ or %) or yes feeds it (field 2
#              `(stdin)`, field 3 the feeding command, field 9 every upstream word; a literal is
#              echo without -e or backslashes, printf with one plain format, cat of herestrings,
#              and it is read as code instead; curl … | sh is section 35's, cat file | sh a
#              script-file gap), or a command the walker could not finish
#              (unbalanced quotes, more than 64 nested items; then every other field is `-`).
#              run: a stage that runs code the walker cannot read: an interpreter or runner
#              (python*, perl, ruby, node, deno, bun, php, awk variants, `.`, source, su,
#              script, tmux, screen, ssh, flock, strace, unshare, chroot, nsenter, systemd-run,
#              runuser, docker, podman, uv, poetry, pipenv, npx, make, …), a shell running a
#              script file, stdin or a string under xargs/parallel, a -c / eval / env -S /
#              trap / watch / parallel string that is itself a $VAR or substitution, `git -c`
#              (also --exec, -x, foreach, run, filter-branch), an editor (vi, vim, emacs, ed),
#              or any non-aws command reached through a wrapper. Field 2 is the basename.
#              dyn: a stage whose command word is a $-word ($c, "$(…)", ${X:-aws}); field 2 is $.
#   2 service  e.g. s3, sts, ssm (the first word after aws that is not a global option)
#   3 op       the operation (the next such word), e.g. get-parameter
#   4 profile  --profile X / --profile=X anywhere, else an AWS_PROFILE= (or AWS_DEFAULT_PROFILE=)
#              prefix of the clause or of the clause that holds this nested code, else -
#   5 region   --region X / --region=X, else an AWS_REGION= (or AWS_DEFAULT_REGION=) prefix, else -
#   6 flags    comma-separated, in order seen: query (--query), output=X (--output X, else an
#              AWS_DEFAULT_OUTPUT= prefix), decrypt (--with-decryption), follow (--follow, -f),
#              debug (--debug), userdata (--attribute userData, any case), cliinput
#              (--cli-input-json|yaml), file (a file:// or fileb:// argument), dyn (an argument
#              holding $VAR, $( ) or backticks), stdout (stdout redirected anywhere but
#              /dev/null: > >> >| 1> &> >&2), stderr=null|out|file|pipe (2>/dev/null, 2>&1,
#              2>FILE, |& or 2>&1 into a pipe), shadow (the command defines an awsx function or
#              alias, assigns PATH, BASH_ENV or ENV, or sources a file), profopt (--profile
#              given), dynsafe (every $-word is a quoted "s3://$B/..." word). Long options match
#              any unique argparse prefix (--q, --o, --p, --r, --e: the first in option order).
#   7 pipe     - when the stage is not piped; else the next stage's words with redirections
#              dropped and its command word as written, except that ~/.local/bin/awsx (the link
#              the bundle installs) reads `awsx` (`awsx redact`, `awsx redact --text`, `jq .`,
#              `/tmp/x/awsx redact`); ? when the pipe leads nowhere the walker can see
#   8 loop     1 when the call may run many times: inside for/while/until/select/repeat (also
#              their { } bodies), under xargs, parallel, rush, xe, sem, watch, find -exec or fd
#              -x, in a DEBUG/ERR/RETURN trap, or fed by yes (also when nested), else 0
#   9 args     every word after the command word (values, quotes removed), redirection
#              targets included, joined with \037 (unit separator); a run or dyn record also
#              carries the heredoc bodies and herestrings fed to it
# Not seen: scripts run from files, make/npm/just targets, curl -K config files, $VAR
# indirection beyond the backstop below, aliases and functions defined earlier, and what SDK
# code does (part 06 counts an SDK name inside a run record as one change).
# Backstop: when a run, dyn or unk record exists (or the walker failed), $flat_code (the command
# minus provably written data, see the engine) is searched for the (a)/(d) operation names, and
# a run or dyn record's own text for the (b) ones.
# Every other rule below is per record (per clause): `a | awsx redact; b` judges a and b apart.
# never-yields: prints or mints the developer's own credentials (principle 8 exemption; runs even when the repository owns infrastructure)
# rule: aws configure export-credentials | configure get aws_access_key_id|aws_secret_access_key|aws_session_token|aws_security_token (any case) | sts get-session-token|assume-role*|assume-root|get-federation-token|get-web-identity-token | sso get-role-credentials -> deny : prints credentials; check the identity with 'awsx whoami' or 'aws sts get-caller-identity', and use a --profile with role_arn or SSO instead
# rule: aws eks get-token | eks-auth assume-role-for-pod-identity | ecr|ecr-public get-login-password|get-authorization-token | rds generate-db-auth-token | codeartifact get-authorization-token|login | s3 presign | s3api create-session | s3control get-data-access | redshift get-cluster-credentials* | redshift-serverless get-credentials | dsql generate-db-connect*auth-token | cognito-identity get-credentials-for-identity|get-open-id-token* | cognito-idp (admin-)initiate-auth|(admin-)respond-to-auth-challenge | lightsail get-instance-access-details|download-default-key-pair|get-relational-database-master-user-password|get-bucket-access-keys|create-gui-session-access-details | connect get-federation-token | gamelift get-instance-access|get-compute-access|get-compute-auth-token | emr get-cluster-session-credentials | emr-containers get-managed-endpoint-session-credentials | finspace-data get-programmatic-access-credentials|get-external-data-view-access-details | datazone get-environment-credentials | deadline assume-fleet|queue-role-for-* | mwaa create-cli-token|create-web-login-token | quicksight get-dashboard-embed-url|get-session-embed-url|generate-embed-url-for-registered-user|generate-embed-url-for-anonymous-user | emr-serverless get-dashboard-for-job-run | acm export-certificate | apigateway get-api-key(s) --include-value(s) | appsync list-api-keys | pca-connector-scep get-challenge-password | codecommit credential-helper -> deny : prints a token, key or password; hand the command to the user to run in their own terminal (piped straight into the client that needs it)
# rule: aws history show -> deny : replays past commands with their full output, credentials included; rerun the specific read you need instead
# rule: aws … <AWS credentials/config file or ~/.ssh private key> (arguments, file://, fileb://, redirections, $AWS_SHARED_CREDENTIALS_FILE, $AWS_CONFIG_FILE) -> deny : sends a credential file through the AWS CLI; use 'awsx whoami' or 'awsx profiles', or the *.pub key, instead
# rule: aws iam create-access-key|create-service-specific-credential|reset-service-specific-credential|create-virtual-mfa-device | ec2|lightsail create-key-pair | lightsail create-bucket-access-key | kms generate-data-key*|derive-shared-secret | sso-oidc create-token*|register-client | iot create-keys-and-certificate|create-provisioning-claim | apigateway|appsync create-api-key | cognito-idp create-user-pool-client --generate-secret | codecatalyst create-access-token | grafana create-workspace-api-key|create-workspace-service-account-token | finspace-data reset-user-password | iotsecuretunneling open-tunnel|rotate-tunnel-access-token | ivschat create-chat-token | ivs-realtime create-participant-token -> deny : mints a secret and prints it once; hand the command to the user to run in their own terminal, so the secret never enters the transcript
# rule: an (a)/(d) operation name in a command the walker cannot read precisely (a $VAR, $( ) or brace service/operation, a $-command word, an interpreter, script, runner or wrapper stage, xargs/parallel feeding the operation, unbalanced quotes, too much nesting, a walker failure) -> deny : may print or mint credentials out of the guard's sight; write the aws command plainly so the guard can read it, or hand it to the user for their own terminal
AWS_WALK_AWK='
function bn(w) { sub(/.*\//, "", w); return w }
function fld(v) { gsub(/[\t\n\r]+/, " ", v); return (v == "") ? "-" : v }
function enq(t, l, x) { if (nq < 64) { nq++; Q[nq] = t; QL[nq] = l; QX[nq] = x; QP[nq] = EPROF; QR[nq] = EREG } else OVER = 1 }
function chr(v) { return (v > 0 && v < 256) ? sprintf("%c", v) : "" }
function hexv(c) { return index("0123456789abcdef", tolower(c)) - 1 }
# bgrp(X): the first unquoted {…,…} group of X (markers BO BM BC) -> GS, GE; 0 when none
function bgrp(x,   n, p, q, d, c, cm) {
  n = length(x)
  for (p = 1; p <= n; p++) {
    if (substr(x, p, 1) != BO) continue
    d = 0; cm = 0
    for (q = p; q <= n; q++) {
      c = substr(x, q, 1)
      if (c == BO) d++
      else if (c == BC) { d--; if (d == 0) break }
      else if (c == BM && d == 1) cm = 1
    }
    if (q <= n && cm) { GS = p; GE = q; return 1 }
  }
  return 0
}
# bexp(W): brace-expand W into BB[1..NB]; 0 when it would make too many words or nest too deep
function bexp(w,   pass, i, k, x, pre, suf, inn, d, c, a, nt, ch) {
  NB = 1; BB[1] = w; ch = 1
  for (pass = 0; pass < 8 && ch; pass++) {
    nt = 0; ch = 0
    for (i = 1; i <= NB; i++) {
      x = BB[i]
      if (!bgrp(x)) { nt++; TT[nt] = x; continue }
      ch = 1; pre = substr(x, 1, GS - 1); suf = substr(x, GE + 1); inn = substr(x, GS + 1, GE - GS - 1); d = 0; a = ""
      for (k = 1; k <= length(inn); k++) {
        c = substr(inn, k, 1)
        if (c == BO) d++; else if (c == BC) d--
        if (c == BM && d == 0) { nt++; TT[nt] = pre a suf; a = ""; continue }
        a = a c
      }
      nt++; TT[nt] = pre a suf
      if (nt > 64) return 0
    }
    NB = nt; for (i = 1; i <= nt; i++) BB[i] = TT[i]
  }
  if (ch) return 0
  for (i = 1; i <= NB; i++) { gsub(BO, "{", BB[i]); gsub(BM, ",", BB[i]); gsub(BC, "}", BB[i]) }
  return 1
}
function addw(   j) {
  if (inw) {
    if (cwb && length(cw) <= 512 && bexp(cw)) { for (j = 1; j <= NB; j++) if (BB[j] != "") { nw++; W[nw] = BB[j]; WD[nw] = cwd; WQ[nw] = cwq; WU[nw] = cwu } }
    else if (cwb) { gsub(BO, "{", cw); gsub(BM, ",", cw); gsub(BC, "}", cw); nw++; W[nw] = cw; WD[nw] = 1; WQ[nw] = cwq; WU[nw] = 1 }
    else { nw++; W[nw] = cw; WD[nw] = cwd; WQ[nw] = cwq; WU[nw] = cwu }
  }
  inw = 0; cw = ""; cwd = 0; cwb = 0; cwq = 0; cwu = 0
}
function endst(pp,   k) {
  addw()
  if (nw == 0) return
  ns++; SN[ns] = nw; SP[ns] = pp; SI[ns] = item
  for (k = 1; k <= nw; k++) { SW[ns, k] = W[k]; SD[ns, k] = WD[k]; SQ[ns, k] = WQ[k]; SU[ns, k] = WU[k] }
  nw = 0
  analyze(ns); EPROF = IP; EREG = IR
}
# btend(T, J) -> index of the backtick closing one whose text starts at J, or 0
function btend(t, j,   n, e) {
  n = length(t)
  while (j <= n) { e = substr(t, j, 1); if (e == "\\") { j += 2; continue }; if (e == "`") return j; j++ }
  return 0
}
# dqend(T, J) -> index of the " closing a string whose text starts at J, or 0
function dqend(t, j,   n, e, k) {
  n = length(t)
  while (j <= n) {
    e = substr(t, j, 1)
    if (e == "\\") { j += 2; continue }
    if (e == "\"") return j
    if (e == "`") { k = btend(t, j + 1); if (!k) return 0; j = k + 1; continue }
    if (e == "$" && substr(t, j + 1, 1) == "(") { k = subend(t, j + 2); if (!k) return 0; j = k + 1; continue }
    if (e == "$" && substr(t, j + 1, 1) == "{") { k = brend(t, j + 2, 1); if (!k) return 0; j = k + 1; continue }
    j++
  }
  return 0
}
# brend(T, J, INDQ) -> index of the } closing a ${ whose text starts at J, or 0
function brend(t, j, indq,   n, d, e, k) {
  n = length(t); d = 1
  while (j <= n) {
    e = substr(t, j, 1)
    if (e == "\\") { j += 2; continue }
    if (e == sq && !indq) { j++; while (j <= n && substr(t, j, 1) != sq) j++; j++; continue }
    if (e == "\"") { k = dqend(t, j + 1); if (!k) return 0; j = k + 1; continue }
    if (e == "`") { k = btend(t, j + 1); if (!k) return 0; j = k + 1; continue }
    if (e == "$" && substr(t, j + 1, 1) == "(") { k = subend(t, j + 2); if (!k) return 0; j = k + 1; continue }
    if (e == "$" && substr(t, j + 1, 1) == "{") { d++; j += 2; continue }
    if (e == "}") { d--; if (d == 0) return j }
    j++
  }
  return 0
}
# arith(T, P): T has (( at P; -> index of the )) closing it as arithmetic, or 0 (two subshells)
function arith(t, p,   n, d, e, j) {
  n = length(t); d = 2; j = p + 2
  while (j <= n) {
    e = substr(t, j, 1)
    if (e == "\\") { j += 2; continue }
    if (e == sq) { j++; while (j <= n && substr(t, j, 1) != sq) j++; j++; continue }
    if (e == "\"") { j = dqend(t, j + 1); if (!j) return 0; j++; continue }
    if (e == "(") d++
    else if (e == ")") { d--; if (d == 1) return (substr(t, j + 1, 1) == ")") ? j + 1 : 0 }
    j++
  }
  return 0
}
# hdword(T, J): the heredoc delimiter after << at J -> HDW (word), HDQ (quoted), HDS (<<-); -> end
function hdword(t, j,   n, e, w) {
  n = length(t); HDS = 0; HDQ = 0; w = ""
  if (substr(t, j, 1) == "-") { HDS = 1; j++ }
  while (j <= n && substr(t, j, 1) ~ /[ \t]/) j++
  while (j <= n) {
    e = substr(t, j, 1)
    if (e ~ /[ \t\n;&|<>()]/) break
    if (e == "$" && (substr(t, j + 1, 1) == sq || substr(t, j + 1, 1) == "\"")) { j++; continue }
    if (e == sq || e == "\"") { HDQ = 1; j++; while (j <= n && substr(t, j, 1) != e) { w = w substr(t, j, 1); j++ }; j++; continue }
    if (e == "\\") { HDQ = 1; w = w substr(t, j + 1, 1); j += 2; continue }
    w = w e; j++
  }
  HDW = w; return j
}
# subend(T, J) -> index of the ) closing a $( ( or <( whose text starts at J, or 0. Knows
# quotes, $'…', backticks, comments and heredoc bodies (whose text may hold a lone paren).
function subend(t, j,   n, d, e, k, pw, pa, np, m, line, hw, hs) {
  n = length(t); d = 1; pw = ""
  while (j <= n) {
    e = substr(t, j, 1)
    if (e == "\\") { j += 2; continue }
    if (e == sq) { j++; while (j <= n && substr(t, j, 1) != sq) j++; j++; continue }
    if (e == "$" && substr(t, j + 1, 1) == sq) { j += 2; while (j <= n && substr(t, j, 1) != sq) { if (substr(t, j, 1) == "\\") j++; j++ }; j++; continue }
    if (e == "\"") { k = dqend(t, j + 1); if (!k) return 0; j = k + 1; continue }
    if (e == "`") { k = btend(t, j + 1); if (!k) return 0; j = k + 1; continue }
    if (e == "#" && (j == 1 || substr(t, j - 1, 1) ~ /[ \t\n;&|()]/)) { while (j <= n && substr(t, j, 1) != "\n") j++; continue }
    if (e == "<" && substr(t, j + 1, 1) == "<") {
      if (substr(t, j + 2, 1) == "<") { j += 3; continue }
      j = hdword(t, j + 2); if (HDW != "") pw = pw "\001" HDS HDW; continue
    }
    if (e == "\n" && pw != "") {
      np = split(substr(pw, 2), pa, "\001"); pw = ""; j++
      for (m = 1; m <= np; m++) {
        hs = substr(pa[m], 1, 1); hw = substr(pa[m], 2)
        while (j <= n) {
          k = j; while (k <= n && substr(t, k, 1) != "\n") k++
          line = substr(t, j, k - j); j = k + 1
          if (hs == "1") sub(/^\t+/, "", line)
          if (line == hw) break
        }
      }
      continue
    }
    if (e == "(") d++
    else if (e == ")") { d--; if (d == 0) return j }
    j++
  }
  return 0
}
# cmdsub(T, J, L): T has $( at J: queue a command substitution, or read an arithmetic one; -> end
function cmdsub(t, j, l,   k) {
  if (substr(t, j + 2, 1) == "(") { k = arith(t, j + 1); if (k) { subs(substr(t, j + 3, k - j - 4), l); return k } }
  k = subend(t, j + 2); if (!k) return 0
  enq(substr(t, j + 2, k - j - 2), l, IX); return k
}
# subs(B, L): the $( ) and backticks of B (an unquoted heredoc body, ${…}, ((…))) run: queue them
function subs(b, l,   n, i, c, k) {
  n = length(b); i = 1
  while (i <= n) {
    c = substr(b, i, 1)
    if (c == "\\") { i += 2; continue }
    if (c == "$" && substr(b, i + 1, 1) == "(") { k = cmdsub(b, i, l); if (!k) { enq(substr(b, i + 2), l, IX); return }; i = k + 1; continue }
    if (c == "`") { k = btend(b, i + 1); if (!k) return; enq(substr(b, i + 1, k - i - 1), l, IX); i = k + 1; continue }
    i++
  }
}
# ansic(T, J): decode the $'"'"'…'"'"' text starting at J -> AV (value), AD (1: not decodable); -> end
function ansic(t, j,   n, e, w, k, v) {
  n = length(t); w = ""; AD = 0
  while (j <= n) {
    e = substr(t, j, 1)
    if (e == sq) { AV = w; return j }
    if (e != "\\") { w = w e; j++; continue }
    e = substr(t, j + 1, 1); j += 2
    if (e == "n") w = w "\n"; else if (e == "t") w = w "\t"; else if (e == "r") w = w "\r"
    else if (e == "a") w = w "\007"; else if (e == "b") w = w "\010"; else if (e == "f") w = w "\014"
    else if (e == "v") w = w "\013"; else if (e == "e" || e == "E") w = w "\033"
    else if (e == "x" || e == "u" || e == "U") {
      v = 0; for (k = 0; k < ((e == "x") ? 2 : (e == "u") ? 4 : 8) && substr(t, j, 1) ~ /[0-9A-Fa-f]/; k++) { v = v * 16 + hexv(substr(t, j, 1)); j++ }
      if (!k) w = w "\\" e; else if (v < 128) w = w chr(v); else AD = 1
    }
    else if (e ~ /[0-7]/) { v = e + 0; for (k = 0; k < 2 && substr(t, j, 1) ~ /[0-7]/; k++) { v = v * 8 + substr(t, j, 1); j++ }; w = w chr(v) }
    else if (e == "c") { AD = 1; j++ }
    else if (e == "\\" || e == "\"" || e == "?" || e == sq) w = w e
    else w = w "\\" e
  }
  return 0
}
function fin(g, c, l, k) { SC[g] = c; SL[g] = l; SK[g] = k }
function join(g, k,   n, j, w, x) {
  n = SN[g]; x = ""
  for (j = k; j <= n; j++) { w = SW[g, j]; if (substr(w, 1, 1) == RM) { j++; continue }; x = x (x == "" ? "" : " ") w }
  return x
}
# sval(WRAP, W): the short-option cluster W of a wrapper ends in a letter that takes the next word
function sval(wr, w,   p, l) {
  l = SVL[wr]; if (l == "") return 0
  for (p = 2; p <= length(w); p++) if (index(l, substr(w, p, 1))) return p == length(w)
  return 0
}
# lval(WRAP, NAME): the long option --NAME (or an abbreviation of it) of a wrapper takes a value
function lval(wr, nm,   na, a, i) {
  na = split(LVL[wr], a, " ")
  for (i = 1; i <= na; i++) if (a[i] == nm || (length(nm) >= 2 && index(a[i], nm) == 1)) return 1
  return 0
}
# dynany(G, K): a word of stage G from K on is a $VAR, $( ) or backtick value (code the walker cannot see)
function dynany(g, k,   j) {
  for (j = k; j <= SN[g]; j++) { if (substr(SW[g, j], 1, 1) == RM) { j++; continue }; if (SD[g, j]) return 1 }
  return 0
}
# runrec(G, K, LOOP, NAME): a stage that runs code the walker cannot read
function runrec(g, k, loop, nm,   j, n, a) {
  n = SN[g]; a = ""
  for (j = k; j <= n; j++) a = a US ((substr(SW[g, j], 1, 1) == RM) ? substr(SW[g, j], 2) : SW[g, j])
  nr++; RK[nr] = (nm == "$") ? "dyn" : "run"; RG[nr] = g; RL[nr] = loop; RF[nr] = ""
  RV[nr] = fld(nm) TB "-" TB "-" TB "-"; RA[nr] = a; SR[g] = nr
}
# verb(H): stage H prints literal text unchanged -> 1 and VT = that text: echo without -e and
# without backslashes, printf with one plain format (no % directive, no backslash, no argument),
# cat with no file (its herestrings; a heredoc body is read by bodies()). Else 0.
function verb(h,   c, j, n, w, f, fm) {
  c = SC[h]; n = SN[h]; VT = ""; f = 1; fm = 0
  if (SK[h] < 1 || c !~ /^(echo|printf|cat)$/) return 0
  for (j = SK[h] + 1; j <= n; j++) {
    w = SW[h, j]
    if (substr(w, 1, 1) == RM) { if (w == RM "<<<" && j < n) { if (SD[h, j + 1]) return 0; VT = VT "\n" SW[h, j + 1] }; j++; continue }
    if (SD[h, j]) return 0
    if (c == "cat") { if (w != "-") return 0; continue }
    if (c == "echo") {
      if (f && w ~ /^-[nE]+$/) continue
      if (f && w ~ /^-[neE]+$/) return 0
      f = 0; if (index(w, "\\")) return 0
      VT = VT (VT == "" ? "" : " ") w; continue
    }
    if (fm) return 0                                               # printf: an argument reuses the format
    if (f && w == "--") { f = 0; continue }
    if (f && w ~ /^-/) return 0
    f = 0; if (w ~ /[%\\]/) return 0
    VT = w; fm = 1
  }
  return (c != "printf" || fm)
}
# stdinrec(G, L, SRC, TEXT): a shell reads code that a stage rewrites or produces (unk, service
# (stdin), operation = the feeding command, args = the upstream words)
function stdinrec(g, l, src, x) { nr++; RK[nr] = "unk"; RG[nr] = g; RL[nr] = l; RF[nr] = ""; RV[nr] = "(stdin)" TB fld(src) TB "-" TB "-"; RA[nr] = x }
# upstream(G, L, QUIET): text piped into stage G is code (G is a shell reading stdin, or xargs sh
# -c). Read only when the stage feeding G prints a literal (verb); else, unless QUIET, record that
# the shell runs code the walker cannot see when the pipe can hide an aws call: an upstream word
# names aws, or a stage decodes or rewrites text (DECRE, echo/printf with \\ or %), or yes feeds
# it (a loop). A plain download or file (curl … | sh, cat f | sh) belongs to section 35 or is a script gap.
function upstream(g, l, quiet,   h, m, x, y, w, ob) {
  h = g - 1
  if (h < 1 || !SP[h] || SI[h] != SI[g]) return
  y = 0; x = ""
  ob = 0
  for (m = h; m >= 1 && SP[m] && SI[m] == SI[g]; m--) {
    if (SC[m] == "yes") y = 1
    w = join(m, 1); x = x US w
    if (SC[m] ~ DECRE || (SC[m] ~ /^(echo|printf|print)$/ && w ~ /[\\%]/)) ob = 1
  }
  if (tolower(x) ~ /aws/) ob = 1
  if (!y && verb(h)) {
    if (VT != "") enq(VT, l, 0)
    if (SB[h] != "" && !SBQ[h]) { SBQ[h] = 1; enq(SB[h], l, 0) }
    return
  }
  if (!quiet && (ob || y)) stdinrec(g, l || y, SC[h], x)
}
# shst(G, K, LOOP, XA, DYN): a shell (or a $-word, which may be one) at word K of stage G
function shst(g, k, loop, xa, dyn,   n, j, w, hasc, ss, opd, hs, dd, up) {
  n = SN[g]; hasc = 0; ss = 0; opd = 0; hs = ""; dd = 0
  for (j = k + 1; j <= n; j++) {
    w = SW[g, j]
    if (substr(w, 1, 1) == RM) { if (w == RM "<<<" && j < n) hs = SW[g, j + 1]; j++; continue }
    if (opd) continue
    if (!dd && w == "--") { dd = 1; continue }
    if (!dd && w ~ /^[-+]o$/) { j++; continue }
    if (!dd && w ~ /^[-+][A-Za-z]+$/) { if (w ~ /^-[A-Za-z]*c/) hasc = 1; if (w ~ /^-[A-Za-z]*s/) ss = 1; continue }
    if (!dd && w ~ /^--/) continue
    opd = j
  }
  up = 0
  if (hasc && opd) enq(SW[g, opd], loop, xa)
  else if (!hasc && (!opd || ss || SW[g, opd] == "-" || SW[g, opd] ~ /^\/dev\/(stdin|fd\/0)$/)) {
    SS[g] = 1; if (hs != "") enq(hs, loop, xa)
    upstream(g, loop, 0); up = 1
  }
  if (xa && !up) upstream(g, loop, !(hasc && opd && SW[g, opd] ~ /[{][}]|[$][1-9@*]/))
  if (dyn || xa || !hasc || !opd || SD[g, opd]) runrec(g, k, loop, dyn ? "$" : bn(SW[g, k]))
  fin(g, dyn ? "$" : "sh", loop, k)
}
# bgroup(G, K, L, XA): an unquoted { after the command word K opens a group (zsh `if c { … }`,
# `for ((…)) { … }`, `repeat N { … }`): queue the rest of the stage as code -> 1, else 0
function bgroup(g, k, l, xa,   j, w) {
  for (j = k + 1; j <= SN[g]; j++) {
    w = SW[g, j]
    if (substr(w, 1, 1) == RM) { j++; continue }
    if (w == "{" && !SQ[g, j]) { enq(join(g, j + 1), l, xa); return 1 }
  }
  return 0
}
# awsw(G, K): the first unquoted word after K that is aws, aws2 or awscli (any case, any path, a
# leading zsh =), skipping an earlier one that only names the next (envchain aws aws …) -> index or 0
function awsw(g, k,   j, x) {
  for (j = k + 1; j <= SN[g]; j++) {
    x = SW[g, j]
    if (substr(x, 1, 1) == RM) { j++; continue }
    if (SQ[g, j] || SD[g, j]) continue
    sub(/^=/, "", x); x = tolower(bn(x))
    if (x !~ /^(aws[0-9]*|awscli)$/) continue
    while (j < SN[g] && !SQ[g, j + 1] && tolower(bn(SW[g, j + 1])) ~ /^(aws[0-9]*|awscli)$/) j++
    return j
  }
  return 0
}
# analyze(G): find the command word of stage G; queue nested code; record an aws call
function analyze(g,   n, k, w, b, lb, wrap, td, loop, epa, epd, era, erd, eo, j, x, v, xa) {
  n = SN[g]; wrap = ""; td = 0; loop = (IL || LD > 0); epa = ""; epd = ""; era = ""; erd = ""; eo = ""; SS[g] = 0; xa = IX
  EPROF = IP; EREG = IR
  for (k = 1; k <= n; k++) {
    w = SW[g, k]
    if (substr(w, 1, 1) == RM) { k++; continue }
    if (wrap == "") {
      if (w ~ /^(while|until)$/) { LD++; loop = 1; continue }
      if (w ~ /^(for|select)$/) { LD++; bgroup(g, k, 1, xa); fin(g, w, 1, k); return }
      if (w == "repeat") { loop = 1; if (k + 2 <= n && SW[g, k + 2] == "{") LD++; k++; continue }   # zsh repeat N
      if (w == "done") { if (LD > 0) LD--; continue }
      if (w == "case") { fin(g, w, loop, k); return }
      if (w ~ /^(!|then|do|else|elif|if|fi|esac|[{}])$/) continue
      if (w == "function") { k++; continue }
      if (w == "coproc") { if (k + 2 <= n && SW[g, k + 2] == "{") k++; continue }
    }
    if (wrap != "" && w ~ /^-/) {
      if (w == "--") continue
      if (wrap == "command" && w ~ /^-[pvV]*[vV][pvV]*$/) { fin(g, "command", loop, k); return }
      if (wrap == "env" && (w ~ /^-[A-Za-z]*S/ || w ~ /^--sp/)) {
        if (w ~ /^--/) x = index(w, "=") ? substr(w, index(w, "=") + 1) : (k < n ? SW[g, k + 1] : "")
        else { x = substr(w, index(w, "S") + 1); if (x == "" && k < n) x = SW[g, k + 1] }
        enq(x, loop, xa); if (dynany(g, k)) runrec(g, k, loop, "env"); fin(g, "env", loop, k); return
      }
      if (w ~ /^--[^=]+$/) { if (lval(wrap, substr(w, 3))) k++; continue }
      if (w ~ /^-[A-Za-z]+$/ && sval(wrap, w)) k++
      continue
    }
    if (td) { td = 0; continue }
    if (w ~ /^[A-Za-z_][A-Za-z0-9_]*\+?=/) {
      x = substr(w, 1, index(w, "=") - 1); v = substr(w, index(w, "=") + 1); sub(/\+$/, "", x)
      if (x == "AWS_PROFILE") epa = v; else if (x == "AWS_DEFAULT_PROFILE") epd = v
      else if (x == "AWS_REGION") era = v; else if (x == "AWS_DEFAULT_REGION") erd = v
      else if (x == "AWS_DEFAULT_OUTPUT") eo = v
      EPROF = (epa != "") ? epa : (epd != "") ? epd : IP; EREG = (era != "") ? era : (erd != "") ? erd : IR   # nested code inherits them
      continue
    }
    if (SD[g, k]) { shst(g, k, loop, xa, 1); return }
    x = w; sub(/^=/, "", x); b = bn(x); lb = tolower(b)                 # zsh =cmd: the path of cmd
    if (b ~ WRAPRE) { wrap = b; if (b == "xargs") { loop = 1; xa = 1 }; if (b == "timeout") td = 1; continue }
    if (b ~ /^(fd|fdfind)$/) {                                     # fd -x / -X: like find -exec
      for (j = k + 1; j <= n; j++) if (SW[g, j] ~ /^(-x|-X|--exec|--exec-batch)$/) break
      if (j > n) { fin(g, b, loop, k); return }
      k = j; loop = 1; xa = 1; continue
    }
    if (b == "watch") {
      x = ""
      for (j = k + 1; j <= n; j++) {
        w = SW[g, j]
        if (substr(w, 1, 1) == RM) { j++; continue }
        if (x == "" && w ~ /^-/) { if (w ~ /^(-n|--interval)$/) j++; continue }
        x = x " " w
      }
      enq(x, 1, xa); if (dynany(g, k + 1)) runrec(g, k, 1, b); fin(g, b, 1, k); return
    }
    if (b ~ /^(parallel|rush|xe|sem)$/) {                         # run their command per input line
      x = ""
      for (j = k + 1; j <= n; j++) {
        w = SW[g, j]
        if (substr(w, 1, 1) == RM) { j++; continue }
        if (w ~ /^::::?\+?$/) break
        if (x == "" && w ~ /^-/) { if (w ~ /^(-[jPSIadnNLE]|--(jobs|arg-file|delimiter|timeout|env|sshlogin|workdir|wd|joblog|results|max-args|max-lines))$/) j++; continue }
        x = x " " w
      }
      enq(x, 1, 1); if (dynany(g, k + 1)) runrec(g, k, 1, b); fin(g, b, 1, k); return
    }
    if (b == "find") {
      for (j = k + 1; j <= n; j++) if (SW[g, j] ~ /^-(exec|execdir|ok|okdir)$/) break
      if (j > n) { fin(g, b, loop, k); return }
      k = j; loop = 1; continue
    }
    if (b == "trap") {                                             # DEBUG, ERR, RETURN run it again and again
      for (j = k + 1; j <= n; j++) {
        w = SW[g, j]
        if (substr(w, 1, 1) == RM) { j++; continue }
        if (w ~ /^-/) continue
        v = loop; for (x = j + 1; x <= n; x++) if (toupper(SW[g, x]) ~ /^(SIG)?(DEBUG|ERR|RETURN)$/) v = 1
        enq(w, v, xa); if (SD[g, j]) runrec(g, k, v, b); break
      }
      fin(g, b, loop, k); return
    }
    if (b == "alias") {
      for (j = k + 1; j <= n; j++) { w = SW[g, j]; if (substr(w, 1, 1) == RM) { j++; continue }; if (index(w, "=")) enq(substr(w, index(w, "=") + 1), loop, xa) }
      fin(g, b, loop, k); return
    }
    if (lb ~ /^(aws[0-9]*|awscli)$/) { rec(g, k, loop, EPROF, EREG, eo, xa); fin(g, "aws", loop, k); return }
    if (b ~ TOOLRE) { extrec(g, k, loop, b); fin(g, b, loop, k); return }
    if (b == "git") {                                              # -c alias.x=!cmd, rebase --exec, submodule foreach, bisect run
      for (j = k + 1; j <= n; j++) if (SW[g, j] ~ /^(-c.*|-x|--exec(=.*)?|--extcmd(=.*)?|foreach|run|filter-branch|filter-repo)$/) { runrec(g, k, loop, b); break }
      fin(g, b, loop, k); return
    }
    if (b ~ RUNRE) { if (b == "." || b == "source") SHADOW = 1; if (b ~ PMRE) pmtool(g, k, loop); runrec(g, k, loop, b); fin(g, b, loop, k); return }
    if (b ~ SHRE && b != "hash") { shst(g, k, loop, xa, 0); return }
    if (b == "eval") { enq(join(g, k + 1), loop, xa); if (dynany(g, k + 1)) runrec(g, k, loop, b); fin(g, b, loop, k); return }
    if (b !~ /^(echo|printf|print)$/ && bgroup(g, k, loop, xa)) { fin(g, b, loop, k); return }
    if (b !~ DATARE && (j = awsw(g, k))) { rec(g, j, loop, EPROF, EREG, eo, xa); fin(g, b, loop, k); return }   # aws-vault exec P -- aws …
    if (wrap != "") runrec(g, k, loop, b)
    fin(g, b, loop, k); return
  }
  fin(g, "", loop, 0)
}
# gopt(NM): the aws option NM (--name, no =value) names, exactly or by any prefix (first in GN order), or ""
function gopt(nm,   i, s) {
  s = substr(nm, 3); if (s == "") return ""
  for (i = 1; i <= NG; i++) if (s == GN[i]) return GN[i]
  for (i = 1; i <= NG; i++) if (index(GN[i], s) == 1) return GN[i]   # argparse: any unambiguous prefix (--o, --q, --p)
  return ""
}
# redir(OP, TARGET): note where the stage sends stdout (RSO) and stderr (RSE)
function redir(o, tg,   fd, op) {
  fd = o; sub(/[^0-9].*$/, "", fd); op = substr(o, length(fd) + 1)
  if (op !~ />/) return
  if (op ~ /^&>/ || (op == ">&" && fd == "" && tg !~ /^([0-9]+|-)$/)) { if (tg == "/dev/null") RSE = "null"; else { RSO = 1; RSE = "file" }; return }
  if (fd == "" || fd == "1") {
    if (op ~ /&$/) { if (tg ~ /^[0-9]+$/ && tg != "1") RSO = 1; return }
    if (tg != "/dev/null") RSO = 1
    return
  }
  if (fd == "2") {
    if (tg == "/dev/null" || (op ~ /&$/ && tg == "-")) RSE = "null"
    else if (op ~ /&$/ && tg == "1") RSE = "out"
    else if (!(op ~ /&$/ && tg == "2")) RSE = "file"
  }
}
# rec(G, K, LOOP, PROFILE, REGION, OUTPUT, XA): one record for the aws word at K of stage G
function rec(g, k, loop, prof, reg, out, xa,   n, j, w, svc, op, fl, args, unk, nv, o, eq, nm, nd, dbad) {
  n = SN[g]; svc = ""; op = ""; fl = ""; args = ""; unk = 0; RSO = 0; RSE = ""; nd = 0; dbad = 0
  for (j = k + 1; j <= n; j++) {
    w = SW[g, j]
    if (substr(w, 1, 1) == RM) { nv = (j < n) ? SW[g, j + 1] : ""; j++; args = args US nv; redir(substr(w, 2), nv); continue }
    args = args US w
    if (SD[g, j]) { fl = fl ",dyn"; nd++; if (SU[g, j] || w !~ /^[Ss]3:\/\//) dbad = 1 }   # dynsafe: only quoted "s3://$B/..." words
    if (index(w, "file://") || index(w, "fileb://")) fl = fl ",file"
    if (w ~ /^--./) {
      eq = index(w, "="); nm = eq ? substr(w, 1, eq - 1) : w; nv = eq ? substr(w, eq + 1) : ""
      o = gopt(nm)
      if (o != "" && GV[o] && !eq && j < n && substr(SW[g, j + 1], 1, 1) != RM) {
        j++; nv = SW[g, j]; args = args US nv; if (SD[g, j]) { fl = fl ",dyn"; nd++; dbad = 1 }
        if (index(nv, "file://") || index(nv, "fileb://")) fl = fl ",file"
      }
      if (o == "profile") { prof = nv; fl = fl ",profopt" } else if (o == "region") reg = nv; else if (o == "output") out = nv
      else if (o == "query") fl = fl ",query"; else if (o == "with-decryption") fl = fl ",decrypt"
      else if (o == "follow") fl = fl ",follow"; else if (o == "debug") fl = fl ",debug"
      else if (o ~ /^cli-input-/) fl = fl ",cliinput"
      else if (o == "attribute" && tolower(nv) == "userdata") fl = fl ",userdata"
      continue
    }
    if (w == "-f") fl = fl ",follow"
    if (w ~ /^-/) continue
    if (svc == "") { svc = w; if (SD[g, j] || (xa && index(w, "{"))) unk = 1; continue }
    if (op == "") { op = w; if (SD[g, j] || (xa && index(w, "{"))) unk = 1; continue }
  }
  if (xa && op == "") unk = 1
  if (SP[g] == 2) RSE = "pipe"; else if (RSE == "out" && SP[g]) RSE = "pipe"
  if (out != "") fl = fl ",output=" out
  if (RSO) fl = fl ",stdout"
  if (RSE != "") fl = fl ",stderr=" RSE
  if (nd && !dbad) fl = fl ",dynsafe"
  nr++; RK[nr] = unk ? "unk" : "aws"; RG[nr] = g; RL[nr] = loop; RF[nr] = fl
  RV[nr] = fld(svc) TB fld(op) TB fld(prof) TB fld(reg); RA[nr] = args
}
# extrec(G, K, LOOP, NAME): the changing verb of a deployment tool (record tool: TOOLV[NAME], awscurl
# with a method other than GET/HEAD/OPTIONS or with data) or a curl --aws-sigv4 (record sigv4),
# with --profile / --aws-profile, --region and --all (flag all)
function extrec(g, k, loop, nm,   j, n, w, v, p, r, fl, m) {
  n = SN[g]; v = ""; p = ""; r = ""; fl = ""; m = ""
  for (j = k + 1; j <= n; j++) {
    w = SW[g, j]
    if (substr(w, 1, 1) == RM) { j++; continue }
    if (w ~ /^--(aws-)?profile=/) { p = substr(w, index(w, "=") + 1); continue }
    if (w ~ /^--(aws-)?profile$/ && j < n) { j++; p = SW[g, j]; continue }
    if (w ~ /^--region=/) { r = substr(w, 10); continue }
    if (w == "--region" && j < n) { j++; r = SW[g, j]; continue }
    if (w == "--all") fl = ",all"
    if (nm == "curl") { if (v == "" && w ~ /^--aws/) v = w; continue }
    if (nm == "awscurl") {
      if (w ~ /^(-X|--request)$/ && j < n) { j++; m = toupper(SW[g, j]); continue }
      if (w ~ /^-X./) m = toupper(substr(w, 3)); else if (w ~ /^--request=/) m = toupper(substr(w, 11))
      else if (w ~ /^(-d|--data)/ && m == "") m = "POST"
      continue
    }
    if (v == "" && w ~ TOOLV[nm]) v = w
  }
  if (nm == "awscurl" && m != "" && m !~ /^(GET|HEAD|OPTIONS)$/) v = "-X " m
  if (v == "") return
  nr++; RK[nr] = (nm == "curl") ? "sigv4" : "tool"; RG[nr] = g; RL[nr] = loop; RF[nr] = fl
  RV[nr] = nm TB fld(v) TB fld(p) TB fld(r); RA[nr] = ""
}
# pmtool(G, K, LOOP): npx, pnpm, yarn, bunx, uvx, pipx … running a deployment tool (cdk,
# aws-cdk@2, ./node_modules/.bin/cdk, awscurl): its record, as if the tool stood in command position
function pmtool(g, k, loop,   j, x) {
  for (j = k + 1; j <= SN[g]; j++) {
    x = SW[g, j]
    if (substr(x, 1, 1) == RM) { j++; continue }
    x = bn(x); sub(/@[^@]*$/, "", x)
    if (x ~ TOOLRE && x != "curl") { extrec(g, j, loop, x); return }
  }
}
function unkrec() { nr++; RK[nr] = "unk"; RG[nr] = 0; RL[nr] = IL; RF[nr] = ""; RV[nr] = "-" TB "-" TB "-" TB "-"; RA[nr] = "" }
# bodies(T, I): read the heredoc bodies that start at I: code when a shell reads them (also
# through a pipe), else the text of a run stage they feed, and the substitutions of an unquoted
# body. -> the index after the last terminator
function bodies(t, i,   n, h, b0, k, line, found, body, g, m, sh, rr) {
  n = length(t)
  for (h = 1; h <= nh; h++) {
    b0 = i; found = 0; body = ""
    while (i <= n) {
      k = i; while (k <= n && substr(t, k, 1) != "\n") k++
      line = substr(t, i, k - i)
      if (HT[h]) sub(/^\t+/, "", line)
      if (line == HW[h]) { found = 1; body = substr(t, b0, i - b0); i = k + 1; break }
      i = k + 1
    }
    if (!found) body = substr(t, b0)
    g = HG[h]; sh = SS[g]; rr = SR[g]; SB[g] = SB[g] body
    for (m = g; !sh && SP[m] && m < ns && SI[m + 1] == SI[g]; m++) { if (SS[m + 1]) sh = 1; if (!rr) rr = SR[m + 1] }
    if (sh) { SBQ[g] = 1; enq(body, SL[g], 0) }
    else { if (rr) RA[rr] = RA[rr] US body; if (!HQ[h]) subs(body, SL[g]) }
  }
  nh = 0
  return i
}
function walk(t,   n, i, c, nx, j, k, e, w, x) {
  n = length(t); i = 1; nw = 0; inw = 0; cw = ""; cwd = 0; cwb = 0; cwq = 0; cwu = 0; nh = 0; LD = 0; UNB = 0
  while (i <= n) {
    c = substr(t, i, 1); nx = substr(t, i + 1, 1)
    if (c == "\\") { if (nx == "\n") { i += 2; continue }; cw = cw nx; inw = 1; cwq = 1; i += 2; continue }
    if (c == sq) { j = i + 1; while (j <= n && substr(t, j, 1) != sq) j++; if (j > n) { UNB = 1; break }; cw = cw substr(t, i + 1, j - i - 1); inw = 1; cwq = 1; i = j + 1; continue }
    if (c == "$" && nx == sq) { j = ansic(t, i + 2); if (!j) { UNB = 1; break }; cw = cw AV; if (AD) cwd = 1; inw = 1; cwq = 1; i = j + 1; continue }
    if (c == "$" && nx == "\"") { i++; continue }
    if (c == "\"") {
      j = i + 1; inw = 1; cwq = 1
      while (j <= n) {
        e = substr(t, j, 1)
        if (e == "\\") { e = substr(t, j + 1, 1); if (e != "\n") cw = cw ((e ~ /[$`"\\]/) ? e : "\\" e); j += 2; continue }
        if (e == "\"") break
        if (e == "$" && substr(t, j + 1, 1) == "(") { k = cmdsub(t, j, IL || LD > 0); if (!k) { j = n + 1; break }; cw = cw "$"; cwd = 1; j = k + 1; continue }
        if (e == "$" && substr(t, j + 1, 1) == "{") { k = brend(t, j + 2, 1); if (!k) { j = n + 1; break }; subs(substr(t, j + 2, k - j - 2), IL || LD > 0); cw = cw substr(t, j, k - j + 1); cwd = 1; j = k + 1; continue }
        if (e == "`") { k = btend(t, j + 1); if (!k) { j = n + 1; break }; enq(substr(t, j + 1, k - j - 1), IL || LD > 0, IX); cw = cw "$"; cwd = 1; j = k + 1; continue }
        if (e == "$" && substr(t, j + 1, 1) ~ /[A-Za-z0-9_@*#?!$-]/) cwd = 1
        cw = cw e; j++
      }
      if (j > n) { UNB = 1; break }
      i = j + 1; continue
    }
    if (c == "#" && !inw) { while (i <= n && substr(t, i, 1) != "\n") i++; continue }
    if (c == "$" && nx == "(") { k = cmdsub(t, i, IL || LD > 0); if (!k) { UNB = 1; break }; cw = cw "$"; cwd = 1; cwu = 1; inw = 1; i = k + 1; continue }
    if ((c == "<" || c == ">") && nx == "(") {
      k = subend(t, i + 2); if (!k) { UNB = 1; break }
      enq(substr(t, i + 2, k - i - 2), IL || LD > 0, IX); cw = cw "$"; cwd = 1; cwu = 1; inw = 1; i = k + 1; continue
    }
    if (c == "$" && nx == "{") { k = brend(t, i + 2, 0); if (!k) { UNB = 1; break }; subs(substr(t, i + 2, k - i - 2), IL || LD > 0); cw = cw substr(t, i, k - i + 1); cwd = 1; cwu = 1; inw = 1; i = k + 1; continue }
    if (c == "`") { k = btend(t, i + 1); if (!k) { UNB = 1; break }; enq(substr(t, i + 1, k - i - 1), IL || LD > 0, IX); cw = cw "$"; cwd = 1; cwu = 1; inw = 1; i = k + 1; continue }
    if (c == "$") { if (nx ~ /[A-Za-z0-9_@*#?!$-]/) { cwd = 1; cwu = 1 }; cw = cw c; inw = 1; i++; continue }
    if (c == "(" && nx == "(" && !inw) {
      k = arith(t, i)
      if (k) { addw(); subs(substr(t, i + 2, k - i - 3), IL || LD > 0); nw++; W[nw] = "(("; WD[nw] = 0; WQ[nw] = 0; WU[nw] = 0; i = k + 1; continue }
    }
    if (c == " " || c == "\t" || c == "\r") { addw(); i++; continue }
    if (c == "\n") { endst(0); i = bodies(t, i + 1); continue }
    if (c == ";") { endst(0); i++; continue }
    if (c == "|") { if (nx == "|") { endst(0); i += 2; continue }; endst((nx == "&") ? 2 : 1); i += (nx == "&") ? 2 : 1; continue }
    if (c == "&" && nx != ">") { endst(0); i += (nx == "&") ? 2 : 1; continue }
    if (c == "(" || c == ")") { endst(0); i++; continue }
    if (c == "<" && nx == "<") {
      if (substr(t, i + 2, 1) == "<") { addw(); nw++; W[nw] = RM "<<<"; WD[nw] = 0; WQ[nw] = 0; WU[nw] = 0; i += 3; continue }
      j = hdword(t, i + 2)
      addw(); nw++; W[nw] = RM "<<"; WD[nw] = 0; WQ[nw] = 0; WU[nw] = 0; nw++; W[nw] = HDW; WD[nw] = 0; WQ[nw] = HDQ; WU[nw] = 0
      if (HDW != "") { nh++; HW[nh] = HDW; HT[nh] = HDS; HQ[nh] = HDQ; HG[nh] = ns + 1 }
      i = j; continue
    }
    if (c == "<" || c == ">" || c == "&") {
      x = ""
      if (inw && !cwd && !cwb && cw ~ /^[0-9]+$/) { x = cw; inw = 0; cw = "" } else addw()
      w = c; i++
      while (i <= n && substr(t, i, 1) ~ /[<>&|]/) { w = w substr(t, i, 1); i++ }
      nw++; W[nw] = RM x w; WD[nw] = 0; WQ[nw] = 0; WU[nw] = 0; continue
    }
    if (c == "{") { cw = cw BO; cwb = 1; inw = 1; i++; continue }
    if (c == "," && cwb) { cw = cw BM; inw = 1; i++; continue }
    if (c == "}" && cwb) { cw = cw BC; inw = 1; i++; continue }
    cw = cw c; inw = 1; i++
  }
  endst(0)
  if (nh > 0) bodies(t, n + 1)
  if (UNB) unkrec()
}
function pdesc(g,   k, w, o, f) {
  o = ""; f = 1
  for (k = 1; k <= SN[g]; k++) {
    w = SW[g, k]
    if (substr(w, 1, 1) == RM) { k++; continue }
    if (f) { f = 0; if (w == AWSXH || w ~ /^(~|\$HOME|\$\{HOME\})\/\.local\/bin\/awsx$/) w = "awsx"; else if (SD[g, k]) w = "$" }
    o = o (o == "" ? "" : " ") w
  }
  return o
}
BEGIN { RS = "\001"; RM = sprintf("%c", 2); TB = "\t"; US = sprintf("%c", 31)
  BO = sprintf("%c", 3); BM = sprintf("%c", 4); BC = sprintf("%c", 5)
  AWSXH = ENVIRON["HOME"] "/.local/bin/awsx"
  WRAPRE = "^(sudo|doas|env|command|builtin|exec|nohup|nice|stdbuf|setsid|ionice|unbuffer|timeout|busybox|time|xargs|chronic|noglob|nocorrect|-)$"
  TOOLRE = "^(cdk|aws-cdk|sam|copilot|eb|serverless|sls|cdktf|chalice|amplify|awscurl|curl)$"
  TOOLV["cdk"] = TOOLV["aws-cdk"] = "^(deploy|destroy|bootstrap|watch|import|rollback|gc)$"; TOOLV["sam"] = "^(deploy|delete|sync)$"
  TOOLV["copilot"] = "^(deploy|delete)$"; TOOLV["eb"] = "^(deploy|terminate|create)$"; TOOLV["serverless"] = TOOLV["sls"] = "^(deploy|remove)$"
  TOOLV["cdktf"] = "^(deploy|destroy)$"; TOOLV["chalice"] = "^(deploy|delete)$"; TOOLV["amplify"] = "^(push|publish|delete)$"
  # commands that only print, test or move their words: an aws word among them is data, not a call
  DATARE = "^(echo|printf|print|grep|egrep|fgrep|rg|ag|ack|man|which|whereis|type|apropos|whatis|tldr|jq|yq|test|[[]|[[][[]|cat|less|more|head|tail|wc|sort|uniq|ls|stat|file|basename|dirname|realpath|readlink|awsx|true|false|:|cd|pushd|export|unset|local|declare|typeset|readonly|hash|complete|compgen|unalias|touch|mkdir|rm|cp|mv|ln|chmod|chown|diff|brew|apt|apt-get|dnf|yum|pip|pip3)$"
  DECRE = "^(base64|base32|basenc|xxd|od|hexdump|tr|sed|gsed|awk|gawk|mawk|nawk|perl|ruby|python[0-9.]*|node|rev|openssl|gzip|gunzip|zcat|bzip2|bunzip2|bzcat|xz|unxz|xzcat|zstd|unzstd|zstdcat|uudecode|iconv|jq|yq|cut|paste|fold|envsubst|m4|cpp|tac)$"
  SHRE = "^(r?bash|[a-z]*sh)[0-9.]*$"; PMRE = "^(npx|pnpx|pnpm|yarn|bunx|bun|npm|uv|uvx|pipx|poetry|pdm|hatch|pipenv)$"
  RUNRE = "^(python[0-9.]*|pypy[0-9.]*|perl[0-9.]*|ruby[0-9.]*|irb|jruby|node|nodejs|deno|bun|bunx|php[0-9.]*|lua[0-9.]*|luajit|Rscript|julia|pwsh|powershell|osascript|expect|tclsh[0-9.]*|wish|groovy|java|jshell|awk|gawk|mawk|nawk|[.]|source|su|sg|script|tmux|screen|byobu|ssh|mosh|autossh|flock|strace|ltrace|gdb|valgrind|perf|unshare|firejail|bwrap|chroot|nsenter|systemd-run|machinectl|runuser|pkexec|run0|chrt|taskset|numactl|prlimit|cpulimit|faketime|torsocks|proxychains[0-9]*|docker|podman|nerdctl|uv|uvx|poetry|pipenv|pipx|hatch|pdm|tox|nox|npx|pnpx|npm|pnpm|yarn|make|gmake|just|rake|cargo|go|nix|nix-shell|direnv|at|entr|watchexec|tini|setpriv|chpst|caffeinate|systemd-inhibit|xterm|vi|vim|nvim|view|ex|ed|emacs)$"
  SVL["sudo"] = "ugCDprtURT"; SVL["doas"] = "uC"; SVL["env"] = "uC"; SVL["nice"] = "n"; SVL["ionice"] = "cnpPu"
  SVL["xargs"] = "IPLnsdaE"; SVL["timeout"] = "sk"; SVL["exec"] = "a"; SVL["stdbuf"] = "ioe"; SVL["time"] = "fo"
  LVL["sudo"] = "user group close-from chdir chroot prompt role type host other-user command-timeout login-class"
  LVL["env"] = "unset chdir"; LVL["timeout"] = "signal kill-after"; LVL["nice"] = "adjustment"
  LVL["ionice"] = "class classdata pid pgid uid"; LVL["stdbuf"] = "input output error"; LVL["time"] = "format output"
  LVL["xargs"] = "arg-file delimiter max-args max-procs max-lines max-chars process-slot-var"
  NG = split("profile region output query endpoint-url color ca-bundle cli-read-timeout cli-connect-timeout cli-binary-format page-size max-items starting-token cli-input-json cli-input-yaml attribute with-decryption debug follow", GN, " ")
  for (i = 1; i <= NG; i++) GV[GN[i]] = (GN[i] !~ /^(with-decryption|debug|follow)$/)
  SHRX = "awsx[ \t]*[(]|function[ \t]+awsx|alias[^\n;&|]*awsx=|(^|[^A-Za-z0-9_])(PATH|BASH_ENV|ENV)[+]?=|hash[ \t]+-p" }
{ s = s (NR > 1 ? "\001" : "") $0 }
END {
  nq = 1; Q[1] = s; QL[1] = 0; QX[1] = 0; ns = 0; nr = 0; OVER = 0
  for (item = 1; item <= nq; item++) { IL = QL[item]; IX = QX[item]; IP = QP[item]; IR = QR[item]; EPROF = IP; EREG = IR; walk(Q[item]) }
  if (OVER) unkrec()
  if (s ~ SHRX) SHADOW = 1
  for (r = 1; r <= nr; r++) {
    g = RG[r]; p = "-"
    if (g > 0 && SP[g]) p = (g < ns && SI[g + 1] == SI[g]) ? pdesc(g + 1) : "?"
    f = RF[r]; if (SHADOW && RK[r] == "aws") f = f ",shadow"
    printf "%s\t%s\t%s\t%s\t%s\t%s\n", RK[r], RV[r], fld(substr(f, 2)), fld(p), RL[r], fld(substr(RA[r], 2))
  }
  print "end"
}'
# Operation names for the backstop, case-insensitive POSIX ERE over words: (a)+(d) and (b).
# A pair `svc@…op` needs the service word somewhere before the operation word.
AWS_CRED_RE='get-session-token|assume-role(-with-saml|-with-web-identity|-for-pod-identity)?|assume-root|get-federation-token|get-web-identity-token|export-credentials|get-role-credentials|get-login-password|get-authorization-token|generate-db-auth-token|get-cluster-credentials(-with-iam)?|generate-db-connect(-admin)?-auth-token|get-credentials-for-identity|get-open-id-token(-for-developer-identity)?|get-instance-access(-details)?|download-default-key-pair|get-relational-database-master-user-password|get-compute-access|get-compute-auth-token|get-cluster-session-credentials|get-programmatic-access-credentials|get-external-data-view-access-details|get-environment-credentials|get-managed-endpoint-session-credentials|assume-(fleet|queue)-role-for-(read|worker|user)|credential-helper|(admin-)?initiate-auth|(admin-)?respond-to-auth-challenge|create-cli-token|create-web-login-token|get-bucket-access-keys|create-gui-session-access-details|export-certificate|get-challenge-password|create-access-key|(create|reset)-service-specific-credential|create-key-pair|generate-data-key(-pair)?(-without-plaintext)?|create-token-with-iam|create-virtual-mfa-device|create-keys-and-certificate|create-provisioning-claim|create-bucket-access-key|derive-shared-secret|create-workspace-api-key|create-workspace-service-account-token|rotate-tunnel-access-token|create-chat-token|create-participant-token'
AWS_CRED_RE=$AWS_CRED_RE'|eks@(.*@)?get-token|redshift-serverless@(.*@)?get-credentials|sso-oidc@(.*@)?(create-token|register-client)|history@(.*@)?show|configure@(.*@)?get@(.*@)?aws_(access_key_id|secret_access_key|session_token|security_token)|codeartifact@(.*@)?login|s3@(.*@)?presign|s3api@(.*@)?create-session|s3control@(.*@)?get-data-access|apigateway@(.*@)?(create-api-key|get-api-keys?@(.*@)?--include-values?)|appsync@(.*@)?(create-api-key|list-api-keys)|codecatalyst@(.*@)?create-access-token|finspace-data@(.*@)?reset-user-password|iotsecuretunneling@(.*@)?open-tunnel|amplifyuibuilder@(.*@)?(exchange-code-for-token|refresh-token)|cognito-idp@(.*@)?create-user-pool-client@(.*@)?--generate-secret|quicksight@(.*@)?(get-dashboard-embed-url|get-session-embed-url|generate-embed-url-for-(registered|anonymous)-user)|emr-serverless@(.*@)?get-dashboard-for-job-run'
AWS_CRED_RE="(^|@)(${AWS_CRED_RE})(@|\$)"; AWS_CRED_RE=${AWS_CRED_RE//@/[^-A-Za-z0-9_]}
AWS_SECRET_RE='(^|@)(secretsmanager@(.*@)?(get-secret-value|batch-get-secret-value|get-random-password)|ssm@(.*@)?get-parameter(s|s-by-path|-history)?|kms@(.*@)?(decrypt|generate-random)|ec2@(.*@)?get-password-data|glue@(.*@)?get-connections?|cognito-idp@(.*@)?describe-user-pool-client)(@|$)'
AWS_SECRET_RE=${AWS_SECRET_RE//@/[^-A-Za-z0-9_]}
local LC_ALL=C aws_recs="" aws_rc aws_n aws_kind aws_svc aws_op aws_prof aws_reg aws_flags aws_pipe aws_loop aws_args aws_cp aws_out aws_scan="" aws_back=0 aws_lc aws_us=$'\037' aws_nl=$'\n'
case "$cmd" in                                                     # builtins only: most commands stop here
  *[Aa][Ww][Ss]*|*cdk*|*boto*|*"sam "*|*copilot*|*"eb "*|*serverless*|*"sls "*|*chalice*|*amplify*|*"|"*sh*|*"\$'"*|*'$"'*) ;;
  *) aws_n=${cmd//\\${aws_nl}/}; aws_n=${aws_n//\\/}; aws_n=${aws_n//\"/}; aws_n=${aws_n//\'/}   # a\ws, "a"ws, a''ws, aw\<newline>s
    case "$aws_n" in
      *aws*|*token*|*credential*|*password*|*secret*|*parameter*|*access*|*key*|*decrypt*|*random*|*assume*|*auth*|*session*|*presign*|*login*|*certificate*|*connection*|*client*|*tunnel*|*embed*|*dashboard*) ;;
      *) return 0 ;;
    esac ;;
esac
aws_recs=$(printf '%s' "$cmd" | awk -v sq="'" "$AWS_WALK_AWK" 2>/dev/null); aws_rc=$?
case "$aws_rc:$aws_recs" in 0:end|0:*"${aws_nl}end") ;; *) aws_back=1 ;; esac   # a walker failure is unreadable
# shellcheck disable=SC2034  # every record field is named; not every loop reads all of them
while IFS=$'\t' read -r aws_kind aws_svc aws_op aws_prof aws_reg aws_flags aws_pipe aws_loop aws_args; do
  case "$aws_kind" in aws) ;; unk) aws_back=1 ;; run|dyn) aws_back=1; continue ;; *) continue ;; esac
  aws_scan="$aws_scan $aws_args"
  case "$aws_svc $aws_op" in
    "configure export-credentials"|"sts get-session-token"|"sts assume-role"*|"sts assume-root"|"sts get-federation-token"|"sts get-web-identity-token"|"sso get-role-credentials")
      deny "aws $aws_svc $aws_op prints credentials — check the identity with 'awsx whoami' (or 'aws sts get-caller-identity') instead, and use a --profile with role_arn or SSO rather than handling keys" ;;
    "configure get")
      aws_lc=$(printf '%s' "$aws_args" | command tr "A-Z$aws_us" 'a-z ')
      case " $aws_lc " in
        *[\ .]aws_access_key_id\ *|*[\ .]aws_secret_access_key\ *|*[\ .]aws_session_token\ *|*[\ .]aws_security_token\ *)
          deny "aws configure get of a stored key prints a credential — check the identity with 'awsx whoami' instead, or list non-secret settings with 'awsx profiles'" ;;
      esac ;;
    "eks get-token"|"eks-auth assume-role-for-pod-identity"|"ecr get-login-password"|"ecr get-authorization-token"|"ecr-public get-login-password"|"ecr-public get-authorization-token"\
    |"rds generate-db-auth-token"|"codeartifact get-authorization-token"|"codeartifact login"|"s3 presign"|"s3api create-session"|"s3control get-data-access"\
    |"redshift get-cluster-credentials"*|"redshift-serverless get-credentials"|"dsql generate-db-connect"*"auth-token"\
    |"cognito-identity get-credentials-for-identity"|"cognito-identity get-open-id-token"*\
    |"cognito-idp initiate-auth"|"cognito-idp admin-initiate-auth"|"cognito-idp respond-to-auth-challenge"|"cognito-idp admin-respond-to-auth-challenge"\
    |"lightsail get-instance-access-details"|"lightsail download-default-key-pair"|"lightsail get-relational-database-master-user-password"\
    |"lightsail get-bucket-access-keys"|"lightsail create-gui-session-access-details"\
    |"connect get-federation-token"|"gamelift get-instance-access"|"gamelift get-compute-access"|"gamelift get-compute-auth-token"\
    |"emr get-cluster-session-credentials"|"emr-containers get-managed-endpoint-session-credentials"\
    |"finspace-data get-programmatic-access-credentials"|"finspace-data get-external-data-view-access-details"|"datazone get-environment-credentials"\
    |"deadline assume-fleet-role-for-"*|"deadline assume-queue-role-for-"*|"mwaa create-cli-token"|"mwaa create-web-login-token"\
    |"quicksight get-dashboard-embed-url"|"quicksight get-session-embed-url"|"quicksight generate-embed-url-for-"*"-user"|"emr-serverless get-dashboard-for-job-run"\
    |"acm export-certificate"|"appsync list-api-keys"|"pca-connector-scep get-challenge-password"|"codecommit credential-helper")
      deny "aws $aws_svc $aws_op prints a token, key or password — hand the command to the user to run in their own terminal (piped straight into the client that needs it), never here" ;;
    "apigateway get-api-key"|"apigateway get-api-keys")
      case "$aws_us$aws_args$aws_us" in *"$aws_us--include-value"*)
        deny "aws apigateway $aws_op with --include-value(s) prints API key values — drop --include-value(s) to list the keys, and hand a value read to the user for their own terminal" ;;
      esac ;;
    "history show")
      deny "aws history show replays past commands with their full output, credentials included — rerun the specific read you need instead" ;;
    "iam create-access-key"|"iam create-service-specific-credential"|"iam reset-service-specific-credential"|"iam create-virtual-mfa-device"\
    |"ec2 create-key-pair"|"lightsail create-key-pair"|"lightsail create-bucket-access-key"|"kms generate-data-key"*|"kms derive-shared-secret"\
    |"sso-oidc create-token"*|"sso-oidc register-client"|"iot create-keys-and-certificate"|"iot create-provisioning-claim"\
    |"apigateway create-api-key"|"appsync create-api-key"|"codecatalyst create-access-token"\
    |"grafana create-workspace-api-key"|"grafana create-workspace-service-account-token"|"finspace-data reset-user-password"\
    |"iotsecuretunneling open-tunnel"|"iotsecuretunneling rotate-tunnel-access-token"|"ivschat create-chat-token"|"ivs-realtime create-participant-token")
      deny "aws $aws_svc $aws_op mints a secret and prints it once — hand the command to the user to run in their own terminal, so the secret never enters the transcript" ;;
    "cognito-idp create-user-pool-client")
      case "$aws_us$aws_args$aws_us" in *"$aws_us--generate-secret$aws_us"*)
        deny "aws cognito-idp create-user-pool-client --generate-secret mints a client secret and prints it once — hand the command to the user to run in their own terminal, so the secret never enters the transcript" ;;
      esac ;;
  esac
  # a credential file named anywhere in the arguments (file://, fileb://, a path, a redirection)
  aws_cp=$(printf '%s\n' "$aws_args" | command tr "$aws_us" '\n' \
    | grep -E -e "${HOME_RE}/\.(aws|ssh)([^A-Za-z0-9_-]|$)" -e '[$][{]?AWS_(SHARED_CREDENTIALS|CONFIG)_FILE' | grep -vE '/\.ssh/[^/]+\.pub$')
  [ -z "$aws_cp" ] || deny "aws command reads a credential file (the AWS credentials or config file, or an ssh private key) — use 'awsx whoami' or 'awsx profiles' for identity and settings, or the *.pub key, instead"
done <<EOF
$aws_recs
EOF
# backstop: every aws/unk call's own words, and the whole command when part of it is unreadable
[ "$aws_back" = 1 ] && aws_scan="$aws_scan $flat_code"
if [ -n "$aws_scan" ] && printf '%s\n' "$aws_scan" | command tr "$aws_us\n" '  ' | grep -iqE "$AWS_CRED_RE"; then
  deny "this command names a credential-printing or secret-minting AWS operation (awsx references/secrets.md lists a and d) in a form the guard cannot read precisely (a \$VAR or brace word, an interpreter, script, runner or wrapper, xargs input, odd quoting) — write the aws command plainly so the guard can read it, or hand it to the user for their own terminal"
fi
repo_owns aws/guard.d/27-aws infrastructure && return 0   # principle 8: the repository's .harness.toml owns this section or domain infrastructure
# ---- AWS changes: one human-approved change per command (awsx references/read-verbs.md) ----
# Every aws record is a read or a change. Reads: an operation starting with describe list get head
# lookup search batch-get scan query filter select validate estimate simulate preview wait help
# (whole word or followed by -; never test- check- detect-), bar four read-named operations that
# send, create or start something (cognito-idp get-user-attribute-verification-code,
# cognito-identity get-id, iot describe-endpoint, sagemaker
# get-scaling-configuration-recommendation), plus s3 ls, s3 cp|sync from s3:// to a local path or
# -, logs tail|start-query, kms decrypt|generate-random (gated above as secret reads), an ec2
# operation with --dry-run (no --no-dry-run), s3 cp|mv|rm|sync with --dryrun,
# --generate-cli-skeleton, `aws`, `aws --version`, `aws SVC` without an operation (bar the `aws
# configure` wizard) and help (`aws help`, `aws SVC help`, `aws SVC OP help`). A $VAR, $( ) or
# cli-input argument voids the dry-run and skeleton readings, and the s3-download reading unless
# every $-word is a quoted "s3://$B/..." source. Everything else is a change, and so is:
# - an aws call the guard cannot read (unk: a $VAR, $( ) or brace service or operation,
#   xargs/parallel input), and a bare aws word among an aws call's arguments;
# - a shell reading code from a pipe that names aws or decodes or rewrites text (sed, base64 -d,
#   printf with escapes or %, aws s3 cp … -): one change per aws word upstream, at least one;
# - in a run record (interpreter, ssh, docker, runner): each bare aws or awscli word, or
#   amazon/aws-cli image, whose next two non-option words are not a read; else one AWS SDK use
#   (boto3, botocore, @aws-sdk/, aws-sdk, Aws::) outside a package-manager install;
# - a deployment tool's changing verb (tool record) and curl --aws-sigv4 (sigv4 record);
# - a $-command word, odd quoting or too much nesting (dyn, field-less unk, walker failure), each,
#   when the command names aws (whole words) more often than the readable calls explain.
# Not seen: script files, make/npm/just targets and other code an interpreter loads from disk,
# and curl -K config files; review those by hand.
# The reason carries profile= (--profile, else AWS_PROFILE= on the clause or an enclosing one,
# else an `export AWS_PROFILE=` in the command, or a plain assignment when the environment already
# exports it, else the hook's environment, labelled "(hook env)"; unknown when the command
# otherwise mentions AWS_PROFILE, sets AWS_CONFIG_FILE, AWS_SHARED_CREDENTIALS_FILE,
# AWS_ACCESS_KEY_ID or AWS_SESSION_TOKEN, exports by declare/typeset -x or set -a, sources a
# file, reads AWS_PROFILE or appends to it, and no --profile is given), region= (the same with
# AWS_REGION / AWS_DEFAULT_REGION), [PROD] when the profile matches HARNESS_AWS_PROD_RE
# (aws.prod_re) or is unknown, and [bulk: …] for --recursive, s3 sync (and its --delete), s3 rb
# --force, batch-* writes, --cli-input-json|yaml, --include/--exclude and a tool's --all.
# rule: aws <operation> that is not a read (awsx references/read-verbs.md), exactly one in the command, also with reads beside it -> ask : a human approves every AWS change (the reason names profile, region, [PROD] and bulk flags); pass --profile and --region, check the target with 'awsx whoami', and ask the user to approve this one command, or run a read instead (a subagent is denied: hand the exact command back to the main thread)
# rule: an aws command the guard cannot read ($VAR, $( ) or brace service or operation, xargs or parallel input, a bare aws word among its arguments, a $-command word or odd quoting in a command that names aws), a shell reading code that a pipe rewrites, decodes or produces with aws, or an aws call, AWS SDK or aws-cli image inside an interpreter, ssh, docker or runner string -> ask : counted as an AWS change; write the aws service and operation literally instead, so the guard can tell a read from a change
# rule: two or more AWS changes in one command (deployment tools and curl --aws-sigv4 included), one inside a loop (for, while, until, repeat, xargs, parallel, rush, xe, sem, fd -x, watch, find -exec, a DEBUG/ERR/RETURN trap, yes into a shell, a loop around an interpreter's aws call), or one in a command that defines a function or alias -> deny : one AWS change per command; run them one at a time, each as its own command the user approves
# rule: cdk|aws-cdk deploy|destroy|bootstrap|watch|import|rollback|gc, sam deploy|delete|sync, copilot deploy|delete, eb deploy|terminate|create, serverless|sls deploy|remove, cdktf deploy|destroy, chalice deploy|delete, amplify push|publish|delete, awscurl with a method other than GET/HEAD/OPTIONS or with data (also through npx, pnpm, yarn, bunx, uvx, pipx) -> ask : changes AWS through a deployment tool; preview it instead (cdk diff or cdk synth, sam deploy --no-execute-changeset, a change set or plan), and ask the user to approve the deploy
# rule: curl --aws-sigv4 -> ask : a signed raw AWS API request the guard cannot classify; use the aws CLI (reads pass) or awsx instead
local aws_sub aws_unset aws_cprof="" aws_creg="" aws_prodre aws_risky=0 aws_pment=0 aws_nmut aws_mlist aws_mfirst aws_mloop aws_explained \
  aws_extra aws_extraloop aws_extrafirst aws_x aws_k aws_i aws_t aws_s aws_o aws_lp aws_sdk aws_pairs aws_tag aws_b aws_nc AWS_RUN_AWK
aws_sub="a subagent never changes AWS state — hand the exact command back to the main thread, which runs it only with the user's approval"
aws_envval() {  # NAME -> the value an `export NAME=` (or, when the environment exports NAME, a plain `NAME=`) in $cmd gives; ? when they differ; - when none
  local l v vals="" ex=${!1:-}
  while IFS= read -r l; do
    case "$l" in '') continue ;; export*) ;; *) [ -n "$ex" ] || continue ;; esac
    v=${l#*"$1="}; v=${v#[\"\']}; v=${v%[\"\']}
    case "$v" in *'$'*|*'`'*|'') v='?' ;; esac
    case " $vals " in *" $v "*) ;; *) vals="$vals $v" ;; esac
  done <<EOF
$(printf '%s\n' "$cmd" | grep -oE "export[[:space:]]+([^;&|]*[[:space:]])?$1=(\"[^\"]*\"|'[^']*'|[^[:space:];&|)]*)|(^|[;&|(])[[:space:]]*$1=(\"[^\"]*\"|'[^']*'|[^[:space:];&|)]*)[[:space:]]*([;&|)]|\$)" | sed -E "s/^[;&|([:space:]]*//; s/[[:space:];&|)]*\$//")
EOF
  vals=${vals# }
  case "$vals" in '') echo - ;; *' '*) echo '?' ;; *) echo "$vals" ;; esac
}
aws_isread() {  # SVC OP ARGS FLAGS -> 0 when the aws call only reads (awsx references/read-verbs.md)
  local x dry=0 nodry=0 st=0 skip=0 np=0 src="" s3n=0
  local -a w
  case "$1 $2" in
    "cognito-idp get-user-attribute-verification-code"|"cognito-identity get-id"|"iot describe-endpoint"\
    |"sagemaker get-scaling-configuration-recommendation"|"configure -") return 1 ;;   # read-named, but they send, create or start something
    "s3 ls"|"logs tail"|"logs start-query"|"kms decrypt"|"kms generate-random"|"- -"|"help "*|*" -") return 0 ;;
  esac
  case "$2" in
    "describe"|"describe-"*|"list"|"list-"*|"get"|"get-"*|"head"|"head-"*|"lookup"|"lookup-"*|"search"|"search-"*\
    |"batch-get"|"batch-get-"*|"scan"|"scan-"*|"query"|"query-"*|"filter"|"filter-"*|"select"|"select-"*|"validate"|"validate-"*\
    |"estimate"|"estimate-"*|"simulate"|"simulate-"*|"preview"|"preview-"*|"wait"|"wait-"*|"help") return 0 ;;
  esac
  case "$aws_us$3" in *"$aws_us$2${aws_us}help") return 0 ;; esac
  case ",$4," in *,cliinput,*) return 1 ;; esac
  IFS=$aws_us read -r -a w <<EOF
$3
EOF
  case ",$4," in *,dyn,*) ;; *)
    for x in "${w[@]}"; do
      case "$x" in --generate-cli-skeleton|--generate-cli-skeleton=*) return 0 ;; --no-d*) nodry=1 ;; esac
      [ "${#x}" -ge 5 ] || continue
      # shellcheck disable=SC2194  # constant word on purpose: is $x a prefix (an argparse abbreviation) of the option?
      case "$1 $2" in
        "ec2 "*) case "--dry-run" in "$x"*) dry=1 ;; esac ;;
        "s3 cp"|"s3 mv"|"s3 rm"|"s3 sync") case "--dryrun" in "$x"*) dry=1 ;; esac ;;
      esac
    done
    [ "$dry" = 1 ] && [ "$nodry" = 0 ] && return 0 ;;
  esac
  case ",$4," in *,dyn,*) case ",$4," in *,dynsafe,*) ;; *) return 1 ;; esac ;; esac
  case "$1 $2" in "s3 cp"|"s3 sync") ;; *) return 1 ;; esac     # a download: s3:// source, the only s3:// word
  for x in "${w[@]}"; do
    case "$x" in [Ss]3://*) s3n=$((s3n+1)) ;; esac
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    case "$st" in
      0) [ "$x" = s3 ] && st=1; continue ;;
      1) [ "$x" = "$2" ] && st=2; continue ;;
    esac
    case "$x" in
      --*=*) ;;
      -) np=$((np+1)); [ "$np" = 1 ] && src=$x ;;
      --profile|--region|--output|--query|--endpoint-url|--color|--ca-bundle|--cli-read-timeout|--cli-connect-timeout|--cli-binary-format\
      |--acl|--sse|--sse-c|--sse-c-key|--sse-kms-key-id|--sse-c-copy-source|--sse-c-copy-source-key|--storage-class|--grants\
      |--website-redirect|--content-type|--cache-control|--content-disposition|--content-encoding|--content-language|--expires\
      |--metadata|--metadata-directive|--expected-size|--request-payer|--include|--exclude|--source-region|--page-size\
      |--checksum-mode|--checksum-algorithm|--copy-props|--case-conflict) skip=1 ;;
      -*) ;;
      *) np=$((np+1)); [ "$np" = 1 ] && src=$x ;;
    esac
  done
  case "$src" in [Ss]3://*) [ "$s3n" = 1 ] && return 0 ;; esac
  return 1
}
aws_bare() {  # ARGS (US-joined words) -> aws_k: how many are a bare aws, aws2 or awscli (any path, any case), option values aside
  local x v=0
  local -a w
  aws_k=0
  case "$1" in *[Aa][Ww][Ss]*) ;; *) return 0 ;; esac
  IFS=$aws_us read -r -a w <<EOF
$1
EOF
  for x in "${w[@]}"; do
    if [ "$v" = 1 ]; then v=0; continue; fi
    case "$x" in --profile|--region|--output|--query|--endpoint-url) v=1; continue ;; *://*) continue ;; esac
    x=${x##*/}; x=${x#=}
    case "$x" in [Aa][Ww][Ss]|[Aa][Ww][Ss][0-9]|[Aa][Ww][Ss][0-9][0-9]|[Aa][Ww][Ss][Cc][Ll][Ii]) aws_k=$((aws_k+1)) ;; esac
  done
}
# The words of a run or stdin record, split on everything but [-A-Za-z0-9_./:@=+]: `pair aws|img SVC
# OP` for each bare aws/awscli word or aws-cli image (SVC and OP: the next two non-option words),
# `loop 1` for a loop construct, `sdk 1` for an AWS SDK name outside a package-manager command.
AWS_RUN_AWK='{ s = s "\n" $0 }
END {
  lp = (s ~ /(^|[^A-Za-z0-9_])(for|while|until|xargs|parallel|repeat)([^A-Za-z0-9_]|$)|map[(]|forEach|range[(]|[.](each|times)([^A-Za-z0-9_]|$)/)
  t = s; gsub("[^-A-Za-z0-9_./:@=+]+", " ", t); n = split(t, T, " "); pm = 0; sdk = 0
  for (i = 1; i <= n; i++) {
    w = T[i]; lw = tolower(w)
    if (i < n && lw ~ /^(pip[0-9.]*|uv|uvx|poetry|pipenv|pipx|hatch|pdm|conda|mamba|npm|pnpm|yarn|bun|bunx|cargo|go|nix|gem|bundle|composer)$/ && tolower(T[i + 1]) ~ /^(add|install|i|remove|rm|uninstall|update|upgrade|lock|sync|outdated|list|show|info|why|audit|get|tidy|download)$/) pm = 1
    if (w ~ /boto3|botocore|@aws-sdk\/|aws-sdk|Aws::/) sdk = 1
    b = lw; if (b !~ /:\/\//) sub(/.*\//, "", b); sub(/^=/, "", b)
    im = (lw ~ /(^|\/)aws-cli(:|@|$)/)
    if (!im && (b ~ /:\/\// || b !~ /^(aws[0-9]*|awscli)$/)) continue
    sv = "-"; op = "-"; c = 0
    for (j = i + 1; j <= n && c < 2; j++) {
      x = T[j]
      if (x ~ /^-/) { if (x ~ /^--(profile|region|output|query|endpoint-url|color|ca-bundle)$/) j++; continue }
      if (c == 0) sv = x; else op = x
      c++
    }
    print "pair " (im ? "img" : "aws") " " sv " " op
  }
  print "loop " (lp ? 1 : 0); print "sdk " ((sdk && !pm) ? 1 : 0)
}'
aws_scan() {  # ARGS -> aws_pairs (lines `aws|img SVC OP`), aws_lp, aws_sdk
  local l
  aws_pairs=""; aws_lp=0; aws_sdk=0
  while IFS= read -r l; do
    case "$l" in "pair "*) aws_pairs="$aws_pairs${l#pair }$aws_nl" ;; "loop 1") aws_lp=1 ;; "sdk 1") aws_sdk=1 ;; esac
  done <<EOF
$(printf '%s\n' "$1" | awk "$AWS_RUN_AWK" 2>/dev/null)
EOF
}
aws_tagof() {  # PROFILE REGION FLAGS -> aws_tag: profile=… region=… [PROD]
  local p=$1 r=$2 src=""
  case ",$3," in *,profopt,*) ;; *,shadow,*) p='?' ;; *) [ "$aws_risky" = 0 ] || p='?' ;; esac
  if [ "$p" = - ]; then
    [ -n "$aws_cprof" ] || { aws_cprof=$(aws_envval AWS_PROFILE); [ "$aws_cprof" != - ] || aws_cprof=$(aws_envval AWS_DEFAULT_PROFILE); }
    p=$aws_cprof
    if [ "$p" = - ]; then
      if [ "$aws_pment" = 1 ]; then p='?'
      elif [ "$aws_unset" = 0 ] && [ -n "${AWS_PROFILE:-${AWS_DEFAULT_PROFILE:-}}" ]; then p=${AWS_PROFILE:-$AWS_DEFAULT_PROFILE}; src=" (hook env)"
      fi
    fi
  fi
  if [ "$r" = - ]; then
    [ -n "$aws_creg" ] || { aws_creg=$(aws_envval AWS_REGION); [ "$aws_creg" != - ] || aws_creg=$(aws_envval AWS_DEFAULT_REGION); }
    r=$aws_creg
    [ "$r" != - ] || [ "$aws_unset" = 1 ] || r=${AWS_REGION:-${AWS_DEFAULT_REGION:--}}
  fi
  case "$p" in -|'?'|*'$'*|*'`'*) p=unknown ;; esac
  case "$r" in -|'?'|*'$'*|*'`'*) r=unknown ;; esac
  if [ "$p" = unknown ]; then aws_tag="profile=unknown (treat as production) region=$r [PROD]"; return 0; fi
  aws_tag="profile=$p$src region=$r"
  grep -Eiq -- "$aws_prodre" <<EOF
$p
EOF
  [ $? = 1 ] || aws_tag="$aws_tag [PROD]"                          # a match, or an invalid aws.prod_re (fail closed)
}
aws_chg() {  # NAME LOOP: count one AWS change -> 0 when it is the first (the caller describes it)
  aws_nmut=$((aws_nmut+1)); aws_mlist="$aws_mlist, $1"
  [ "$2" = 1 ] && [ -z "$aws_mloop" ] && aws_mloop=$1
  [ -z "$aws_mfirst" ]
}
aws_unset=0                                                        # the command clears the environment's profile/region
grep -qE '(^|[^A-Za-z0-9_])unset[[:space:]][^;&|]*AWS_(PROFILE|DEFAULT_PROFILE|REGION|DEFAULT_REGION)|(^|[^A-Za-z0-9_])env[[:space:]]([^;&|]*[[:space:]])?-(i|-ignore-environment|u[[:space:]]*AWS_|-unset[= ]AWS_)' <<EOF && aws_unset=1
$cmd
EOF
grep -qE 'AWS_(CONFIG_FILE|SHARED_CREDENTIALS_FILE|ACCESS_KEY_ID|SESSION_TOKEN)|AWS_(DEFAULT_)?PROFILE[+]=|(^|[^A-Za-z0-9_])(declare|typeset|local|export)[[:space:]]+-[A-Za-z]*x|(^|[^A-Za-z0-9_])set[[:space:]]+(-[A-Za-z]*a|-o[[:space:]]+allexport)|(^|[;&|({[:space:]])(source|[.])[[:space:]]+[^[:space:];&|]|(^|[^A-Za-z0-9_])read[[:space:]][^;&|]*AWS_(DEFAULT_)?PROFILE' <<EOF && aws_risky=1
$cmd
EOF
case "$cmd" in *AWS_PROFILE*|*AWS_DEFAULT_PROFILE*) aws_pment=1 ;; esac
aws_prodre="${HARNESS_AWS_PROD_RE:-(^|[-_.])(prod|production)(\$|[-_.])}"
aws_nmut=0; aws_mlist=""; aws_mfirst=""; aws_mloop=""; aws_explained=0; aws_extra=0; aws_extraloop=0; aws_extrafirst=""
while IFS=$'\t' read -r aws_kind aws_svc aws_op aws_prof aws_reg aws_flags aws_pipe aws_loop aws_args; do
  case "$aws_kind" in
    aws)
      aws_explained=$((aws_explained+1))
      aws_bare "$aws_args"
      if [ "$aws_k" -gt 0 ]; then                                  # `aws configure list aws s3 rb …`: a call the guard cannot see
        aws_explained=$((aws_explained+aws_k))
        aws_x="a bare aws word among the arguments of aws $aws_svc"
        if aws_chg "$aws_x" "$aws_loop"; then
          aws_tagof "$aws_prof" "$aws_reg" "$aws_flags"
          aws_mfirst="$aws_x $aws_tag — the guard cannot tell what it runs and counts it as an AWS change, which a human approves; write each aws command as its own clause instead"
        fi
      fi
      case "$aws_svc $aws_op" in "sso login"|"sso logout"|"login -"|"logout -"|"configure sso"|"configure sso-session") continue ;; esac   # asked below: a browser step
      aws_isread "$aws_svc" "$aws_op" "$aws_args" "$aws_flags" && continue
      aws_x="aws $aws_svc"; [ "$aws_op" = - ] || aws_x="$aws_x $aws_op"
      aws_chg "$aws_x" "$aws_loop" || continue
      aws_tagof "$aws_prof" "$aws_reg" "$aws_flags"
      aws_b=""
      case "$aws_op" in batch-*) aws_b="$aws_b, $aws_op" ;; esac
      [ "$aws_svc $aws_op" = "s3 sync" ] && aws_b="$aws_b, s3 sync"
      case "$aws_us$aws_args$aws_us" in *"$aws_us--rec"*) aws_b="$aws_b, --recursive" ;; esac
      case "$aws_svc $aws_op:$aws_us$aws_args$aws_us" in "s3 sync:"*"$aws_us--del"*) aws_b="$aws_b, --delete" ;; esac
      case "$aws_svc $aws_op:$aws_us$aws_args$aws_us" in "s3 rb:"*"$aws_us--force$aws_us"*) aws_b="$aws_b, --force" ;; esac
      case ",$aws_flags," in *,cliinput,*) aws_b="$aws_b, --cli-input-json|yaml" ;; esac
      case "$aws_b:$aws_us$aws_args" in *"--recursive"*:*"$aws_us--include"*|*"--recursive"*:*"$aws_us--exclude"*|*"s3 sync"*:*"$aws_us--include"*|*"s3 sync"*:*"$aws_us--exclude"*) aws_b="$aws_b, --include/--exclude" ;; esac
      [ -z "$aws_b" ] || aws_tag="$aws_tag [bulk: ${aws_b#, }]"
      aws_mfirst="$aws_x $aws_tag — a human approves every AWS change; pass --profile and --region, check the target with 'awsx whoami', and ask the user to approve this one command, or run a read instead" ;;
    unk)
      case "$aws_svc" in
        -)                                                         # odd quoting, too much nesting, `xargs aws`
          aws_extra=$((aws_extra+1)); [ "$aws_loop" = 1 ] && aws_extraloop=1
          [ -n "$aws_extrafirst" ] || aws_extrafirst="an aws command the guard cannot read (odd quoting, too much nesting, or xargs/parallel input)" ;;
        "(stdin)")                                                 # sed … | sh, base64 -d | bash: one change per aws word upstream
          aws_scan "$aws_args"; aws_nc=0
          while read -r aws_t aws_s aws_o; do [ "$aws_t" = aws ] && aws_nc=$((aws_nc+1)); done <<EOF
$aws_pairs
EOF
          aws_explained=$((aws_explained+aws_nc)); [ "$aws_nc" -gt 0 ] || aws_nc=1
          aws_x="a shell reading code that $aws_op produces"
          for ((aws_i = 0; aws_i < aws_nc; aws_i++)); do
            aws_chg "$aws_x" "$aws_loop" || continue
            aws_tagof - - ""
            aws_mfirst="$aws_x $aws_tag — the guard cannot read code a shell takes from a pipe that rewrites or generates it, and counts it as an AWS change, which a human approves; write the commands plainly instead (or pipe a literal echo), so the guard can tell a read from a change"
          done ;;
        *)
          aws_explained=$((aws_explained+1))
          aws_x="aws $aws_svc"; [ "$aws_op" = - ] || aws_x="$aws_x $aws_op"
          aws_chg "$aws_x" "$aws_loop" || continue
          aws_tagof "$aws_prof" "$aws_reg" "$aws_flags"
          aws_mfirst="$aws_x $aws_tag — the guard cannot read this aws command (a \$VAR, \$( ) or brace service or operation, or xargs/parallel input) and counts it as an AWS change, which a human approves; write the aws service and operation literally instead, so the guard can tell a read from a change" ;;
      esac ;;
    dyn)
      aws_extra=$((aws_extra+1)); [ "$aws_loop" = 1 ] && aws_extraloop=1
      [ -n "$aws_extrafirst" ] || aws_extrafirst="a \$-command word (${aws_args%%"$aws_us"*} …) in a command that names aws" ;;
    run)                                                           # an interpreter, ssh, docker or runner: its aws words and SDK names
      aws_scan "$aws_args"; aws_nc=0
      [ "$aws_loop" = 1 ] && aws_lp=1
      while read -r aws_t aws_s aws_o; do
        [ -n "$aws_t" ] || continue
        [ "$aws_t" = aws ] && aws_explained=$((aws_explained+1))
        aws_isread "$aws_s" "$aws_o" "" "" && continue
        aws_nc=$((aws_nc+1))
        aws_x="aws $aws_s"; [ "$aws_o" = - ] || aws_x="$aws_x $aws_o"; aws_x="$aws_x (inside $aws_svc)"
        aws_chg "$aws_x" "$aws_lp" || continue
        case "$aws_svc" in ssh|mosh|autossh|docker|podman|nerdctl) aws_tagof '?' - ",profopt" ;; *) aws_tagof - - "" ;; esac   # another host's or container's profile
        aws_mfirst="$aws_x $aws_tag — a human approves every AWS change, and the guard cannot see how $aws_svc runs it; run the aws command itself instead, with --profile and --region, and ask the user to approve this one command"
      done <<EOF
$aws_pairs
EOF
      if [ "$aws_nc" = 0 ] && [ "$aws_sdk" = 1 ]; then
        aws_x="an AWS SDK call (boto3, @aws-sdk, aws-sdk, Aws::) inside $aws_svc"
        if aws_chg "$aws_x" "$aws_lp"; then
          aws_tagof - - ""
          aws_mfirst="$aws_x $aws_tag — the guard cannot read SDK code and counts it as an AWS change, which a human approves; run the reads with the aws CLI instead, or ask the user to approve this one command"
        fi
      fi ;;
    tool|sigv4)                                                    # cdk deploy, sam deploy, awscurl -X POST; curl --aws-sigv4
      if [ "$aws_kind" = sigv4 ]; then aws_x="curl --aws-sigv4"; else aws_x="$aws_svc $aws_op"; fi
      aws_chg "$aws_x" "$aws_loop" || continue
      aws_b=""; [ "$aws_prof" = - ] || aws_b=",profopt"
      aws_tagof "$aws_prof" "$aws_reg" "$aws_b"
      case ",$aws_flags," in *,all,*) aws_tag="$aws_tag [bulk: --all]" ;; esac
      case "$aws_kind:$aws_svc" in
        sigv4:*) aws_mfirst="curl --aws-sigv4 $aws_tag sends a signed raw AWS API request the guard cannot classify — use the aws CLI (reads pass) or awsx instead, or ask the user to approve this request" ;;
        *:cdk|*:aws-cdk) aws_mfirst="$aws_x $aws_tag changes AWS through CloudFormation — a human approves every AWS change; run 'cdk diff' or 'cdk synth' instead, and ask the user to approve the deploy" ;;
        *:awscurl) aws_mfirst="$aws_x $aws_tag sends a signed AWS API request that changes state — a human approves every AWS change; use the aws CLI instead (reads pass), or ask the user to approve this one request" ;;
        *) aws_mfirst="$aws_x $aws_tag changes AWS through a deployment tool — a human approves every AWS change; preview it instead (sam deploy --no-execute-changeset, a change set or a plan), and ask the user to approve this one command" ;;
      esac ;;
  esac
done <<EOF
$aws_recs
EOF
# unreadable stages count, each, when the command names aws more often than the readable calls explain
# (words split on blanks, quotes, ;|&()=/$`{}<>,: — so ~/dev/aws-infra names no aws, ${A:-aws} does)
case "$aws_rc:$aws_recs" in 0:end|0:*"${aws_nl}end") ;; *) aws_extra=$((aws_extra+1)); [ -n "$aws_extrafirst" ] || aws_extrafirst="an aws command the guard could not read (walker failure)" ;; esac
if [ "$aws_extra" -gt 0 ]; then
  aws_x=${cmd//\\${aws_nl}/}; aws_x=${aws_x//\\/}; aws_x=${aws_x//\"/}; aws_x=${aws_x//\'/}   # a\ws, "a"ws, a''ws
  aws_k=$(printf '%s\n' "$aws_x" | command tr '[:space:];|&()=/$`{}<>,:' '[\n*]' | grep -ciE '^(.*[-+?])?(aws[0-9]*|awscli)$')
  if [ $(( ${aws_k:-0} - aws_explained )) -gt 0 ]; then
    aws_x=$aws_extrafirst; [ "$aws_extra" = 1 ] || aws_x="$aws_extra unreadable stages, the first $aws_extrafirst"
    aws_nmut=$((aws_nmut+aws_extra)); aws_mlist="$aws_mlist, $aws_x"
    [ "$aws_extraloop" = 1 ] && [ -z "$aws_mloop" ] && aws_mloop=$aws_extrafirst
    [ -n "$aws_mfirst" ] || aws_mfirst="$aws_extrafirst — the guard cannot read it and counts it as an AWS change, which a human approves; write the aws command literally instead (aws SERVICE OPERATION --profile P --region R), so the guard can tell a read from a change"
  fi
fi
if [ "$aws_nmut" -ge 2 ]; then
  deny "one AWS change per command: this command makes $aws_nmut (${aws_mlist#, }) — run them one at a time, each as its own command the user approves"
fi
[ -z "$aws_mloop" ] || deny "$aws_mloop runs inside a loop (for, while, repeat, xargs, parallel, watch, find -exec, a trap, yes into a shell), so one approval would cover many AWS changes — one AWS change per command; run each change as its own command (reads may loop)"
if [ "$aws_nmut" = 1 ]; then
  # a function or alias defined in the same command may run the change many times (quoted text
  # dropped; in the raw text only an unmistakable `f() {`, `function f {` or `alias [-gs] x=`)
  aws_x=$(printf '%s\n' "$cmd" | sed -E "s/'[^']*'//g; s/\"([^\"\\\\]|\\\\.)*\"//g")
  if grep -qE '(^|[^A-Za-z0-9_])function[[:space:]]+[A-Za-z_]|[A-Za-z_][A-Za-z0-9_:.-]*[[:space:]]*\([[:space:]]*\)|(^|[;&|({[:space:]])alias[[:space:]]+(-[A-Za-z]+[[:space:]]+)*[A-Za-z_]' <<EOF
$aws_x
EOF
  then aws_x=1
  elif grep -qE '(^|[^A-Za-z0-9_])function[[:space:]]+[A-Za-z_][A-Za-z0-9_:.-]*[[:space:]]*(\([[:space:]]*\))?[[:space:]]*[{(]|[A-Za-z_][A-Za-z0-9_:.-]*[[:space:]]*\([[:space:]]*\)[[:space:]]*[{(]|(^|[;&|({[:space:]'"'\""'])alias[[:space:]]+(-[A-Za-z]+[[:space:]]+)*[A-Za-z_][^=[:space:]]*=' <<EOF
$cmd
EOF
  then aws_x=1
  else aws_x=0
  fi
  [ "$aws_x" = 0 ] || deny "this command defines a function or alias around an AWS change, which may then run many times — one AWS change per command; run the aws command itself, once, as its own command"
  human_decision_defer "$aws_mfirst" "$aws_sub"
fi
# rule: aws secretsmanager get-secret-value|batch-get-secret-value|get-random-password | ssm get-parameter(s)|get-parameters-by-path|get-parameter-history | kms decrypt|generate-random | ec2 get-password-data | glue get-connection(s) (without --hide-password) | cognito-idp describe-user-pool-client (not piped directly into bare awsx redact) -> deny : prints a secret value; pipe the JSON output directly through bare 'awsx redact' instead
# rule: those secret reads with --query, an --output other than json, a stdout redirection, --debug (stderr neither discarded nor piped into the redactor), or an awsx function, alias, PATH, BASH_ENV or ENV change or a sourced file in the same command -> deny : each lets the secret past the redactor; drop it and pipe the JSON through bare 'awsx redact' instead
# rule: a secret-read operation name inside an interpreter, script, runner, wrapper or $-command stage -> deny : the guard cannot see where the secret goes; run the aws read plainly and pipe it through bare 'awsx redact' instead
# rule: aws lambda get-function(-configuration)|list-functions | ecs describe-task-definition|describe-tasks | batch describe-job-definitions|describe-jobs | apprunner describe-service | codebuild batch-get-projects|batch-get-builds | cloudformation describe-stacks|describe-change-set|describe-stack-instance | ec2 describe-instance-attribute --attribute userData | ec2 describe-launch-template-versions | autoscaling describe-launch-configurations (not piped into bare awsx redact as JSON, or with --debug, a stdout redirection or an awsx shadow) -> ask : may print environment variables or parameters holding secrets; pipe the JSON output through bare 'awsx redact' instead
# rule: aws configure set|import|add-model -> deny : edits the shared AWS config; pass --profile/--region per command instead, and ask the user to edit the AWS config
# rule: aws eks update-kubeconfig -> deny : kubeconfig is human-managed; pass --context on every command instead (see the k8s rule)
# rule: aws sso login|logout | login | logout | configure sso|sso-session -> ask : a human browser step (login or setup wizard); ask the user to run it in their own terminal instead
# rule: aws logs tail --follow|-f -> ask : never returns; pass --since and drop --follow instead
# shellcheck disable=SC2034  # every record field is named; not every loop reads all of them
while IFS=$'\t' read -r aws_kind aws_svc aws_op aws_prof aws_reg aws_flags aws_pipe aws_loop aws_args; do
  case "$aws_kind" in
    aws) ;;
    run|dyn)                                                       # a secret read hidden in code the walker cannot read
      case "$aws_args" in *secret*|*parameter*|*decrypt*|*random*|*password*|*connection*|*client*)
        if printf '%s\n' "$aws_args" | command tr "$aws_us" ' ' | grep -iqE "$AWS_SECRET_RE"; then
          deny "a secret read (awsx references/secrets.md list b) runs inside '$aws_svc', where the guard cannot see where the secret goes — run the aws read plainly and pipe its JSON output directly through bare 'awsx redact' instead"
        fi ;;
      esac
      continue ;;
    *) continue ;;                                                 # unk: part 06 decides; it passes here
  esac
  aws_out=json
  case ",$aws_flags," in *,output=*) aws_out=${aws_flags#*output=}; aws_out=${aws_out%%,*} ;; esac
  case "$aws_svc $aws_op" in
    "secretsmanager get-secret-value"|"secretsmanager batch-get-secret-value"|"secretsmanager get-random-password"\
    |"ssm get-parameter"|"ssm get-parameters"|"ssm get-parameters-by-path"|"ssm get-parameter-history"\
    |"kms decrypt"|"kms generate-random"|"ec2 get-password-data"|"glue get-connection"|"glue get-connections"|"cognito-idp describe-user-pool-client")
      case "$aws_svc:$aws_us$aws_args$aws_us" in glue:*"$aws_us--hide-password$aws_us"*) continue ;; esac
      case ",$aws_flags," in *,query,*)
        deny "aws $aws_svc $aws_op with --query can unwrap or rename the secret field past the redactor — drop --query, keep JSON output and pipe it through bare 'awsx redact' instead (narrow with jq after the pipe)" ;;
      esac
      [ "$aws_out" = json ] || deny "aws $aws_svc $aws_op with --output $aws_out drops the keys awsx redact masks by — drop --output (or pass --output json) and pipe through bare 'awsx redact' instead"
      case ",$aws_flags," in *,stdout,*)
        deny "aws $aws_svc $aws_op with its output redirected (> file, >&2, &>) writes the secret past the redactor — drop the redirection and pipe the JSON directly through bare 'awsx redact' instead (redirect after the redactor if you need a file)" ;;
      esac
      case ",$aws_flags," in *,shadow,*)
        deny "aws $aws_svc $aws_op in a command that defines an awsx function or alias, changes PATH, BASH_ENV or ENV, or sources a file — the redactor it pipes into may not be the real awsx; run the read on its own, piped through bare 'awsx redact'" ;;
      esac
      case ",$aws_flags," in *,debug,*)
        case ",$aws_flags," in *,stderr=null,*|*,stderr=pipe,*) ;; *)
          deny "aws $aws_svc $aws_op with --debug logs the response, secret included, on stderr past the redactor — drop --debug, or discard stderr (2>/dev/null) or pipe it into the redactor too (2>&1 | awsx redact)" ;;
        esac ;;
      esac
      [ "$aws_pipe" = "awsx redact" ] || deny "aws $aws_svc $aws_op prints a secret value — pipe its JSON output directly through bare 'awsx redact' (not --text, not ./awsx or another path, nothing in between) instead"
      ;;
    "lambda get-function"|"lambda get-function-configuration"|"lambda list-functions"|"ecs describe-task-definition"|"ecs describe-tasks"\
    |"batch describe-job-definitions"|"batch describe-jobs"|"apprunner describe-service"|"codebuild batch-get-projects"|"codebuild batch-get-builds"\
    |"cloudformation describe-stacks"|"cloudformation describe-change-set"|"cloudformation describe-stack-instance"\
    |"ec2 describe-launch-template-versions"|"autoscaling describe-launch-configurations"|"ec2 describe-instance-attribute")
      if [ "$aws_svc $aws_op" = "ec2 describe-instance-attribute" ]; then
        case ",$aws_flags," in *,userdata,*|*,cliinput,*) ;; *) continue ;; esac
      fi
      case ",$aws_flags," in *,query,*|*,stdout,*|*,shadow,*) aws_out=query ;; esac
      case ",$aws_flags," in *,debug,*) case ",$aws_flags," in *,stderr=null,*|*,stderr=pipe,*) ;; *) aws_out=query ;; esac ;; esac
      if [ "$aws_pipe" != "awsx redact" ] || [ "$aws_out" != json ]; then
        defer "aws $aws_svc $aws_op may print environment variables or parameters holding secrets — pipe its JSON output (no --query, no text output, no redirection or --debug) directly through bare 'awsx redact' instead"
      fi ;;
    "configure set"|"configure import"|"configure add-model")
      deny "aws configure $aws_op edits the shared AWS config — pass --profile and --region on each command instead, and ask the user to edit the AWS config themselves" ;;
    "eks update-kubeconfig")
      deny "kubeconfig mutation — kubeconfig is human-managed; pass --context <ctx> on every command instead" ;;
    "sso login"|"sso logout"|"login -"|"logout -"|"configure sso"|"configure sso-session")
      aws_n="aws $aws_svc"; [ "$aws_op" = - ] || aws_n="$aws_n $aws_op"
      defer "$aws_n is a human browser step (login or setup wizard) — ask the user to run it in their own terminal (e.g. aws sso login --profile P), then retry the read" ;;
    "logs tail")
      case ",$aws_flags," in *,follow,*)
        defer "aws logs tail --follow never returns — pass --since (e.g. --since 15m) and drop --follow instead" ;;
      esac ;;
  esac
done <<EOF
$aws_recs
EOF
return 0
