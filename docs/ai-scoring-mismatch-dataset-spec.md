# Spec: Mismatch-driven annotation dataset

**Status:** Functional requirements based on the approved pipeline proposal. Technical design and implementation are pending.

## Goal

Turn real scoring failures into a small, high-quality queue for improving the local ball detector. Use the difference between the frozen AI prediction and the submitted break to find evidence worth reviewing. A reviewer decides whether that evidence belongs in detector training, a tracking or scoring regression case, or a score-entry investigation.

V1 runs locally on completed dry-run or assist sessions. It reuses session JSONL, recordings and saved inference frames, and the existing Label Studio and YOLO workflow. Live score entry stays responsive and manual scores remain authoritative.

## Functional requirements

| ID | Acceptance criterion |
| --- | --- |
| MD1 | One post-session command produces a JSONL review queue and a Label Studio import bundle from a completed recorded session. It creates at most one case per committed entry per session. Reprocessing the same inputs does not duplicate cases or overwrite human review. |
| MD2 | Compare each submitted break with the prediction frozen before score input. Queue differing totals and classify missing or unavailable predictions separately. Record whether the score came from manual or AI-assisted entry and whether it was edited, corrected, or undone. Keep submitted and independently verified scores distinct. |
| MD3 | Each case links to its session, frame, run, entry, and frozen prediction when available. Include submitted points, predicted points or availability reason, inference version when recorded, and evidence timing and quality. Preserve enough provenance to find the original recording and reproduce the review. |
| MD4 | Include a small set of distinct, clear frames around the suspected change, such as before and after a pot and after a respot. Preserve a short clip or links to relevant recording spans for context. Prefer saved inference evidence when it identifies what the live scorer saw. When timing is uncertain, mark the footage as a candidate and leave exact alignment to review. When footage is missing or expired, keep the case and mark its evidence as unavailable. |
| MD5 | A reviewer can route a case to detector annotation, tracking or rules replay, score-entry review, or insufficient evidence. A case may have more than one cause. Detector tasks open with editable ball boxes and colours on clean images. Reviewers can add missed balls, remove false detections, correct colours, and reject unusable frames. Only human-reviewed usable annotations are eligible for the training export. |
| MD6 | Include a small sample of matching breaks and ordinary table views so the dataset covers normal play and can expose offsetting errors. Keep entire sessions separate between training and evaluation. Keep camera credentials out of exports and footage local by default. Use a table crop where it preserves the needed evidence. |
| MD7 | Smoke-test the workflow on one completed dry-run session, from a logged discrepancy through a reviewed annotation export. Demonstrate at least one case routed away from detector training, such as a missing view or disputed entry. |

## Examples

- A player submits **7** and AI suggests **2**. The reviewer sees a pink labeled as red and corrects the box class in Label Studio. The reviewed frames can enter detector training.
- The pink is potted and respotted while the table is blocked. The clip becomes a tracking regression case. The hidden ball provides no reliable box annotation.
- AI has no prediction before input because the feed stalled. The case records the missing prediction and capture reason. It remains reviewable if footage exists and counts as a failure if the break is independently confirmed and eligible for evaluation.

## Evaluation

Track ball detection and colour errors on reviewed frames separately from scoring accuracy. The rollout gate remains **over 90% exact break scores** on eligible, independently reviewed breaks from held-out sessions. Count missing or late predictions as failures for eligible breaks. Report sample size, coverage, and exclusion reasons. A mismatch-focused review queue is for diagnosis and should be kept separate from the representative evaluation set.

## Scope limits

V1 covers supported clean play. Automatic retraining or deployment, live annotation prompts, cloud upload, and new foul-handling behavior are outside scope. Sampling quotas, clip lengths, and the exact export schema are design decisions.

See [recording and dataset setup](record-your-next-game.md), [shot-mode tracking](shot-triggered-inference.md), and the [launch criteria](ai-break-scoring-prd.md).
