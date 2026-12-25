# Silk implementation plan

The [README](README.md) defines product scope and security expectations. This plan breaks the first milestone into changes that can be reviewed and tested independently. Update the status and evidence in the same pull request as each change.

## Milestone 1 · Local proof of concept

**Exit test.** With both devices offline, create a protected PNG from a local image, transfer the original file, and reveal it on a second supported device with the shared passphrase. Verify that the wrong passphrase and a damaged payload reveal no text. Keep and reopen an app-owned image, then delete it and verify that the source and exported copies are unchanged. Repeat with the option to keep a sanitized photo.

### Baseline on main at `294c8b5`

| Working at baseline | Evidence | Gap at baseline |
| --- | --- | --- |
| Create from Photos, normalize a copy, check UTF-8 capacity, confirm a passphrase, protect and share a PNG | [Create workflow](Silk/ContentView.swift) and [photo model](Silk/PhotoImportModel.swift) | Camera capture and device transfer checks |
| Import from Photos, enter a passphrase, and display a successfully decrypted message | [Reveal workflow](Silk/RevealWorkflow.swift) and [receiver](Silk/SilkMessageRevealService.swift) | Import reads header bytes but defers format checks until the passphrase step |
| Version 1 container, authenticated encryption, seeded embedding and lossless PNG round trips | [Swift tests](SilkTests/SilkTests.swift) | Compatibility fixtures, device calibration and workflow tests |
| Required iOS simulator check on PRs to main and CI on pushes to main | [Workflow](.github/workflows/ci.yml) and [baseline run](https://github.com/toddk/silk/actions/runs/51800371902) | The original 24 tests exercise core services more than user workflows |

The current app works in memory. Closing a workflow discards its current state. There is no durable Silk library or deletion feature yet.

### Implementation sequence

#### 1A · Check a received image before asking for a passphrase

- [x] [Reveal](Silk/RevealModel.swift) checks the PNG, supported header, work factor and declared container size against actual image capacity using the existing parser. The file format stays unchanged.
- [x] Keep an invalid selection on the image step with a useful error. A failed or canceled replacement clears the previous selection.
- [x] Cover ordinary PNGs, tiny images, unsupported headers, invalid lengths, exact capacity and failed replacement in [RevealImportTests](SilkTests/SilkTests.swift). The header remains unauthenticated until reveal. A wrong passphrase or modified encrypted body must still fail there.

**Device check still needed.** In Photos, choose an ordinary PNG and verify that Continue stays disabled. Choose an original Silk PNG and verify that Continue leads to passphrase entry. Go back and replace it with an invalid image. Verify the old preview disappears and the user can choose again.

#### 1B · Limit sensitive information on screen

- [x] Keep launch and Home open. [Cover Create and Reveal](Silk/WorkflowPrivacy.swift) on inactivity and detected screen capture. Require Face ID, Touch ID or the device passcode to resume a backgrounded workflow. Let the user discard the session without unlocking it.
- [x] Require a fresh shared passphrase per operation. [Show text only while held](Silk/RevealWorkflow.swift), disable text selection and copying, and clear it 15, 30, 60 (default) or 120 seconds after decryption. The deadline keeps running while hidden or locked.
- [x] Add a [skippable walkthrough](Silk/SilkWalkthrough.swift) with replay from Home. Save only its completion flag and the viewing interval.
- [x] Exercise unlock failures, interruption, late results, replacement, reset, hold, release and expiry with [workflow privacy tests](SilkTests/WorkflowPrivacyTests.swift) and [Reveal tests](SilkTests/SilkTests.swift).
- [ ] Verify app switcher previews, system pickers, recording, accessibility and authentication on physical devices.

**Simulator evidence.** All 38 Swift tests passed on iOS 27.2. A separate temporary UI test exercised Skip, replay, Back, completion, backgrounding and discard in both workflows. It verified that the locked screen removes the underlying photo controls from the accessibility hierarchy.

**Device checks.** Skip and replay the walkthrough, then relaunch and check the viewing preference. Open Photos and cancel. In Create, switch away with a draft, inspect the app switcher, cancel authentication, then try the passcode fallback. Verify the draft survives unlock and disappears on discard. Repeat in Reveal while holding, during recording or mirroring, and across the time limit. Check VoiceOver, long messages and large text. Verify expiry returns to passphrase entry even after a long background interval.

**Later decision.** Consider optional Keychain storage with biometric access separately. Device authentication currently protects a live session and never supplies the shared passphrase.

#### 1C · Complete capture and verify transfer

- [ ] Add camera capture to Create using the existing normalization and capacity checks. Handle unavailable cameras, permission denial and cancellation. Confirm the original asset stays unchanged.
- [ ] Test Photos and the share sheet with an original PNG on two devices. Record device, OS, route and outcome for AirDrop, saving and reimporting, and a converted copy. Explain any route that changes the image. Check offline operation with locally available assets.

#### 1D · Keep and delete local images

- [ ] Decide whether saving is explicit or automatic, what metadata is necessary, file protection and backup policy, and how long copies live. Review these choices before adding storage.
- [ ] Add a local library behind a small storage interface. Reopen a saved PNG through Reveal and require the passphrase again. Check the files, index, thumbnails and logs for unintended plaintext or credentials.
- [ ] Delete all associated app-owned data. Test restart, a missing file, a failed write and interrupted deletion. Surface incomplete cleanup and allow retry. Verify external originals and exports remain untouched.

#### 1E · Keep a photo without its message

- [ ] Agree on the visual changes allowed for a sanitized copy. Verify the replacement can be opened as an image and no supported decoder recovers the message, including with the original passphrase. A damaged header alone is insufficient evidence.
- [ ] Verify the replacement before removing the app-owned encoded copy. Test failures at each step, including a restart. Explain which copies Silk cannot erase.

#### 1F · Validate the proof of concept

- [ ] Keep a version 1 compatibility fixture with synthetic data and expected results. Cover Unicode normalization, known-answer tests, malformed inputs and authenticated failures.
- [ ] Choose supported devices. Measure key derivation against the README’s 250–500 ms target, end-to-end reveal time and peak memory near the image limit. Record measurements before changing work factors or compatibility bounds.
- [ ] Run the exit test, VoiceOver, large text and memory-pressure checks. Record device and OS versions, results, and unresolved limitations. Keep real messages, photos and passphrases out of test artifacts.

## After the proof of concept

**Milestone 2 · TestFlight pilot (proposed).** After the exit checks pass, decide on a stable bundle ID, signing ownership, release approval and tester scope. Separate release credentials from pull requests. Verify a tagged build can be installed, updated and used offline before expanding distribution.

**Later product decisions.** Evaluate recipient identities and key distribution before contacts or author verification. Review privacy, consent, retention and service ownership before accounts, sync or managed delivery. Consider additional media formats only against documented transfer requirements and compatibility tests. Each of these needs its own scope decision.
