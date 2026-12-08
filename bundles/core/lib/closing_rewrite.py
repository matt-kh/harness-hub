#!/usr/bin/env python3
"""Rewrite closing keywords to bare mentions and @mentions to code. Stdlib only, 3.9+.

The product renderers (release notes, PRDs) turn model-written text into Markdown that may land
in an issue, a PR/MR body, a release or a Google Doc. There a closing keyword ("Fixes #12",
"Closes PROJ-123") would close or transition the item as a side effect, and an @mention would
notify someone. One chain serves them all (principle 10): each renderer carries an inlined copy
of the block between the `>>> closing_rewrite` / `<<< closing_rewrite` markers below;
bundles/core/tests/run.sh (sync_inline.py --check) fails when a copy drifts from this file.
The block imports nothing: the renderer imports `re` before it.

The keyword set is the gitlab guard's: CLOSING_KEYWORDS is written exactly as the keyword
alternation of CLOSE_RE in bundles/gitlab/guard.d/40-gitlab-closing.sh; tests/unit/
test_closing_rewrite.py compares the two texts, so they cannot drift.

API (inside the block):
    CLOSING_KEYWORDS  the guard's alternation (any case at match time)
    CLOSING_RE        keyword, optional colon, optional "issue(s)" word, then a reference: #N,
                      project#N, group/project#N, an issue, MR/PR or work-item URL, or a
                      Jira-style key; group "ref" is the bare reference
    MENTION_RE        @login and @group/team (not an e-mail address, not already in code)
    Rewriter()        callable rw(where, text) -> text with every closing keyword + reference
                      rewritten to the bare reference (repeated until stable) and mentions as
                      `@login`; rw.done lists (where, original, bare) for each rewrite
"""
import re

# >>> closing_rewrite
# The closing keywords, written exactly as the keyword alternation of CLOSE_RE in
# bundles/gitlab/guard.d/40-gitlab-closing.sh (tests/unit/test_closing_rewrite.py compares the
# two texts); matched in any case, then an optional colon and an optional "issue(s)" word.
CLOSING_KEYWORDS = r"[Cc]los(e|es|ed|ing)|[Ff]ix(es|ed|ing)?|[Rr]esolv(e|es|ed|ing)|[Ii]mplement(s|ed|ing)?"
_CLOSING_REF = (r"(?:https?://[^\s)\]>]+/(?:issues|pull|merge_requests|work_items)/\d+"
                r"|[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)*#\d+"
                r"|#\d+"
                r"|[A-Z][A-Z0-9_]*-\d+)")
CLOSING_RE = re.compile(r"\b(?i:" + CLOSING_KEYWORDS + r")\b:?\s+(?i:issues?\s+)?(?P<ref>" + _CLOSING_REF + r")(?![\w-])")
# @login / @group/team mentions notify people when the text lands in an issue, a PR/MR, a
# release or a document: written as code (`@login`), never as a live mention. An e-mail
# address is no mention.
MENTION_RE = re.compile(r"(?<![\w.`@/])@([A-Za-z0-9](?:[A-Za-z0-9_.-]*[A-Za-z0-9_])?(?:/[A-Za-z0-9_.-]+)?)(?![\w`@])")


class Rewriter:
    """Rewrite closing keyword + reference to the bare reference, remembering each rewrite."""

    def __init__(self):
        self.done = []

    def __call__(self, where, text):
        def sub(m):
            self.done.append((where, m.group(0), m.group("ref")))
            return m.group("ref")
        # repeat until stable: removing one keyword can bring the next in front of a reference
        # ("Fix fixes #1" -> "Fix #1" -> "#1"); five rounds cover any real text
        for _ in range(5):
            new = CLOSING_RE.sub(sub, text)
            if new == text:
                break
            text = new
        return MENTION_RE.sub(r"`@\1`", text)
# <<< closing_rewrite
