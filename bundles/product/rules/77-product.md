## Product work
- **Agents draft; humans decide.** PRDs, epic breakdowns, roadmap placements, priority scores
  and release notes are drafts for the human. Rank, Priority, due dates and fixVersions are
  human decisions: the agent never sets them on its own initiative; it prints the exact
  command, and runs it only on the user's explicit request in the main thread. The same holds
  for roadmap dates and every publication (creating or pushing a tag, a GitHub/GitLab release,
  sending mail or announcing in a channel); a draft is left for the user, never published.
- **Every artefact you create carries provenance**: tickets and issues the
  `{{ core.agent_labels.drafted }}` label (sub-tickets of worked tickets
  `{{ core.agent_labels.created }}` + `{{ core.agent_labels.worked }}`), Google Docs and Sheets
  the Drive marker `agent_provenance` that `gdoc create` stamps. Edit a human artefact only
  through its CLI's prompt; never strip or forge a marker.
- **Closing keywords in source text become mentions.** When a ticket body, MR/PR description or
  commit message you summarise says `Closes KEY` or `Fixes #N`, write the bare `KEY` or `#N`
  (e.g. `{{ core.ticket_example }}`) in the PRD, epic or release notes; never emit a closing
  keyword.
- Prioritisation scores follow `product.prioritisation.model` and show their inputs (reach,
  impact, confidence, effort for RICE) so the human can change one and re-rank; an input you
  could not source is marked as an assumption, never invented silently.
- Release notes are built from merged MRs/PRs and closed issues between two refs, grouped by
  `product.release_notes.categories` in their order; an item you cannot place goes under Other,
  never dropped.

A repository's own instructions for the same action replace this block.
