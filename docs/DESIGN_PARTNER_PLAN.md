# Ferro Designer as a design partner

**Proposed implementation plan · 1 January 2027**

The user directs a terminal agent. The agent consults Ferro Designer over MCP. Designer brings design judgment, produces alternatives, tests them and returns a recommendation with evidence. The desktop app is where the user can see that same work, pin feedback to a design and change course.

**The first release should prove continuity.** A person can begin in a terminal, continue in the app and return to the terminal without repeating the brief. The selected model, terminal process and open screen can all change. Designer's identity, the project and the decisions remain intact.

## What the first demo should feel like

1. **Terminal agent** — “Designer, review the Ferro Website header and hero. Preserve the theme switch and make the small layout easier to use.”
2. **Designer** — “I found the existing switch and its saved theme. I recommend keeping it. The bigger problem is where keyboard focus goes after Explore applications.” Designer links its observation to the supplied evidence and records what remains untested.
3. **User in the app** — “Keep the compact header. Show me two approaches to the hero.” The user pins the note to the selected revision.
4. **Terminal agent after reconnecting** — Reads the note, the current brief and the outstanding request. It can ask Designer to continue. It never needs to paste the history back in.

The first demo uses recorded findings. Live testing arrives in phase 3. Generating and comparing working directions follows in phases 4–6.

**How Designer should speak.** Lead with a recommendation and show the work that supports it. Push back when a request undermines a stated goal. Ask a focused question only when the answer would change the design. For example, if the terminal suggests hiding the theme switch to save space, Designer should explain the discoverability cost and offer a compact, keyboard-accessible alternative. A direct user correction takes precedence and appears in the next terminal update.

## Delivery map

| Phase | Deliverable | Depends on | Estimate |
| --- | --- | --- | --- |
| 0 | Reliable project and tool context | Existing builds | 1–2 weeks |
| 1 | One Designer identity and shared conversation | 0 | 2–3 weeks |
| 2 | Delegated jobs, feedback and approvals | 1 | 3–4 weeks |
| 3 | Evidence from real screens and interactions | 2 | 3–5 weeks |
| 4 | Creative direction, memory and brand assets | 3 | 3–5 weeks |
| 5 | Working components and source handoff | 3 | 4–6 weeks |
| 6 | One coordinated website and native product | 4 and 5 | 3–5 weeks |
| 7 | Specialist review and bounded refinement | 6 | 2–4 weeks |
| 8 | Cross-platform verification and rollout | 7 | 3–6 weeks |

**Planning assumptions.** Start on macOS with one terminal client and the local web preview. Two teams can work in parallel on phases 4 and 5. Start sibling-product contract work in phase 0. With compatible provider releases available, the first demo is roughly 3–5 weeks, a live review pilot 9–14 weeks and the full sequence 21–35 weeks. These are planning ranges. Re-estimate after phase 0 and the pilot. Track upstream release delays separately.

**Release decisions.** After phase 1, assess whether it feels like the same collaborator on both surfaces. After phase 3, decide whether a reviewer can reproduce the findings. After phase 6, review identity and function together. Phase 8 expands support only where the same checks pass.

## Phase 0 — Establish a trustworthy starting point

**Owner** · Designer platform and plugin maintainers

The reviewed development server listed 157 tools, the installed server 147 and the chat exposed 96 names directly. Both servers reported `0.3.0`. The installed `ds_upsert_component` schema lacked markup, styles and properties. Treat these observations as a starting snapshot, never as permanent counts.

- Reconcile the preview branch with the shared header and isolated interface tests on `develop`. Coordinate with the owners of `feat/repo-to-site` and Forge tuning. At inspection the site worktree had unresolved merge conflicts. Preserve their work and test it after integration. Conversation work can proceed independently behind a feature flag.
- Compare actual CLI, MCP, installed plugin and native schemas, required arguments, effects and representative results. Add a build and catalog fingerprint. Distinguish available, requires running app, needs sign-in, needs approval and unsupported.
- Resolve project, repository revision, bound system, active document, URL, viewport and model availability once per request. Explicitly surface conflicts. Fix the observed `ds-inspect` disagreement with scoped `ds_get`. A project request must never fall back to a global thread.
- Give the model a small task-specific tool list with exact schemas on demand. Keep direct low-level tools. Check permission at execution even when discovery succeeds.

**Exit test.** With Ferro Core open and the website selected, the CLI, MCP and native client agree on Ferro Web and its fixture counts. A stale plugin explains which inputs are missing. A failed context check causes no edit.

## Phase 1 — Give Designer a persistent identity

**Owner** · Designer conversation and macOS teams

- Define a versioned identity that explains Designer's specialty, taste, limits and style of critique. Separate it from the project brief, user preferences, model choice and temporary job context. Replay the same briefs against two providers and evaluate evidence, constructive disagreement, consistency with approved decisions and honest uncertainty. Allow wording and creative choices to vary.
- Extend the scoped archives behind `assistant_ask`. Add explicit project and thread selection, ordered event reads, participant attribution and a durable receipt before model execution. Serialize writes per thread across live and headless paths. Migrate a copy of the old archive and retain rollback data.
- Make `designer_brief`, `designer_consult` and `designer_converse` the terminal's starting points. Distinguish a terminal posting its own update from a question that calls a model. Prevent recursive delegation to Designer.
- Reuse the Assistant dock. Show the brief, participating terminals, messages, selected design and pending question. Let a person join, annotate a specific artifact revision or redirect the work. Return new events to the terminal by cursor. Keep the workspace usable at narrow widths.

**Exit test.** Two terminal sessions and the native app see the same ordered thread after a restart and model switch. Changing tabs mid-response cannot move an answer. A duplicate request produces one response. A late result cannot recreate a cleared thread. With no model, the history remains readable.

## Phase 2 — Delegate work and retain user control

**Owner** · Designer runtime and native controls

- Add short-lived start, progress and control requests. Store each job and its checkpoints in Designer. A terminal disconnect must not lose work. Use one worker lease per job. If no capable worker is running, show the prerequisite instead of reporting activity.
- Track queued, running, waiting for input, waiting for approval, paused, completed, cancelled, failed and interrupted states. Persist the next action and its outcome. Reconcile uncertain work after a crash before retrying it.
- Give each job its own cancellation and bounded tool, time and spending limits. The existing CLI processes MCP calls serially, so return the job receipt before work runs. Keep progress and cancellation responsive during a slow model call.
- Show current work, preview, decisions and completed outputs in the same thread. Persist each approval against the exact job, action, inputs, revision and expiry. Let the user approve, reject, pause or take over. Invalidate approvals on scope changes. A participant label or chat message never grants authority.

**Exit test.** Disconnect during a draft, reconnect and collect one result. Restart while two approvals are pending. Reject one and cancel the other without affecting a third task. No cancelled task writes a late change or repeats a paid operation.

## Phase 3 — Give Designer evidence from real use

**Owner** · App Designer with Ferro Desktop and Ferro Capture

- Verify and reuse the site branch's `app_capture`, `app_interact`, `app_diagnostics` and `app_accessibility`. Align clean screenshots, DOM or accessibility nodes, labels, bounds, display scale, route, revision and input state. Match a target uniquely or request a fresh observation.
- Use Desktop's window state for a scoped native screenshot and accessibility tree. Run real keyboard tests separately from simulated page events. Wait for a visible outcome after each input. Use Capture to compare matching images and highlight changed regions. Read the comparison verdict even if the tool call succeeded.
- Give a vision-capable model the approved image or crop alongside measurements. Label metrics-only fallback. Separate reproducible defects from aesthetic advice. Link each finding to a target, expected outcome, actual result, image and retest.
- Introduce `designer_review`. Compare responsive widths, themes, keyboard order, long copy, missing content, loading and error states, contrast and reduced motion. Keep personal content out of shared captures. Use one selected window, local processing by default and explicit consent for external image analysis.

**Exit test.** On the recorded website build, verify theme switching and reload at 390, 820 and 1440 px in both themes. Detect the lost keyboard focus after “Explore applications” and the 11 px mobile heading-box overlap. A corrected fixture clears both. Replay one native flow and demonstrate an honest result when capture permission is unavailable.

## Phase 4 — Develop creative direction and brand memory

**Owner** · Design systems and Asset Forge with Ferro Memories, Web and Disk

- Link the design lessons, trials and brand records from the site branch to a brief covering audience, goals, content, visual references, typography, motion, voice and exclusions. Use authorized local references first. Add optional Figma references and Mobbin flows through Ferro Web with source attribution and explicit paid-use limits.
- Add `designer_explore`. Produce two or three meaningfully different directions using identical content. Compare composition, type hierarchy, imagery, motion and interaction. Let the user select layers, pin regional feedback and explain a rejection. Preserve the alternatives.
- Keep experiments local to the project. Promote approved decisions into Memories with scope, evidence, expiry and a way to supersede or forget them. A rejected option for one brand must not become a universal rule.
- Reuse brand boards, marks, characters, image refinement and existing icon exports. Add parent revisions, locked geometry, material and color constraints, usage rights and explicit asset roles. Support raster and vector marks consistently. Ask Disk for duplicates and sizes first, then add usage and derivative tracking through its own release.

**Exit test.** Select a hero from one direction and navigation from another. Reopen the brief through a different model. It preserves the approved choices and correct logo without leaking them into a second brand. Missing rights, variants and stale artwork are visible.

## Phase 5 — Compose working interfaces and hand off source

**Owner** · Designer component and repository teams with Ferro UI, Theme and Charts

- Distinguish a description, a renderable specimen and a working component. Index source locations, breakpoints, slots, typed inputs, state and callbacks. Import the website's real `ThemeSwitch` and `HeroSection`. At the original audit, none of the eleven website component records was placeable.
- Begin with React and TypeScript. Bind events to existing handlers and routes. Use Ferro UI's specimen output and structural audit, Ferro Theme's validated patches and Ferro Charts with realistic series. Add a SwiftUI path with a running native fixture. A representation alone cannot verify native behavior.
- Offer an isolated draft for layouts and states. Produce a reviewable page diff with imports, actions, tokens and assets. Keep placement guidance for unsupported stacks. Return unresolved bindings explicitly. The terminal agent owns applying changes in the target repository under its project's permissions.
- Add `designer_handoff` with the selected revision, visual references, component mapping, asset manifest, proposed files, acceptance tests, open issues and rollback instructions. Re-read the target revision before applying. Retest a clean build with all overlays and injected styles disabled.

**Exit test.** One real theme control survives the handoff with its callback, label, focus and saved state intact. A conflicting source edit stops the patch. Both the website and a native specimen render the intended tokens. A failed build leaves the last approved version available.

## Phase 6 — Deliver one identity across a product family

**Owner** · Designer product team with the owners of each pilot repository

- Use the Ferro website, a native welcome or settings screen and an icon family as the first end-to-end release candidate. Combine the two parallel tracks. Compare the same user task and content in each direction, then approve one versioned identity.
- Carry approved roles into the app icon, wordmark, favicon, social card, hero artwork, illustrations and motion. Verify 16, 32 and 128 px icons, both themes and native compact and expanded layouts. Include responsive raster exports, SVG, native catalogs and a static fallback for 3D. Validate GLB and USDZ when required by the destination.
- Use the repository brief and site starter from the site branch. Link product claims to source evidence. Have Desktop operate a real workflow and Capture produce reviewable screenshots and a short demonstration. Check redaction, copy accuracy and intended asset use before sharing.
- Stage a website handoff and a separate native handoff. Pin both to the approved brand revision. Show where one identity change propagates and allow a single destination to defer adoption.

**Exit test.** Change a mark once. Designer identifies every affected pilot surface, prepares consistent variants and detects an intentionally outdated favicon. The user can decline one destination without changing the others. Rebuilt products pass the same journeys as the approved previews.

## Phase 7 — Coordinate specialists and refine within limits

**Owner** · Designer routing with Harness Detection, ACP and AI Studio

- Keep Designer as the single participant speaking to the user and terminal. Route creative direction, brand, UI, UX, illustration, motion, accessibility, implementation and independent review to capable models as needed. One lead owns changes and reconciles disagreements.
- Distinguish installed, runnable and suitable models. Check vision, generation, privacy, cost and latency requirements. Preserve local and pinned-model choices. Report reduced capability when a provider is absent.
- Retain direct routes while ACP proves session initialization, streaming, cancellation and approvals. Feed real job events into AI Studio only after its prototype provider has a tested replacement. Optional integrations must not block the single-model workflow.
- Support Director mode with review at each stage and bounded parallel exploration for independent drafts. Start with at most two automatic refinement passes per approved scope. Stop on regression, no improvement, conflicting evidence, budget exhaustion or a user stop. Save a comparison and restore the best approved draft.

**Exit test.** Simulate an unavailable model, contradictory reviews, a repeated edit and budget exhaustion. The user sees a single recommendation with evidence and unresolved concerns. No extra spend, recursive calls or duplicate writes occur after the limit.

## Phase 8 — Verify, release and improve

**Owner** · Designer release team with Ferro Workflows and Marketplace

- Run repeatable journeys, schema checks, visual baselines and install tests in isolated CI. Use approved fixtures and stable fonts. Mask only documented dynamic regions. Report pixel differences alongside semantic outcomes. Keep subjective design feedback advisory.
- Test the installed plugin from two terminal clients, the macOS app, headless operation and supported Windows and Linux hosts. Publish a capability matrix. Require a real prompt, resume, cancel and handoff test before claiming a host supports the full workflow.
- Roll out through internal fixtures, a private pilot, an opt-in preview and a stable release. Keep the old tools and archives readable. Disable new job creation, drain or stop workers and restore the prior compatible build if migrations, scope isolation or approvals fail.
- Track duplicate effects, interrupted-job recovery, wrong-project writes, time to first useful recommendation, cost per accepted revision and false visual alarms. Review only user-approved outcomes for reusable lessons.

**Exit test.** A fresh installation completes the pilot without manual tool discovery. Replayed requests have zero duplicate effects, no test crosses project boundaries and the previous build can reopen a preserved archive. Show evidence for every supported host and list remaining limitations.

## How the terminal collaborates with Designer

These are proposed MCP entry points. Register each once in `StudioCapabilityCatalog`, with corresponding CLI and native actions. Keep `assistant_ask` available for existing read-only consultations. Preserve the low-level tools for precise tasks.

| Operation | Request | Result |
| --- | --- | --- |
| `designer_brief` | Project, outcomes, constraints, references | Thread, scoped brief revision, open questions |
| `designer_consult` | Thread and design question | Recommendation, rationale, alternatives, evidence and limitations |
| `designer_converse` | Thread, message, optional artifact anchor and reply intent | Accepted event and optional response request |
| `designer_delegate` | Brief revision, task, allowed effects, budget and acceptance tests | Durable job receipt and next checkpoint |
| `designer_progress` | Thread or job and last cursor | Ordered updates, decisions, artifacts, state and next cursor |
| `designer_explore` | Brief, directions, fixed content and target sizes | Job receipt, then a comparison board with selectable layers |
| `designer_review` | Build, target, scenarios and baseline | Findings, reproduction steps, visual evidence and retest results |
| `designer_handoff` | Approved revision and destination | Versioned design package, proposed diff and verification instructions |

**Control path.** Add a narrow job control action for pause, resume and cancellation. Introduce cursor reads in phase 1 and job status in phase 2. Keep approval decisions in trusted native controls initially. A terminal can relay feedback and surface a pending decision without granting itself approval.

**Shared records.** Use named, versioned contracts for a brief, thread event, job, decision, artifact revision and handoff. Bind every request to its project, scope, caller and request ID. Keep actor identity separate from grant checks. Reference large artifacts through authorized local handles. Use redacted summaries in event history.

**Replay rule.** On an identical retry, return the existing receipt. A changed payload with the same request ID is a conflict. A lost reply triggers a lookup. If completion of a write is uncertain, pause for reconciliation. A newer user decision supersedes pending drafts based on the old revision.

**Authority.** The user sets direction and permissions. The terminal owns implementation in its workspace. Designer owns design artifacts, critiques and proposals. Preserve existing confirmation requirements for local patch application, destructive actions, remote sync and publishing. A model cannot widen access or turn an editorial approval into permission to ship.

## Product ownership and handoffs

| Product | Reuse first | Extension to request from its owner |
| --- | --- | --- |
| Ferro Designer | Assistant dock, scoped conversations, live bridge, tool catalog, preview and Forge | Identity, jobs, comparison boards and handoff contracts |
| Ferro Desktop | Native window tree, screenshot, element actions and waits | Repeatable scenarios with real keys, viewport control and verified outcomes |
| Ferro Capture | File comparison, heatmaps, OCR, annotations and recordings | Stable window captures, regional comparisons, motion and reusable reference boards |
| Ferro Memories | Scoped decisions, preferences, search and supersession | Evidence-linked visual decisions with explicit project and brand scope |
| Ferro UI and Theme | Specimen renderer, structural audit and theme checks | Matched native and web state fixtures, token-to-control links |
| Ferro Charts and JS | Real series, SVG output and limited expressions | Data-driven interactive specimens with a constrained expression evaluator |
| Ferro Web | Authenticated service adapters and screen search | Flow and collection retrieval with attribution and account readiness |
| Ferro Disk | Duplicate and file-size analysis | Asset usage, parentage, similarity and missing derivatives |
| Harness Detection and ACP | Discovery and transport contracts | Runnable capability checks and verified session lifecycle |
| Ferro AI Studio | Review and approval interface concepts | Live specialist jobs and evidence from Designer |
| Ferro Plugger, Workflows and Marketplace | Versioned contracts, CI and plugin distribution | Cross-product fixtures and installed catalog checks per release |

**Integration rule.** Open a dedicated workstream in each owning repository with a minimal reproducer, expected typed contract, verification command and boundary. Consume released, pinned outputs. Designer coordinates the work. Capture and desktop automation stay in their respective products. Track implementation milestones and evidence in Northstar when execution begins.

## First implementation queue

| Order | Small change | Failing test to write first |
| --- | --- | --- |
| 1 | Record a fixture for a website bound to a different system than the open editor | A scoped CLI read and an MCP read disagree, or a missing project reads global history |
| 2 | Compare actual installed tool schemas and results | An older component schema passes a name-only parity check |
| 3 | Add scoped thread reads, stable event IDs and a single writer | Two clients interleave messages or a retry appends twice |
| 4 | Add brief, consultation and message-only updates | A terminal posting feedback accidentally invokes another model |
| 5 | Connect the native dock and restore after restart | A late reply follows the selected tab or revives a deleted thread |
| 6 | Demonstrate the first release with two terminal sessions and one native user | The second session cannot recover the latest decision and next action |

**Every phase.** Confirm each new test fails for its intended reason, implement the smallest change, then refactor while green. Run the full regression suite, isolated native interface tests, catalog parity, UI action coverage, live reload and wizard sync. Include `ferro check --json .`, `ferro test .`, `node .rules/sync.mjs --check` and `ferro-designer capabilities --json`. Compare actual installed behavior as well as the declared parity percentage. Record the build, fixture, evidence, limitations and rollback result before advancing.

**Source landmarks.** Start with `Tools/RepairedTools.swift`, `ConversationStore.swift`, `StudioStore.swift`, `Tools/StudioLiveBridge.swift`, `StudioCapabilityCatalog.swift`, `Tools/AssistantToolLoop.swift` and `VisualCritiqueService.swift` in the macOS Designer kit. Check the site branch's `Tools/PageStageTools.swift`, `Tools/BrandTools.swift`, `Tools/KnowledgeTools.swift`, `Tools/TrialTools.swift` and `Tools/SiteTools.swift` against the integrated build before scheduling replacements.
