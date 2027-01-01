# Designer pilot and recovery

## What each host can do

| Host | Available | Limits and evidence |
| --- | --- | --- |
| macOS on Apple silicon, app open | Briefs, conversation, model-backed drafting through a connected provider, job progress, native decisions, pause, resume and cancellation | The job tests use a controlled model. Verify a real provider and an end-to-end handoff before expanding a pilot. |
| macOS CLI and stdio MCP, app closed | Read context, write a brief, post a note without requesting a reply, resume history, check project intake, record pilot outcomes and stop or drain the queue | Starting a delegated job and controlling an individual job require the app. A drain can wait until the app reopens. |
| macOS on Intel | The plugin launcher recognizes an Intel runtime | The published bundle targets Apple silicon. Intel has no verified pilot run. |
| Linux GTK4 | Core bridge and storage helpers have headless tests | The shell has no connected prompt, Designer screens or distributed CLI runtime. |
| Windows WinUI 3 | Shell and bridge source | No distributed runtime or verified prompt, resume, cancellation or handoff. |

A program name in a launcher or manifest does not establish host support. Qualify each host with a fresh install, a real prompt and answer, a resume from another client, cancellation during a request and a reviewed handoff in a disposable project. Record the host, runtime and result of each step.

## Control one project's queue

Use the same local data directory in both clients. Replace `site` with the exact project ID. The CLI and MCP share these operations.

| CLI | MCP | Effect |
| --- | --- | --- |
| `designer rollout` | `designer_rollout` | Read the current mode, unfinished count and aggregate measurements. |
| `designer rollout-set` | `designer_rollout_set` | Set the queue to `open`, `drain` or `stop`. |
| `designer rollout-record` | `designer_rollout_record` | Add one reviewed pilot observation. |

The queue starts open. A change requires explicit confirmation and an unused request ID. Repeat the same request from the same client after a disconnect. The reply gives the current mode and marks the retry with `replayed: true`. Reuse with different inputs fails. External write restrictions still apply.

```sh
ferro-designer designer rollout --project site --json
ferro-designer designer rollout-set --project site --mode drain --request-id hold-1 --confirm --json
```

Drain blocks new delegated jobs and lets accepted jobs finish. A paused draft or pending approval still needs a decision. Use `designer progress` for individual jobs and wait until `unfinished` reaches zero. Retrying an accepted request still returns its original receipt.

Use stop when a draft must not reach the conversation. It cancels unfinished work for this project, invalidates approvals, discards unpublished drafts and ignores late replies. Already posted messages stay in place. A provider may continue work or charge for a request it already received. Reopening accepts new jobs and leaves cancelled jobs closed.

```sh
ferro-designer designer rollout-set --project site --mode stop --request-id halt-1 --confirm --json
ferro-designer designer rollout-set --project site --mode open --request-id restart-1 --confirm --json
```

The switch governs `designer_delegate` jobs. Direct conversations and other tools have separate controls. Close older workers before using the switch, since an older version may ignore the policy.

## Read pilot measurements

The job ledger supplies counts, the number of distinct jobs retried and the median time from admission to a completed draft. The duration includes waits for approval. `duplicate_dispatches` counts extra started job records with the same project, thread and request ID. It cannot detect provider-side retries.

A reviewer can record numbers from one pilot run after checking the evidence. Use a new request ID for each run and omit fields that were never measured. No prompt, image or feedback text is required. The command writes locally.

```sh
ferro-designer designer rollout-record --project site --request-id run-1 \
  --duplicate-effects 0 --wrong-project-writes 0 --interrupted-jobs-recovered 1 \
  --false-visual-alarms 0 --seconds-to-first-useful-recommendation 18 \
  --cost-usd 0.40 --accepted-revisions 2 --confirm --json
```

Counts sum the reported observations. Time to a useful recommendation is the median of reviewer timings. Always supply observed cost and accepted revisions together. Cost per accepted revision divides total reported spend by total acceptances, including spend on runs with zero acceptances. A missing measurement or zero denominator produces `null`. Keep subjective findings advisory. Only reuse a lesson after the person has approved it.

## Verify and recover

1. Begin with disposable fixtures, then a private pilot and an opt-in preview. Require the checks below before a stable release. Save a complete copy of the data directory and the prior compatible build before upgrading.
2. In the Swift test suite, `DesignerRolloutInstallTests` stages the plugin launcher and compiled CLI in a temporary directory. Independent CLI and MCP processes check replay, cross-project isolation, a closed app, rollout policy and a preserved archive. `DesignerContextTests` compares the two tool schemas. `DesignerJobRuntimeTests` exercises pending approvals, delayed answers and recovery.
3. For visual checks, keep the viewport, theme, font files and input data fixed. Record the changed pixels and the interaction outcome separately. Document any dynamic region before excluding it. A visual difference requires review.
4. On a migration, isolation or approval failure, stop intake for each affected project. Stop unfinished work when safety is uncertain. Close the app and all clients before restoring a separate copy of the prior data with the compatible build. Keep the upgraded data intact for investigation.
5. The first migration of an existing version 1 conversation saves a sibling `.json.v1-backup` file. To verify a single archive, copy that backup to the corresponding `.json` path in an isolated copy of the prior project. Run the previous build's `assistant-threads --scope project --project site --data-dir <copy> --json`. Check the active thread, titles and message counts. The backup predates new messages and covers only that conversation. Restore the complete pre-upgrade copy for a full rollback.
