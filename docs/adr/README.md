# Architecture decision records

An architecture decision record (ADR) explains one decision: the problem, what we chose, what we rejected and what follows.
AGENTS.md holds the day-to-day rules; these records hold the reasons behind them.

## How to use them

- **Before starting a task,** read this index. Do not work against an Accepted record.
- **To change a decision,** copy `Template.md` to the next number, set the status to Proposed, and get the team's approval. When it is accepted, set the old record's status to `Superseded by NNNN`. Never rewrite an accepted record's decision.
- **Write a new record** when you add a dependency or framework, change the architecture or folder layout, go against Apple's conventions, change the workflow or CI, or make any choice that is hard to undo.
- **File names** are `NNNN-PascalCaseTitle.md`, numbered in order. Statuses are Proposed, Accepted, Deprecated or `Superseded by NNNN`.
- `Scripts/CheckDecisionRecords.sh` checks the records and this index in every pull request.

## Records

| ADR | Title | Status | Date |
| --- | --- | --- | --- |
| [0001](0001-RecordArchitectureDecisions.md) | Record architecture decisions | Accepted | 2026-10-23 |
| [0002](0002-SwiftUIAndSwiftDataOnIOS27.md) | SwiftUI and SwiftData on iOS 27 | Accepted | 2026-10-22 |
| [0003](0003-MvvmLayerFirst.md) | MVVM with layer-first folders | Accepted | 2026-10-22 |
| [0004](0004-PascalCaseFunctionNames.md) | PascalCase function names | Accepted | 2026-10-22 |
| [0005](0005-TrunkBranchesAndConventionalBranch.md) | Trunk branches and Conventional Branch names | Accepted | 2026-10-22 |
| [0006](0006-ConventionalCommits.md) | Conventional Commits and small commits | Accepted | 2026-10-22 |
| [0007](0007-IssueBranchPullRequestWorkflow.md) | Issue, branch, pull request and review workflow | Accepted | 2026-10-22 |
| [0008](0008-TestDrivenDevelopment.md) | Test-driven development | Accepted | 2026-10-22 |
| [0009](0009-AccessibilityMinimumBar.md) | Accessibility minimum bar | Accepted | 2026-10-22 |
| [0010](0010-SecurityBaseline.md) | Security baseline | Accepted | 2026-10-22 |
| [0011](0011-XcodeCloudAndGitHubActions.md) | Xcode Cloud for builds, GitHub Actions for source checks | Accepted | 2026-10-22 |
| [0012](0012-PinnedAgentSkills.md) | Pinned agent skills, installed per developer | Accepted | 2026-10-22 |
| [0013](0013-AppNameAndBundleIdentifier.md) | App name Lezgo and bundle identifier | Accepted | 2026-10-22 |
| [0014](0014-CloudKitPublicDatabaseForTripSync.md) | CloudKit public database for trip sync | Accepted | 2026-10-23 |
| [0015](0015-PerDeveloperSigningSettings.md) | Per-developer signing settings | Accepted | 2026-10-26 |
| [0016](0016-UserStoriesInTheRepository.md) | User stories in the repository | Accepted | 2026-10-26 |
| [0017](0017-TripServiceContractFirst.md) | Trip service contract first, with an in-memory service | Accepted | 2026-10-26 |
| [0018](0018-DebugToolsInTheirOwnFolder.md) | Debug tools in their own folder | Accepted | 2026-10-27 |
| [0019](0019-SmallTypesStayWithTheirOwner.md) | Small helper types stay with the type that uses them | Accepted | 2026-10-27 |
| [0020](0020-UniversalInviteLinkOnNetlify.md) | Universal invite link on a free Netlify site | Superseded by 0036 | 2026-10-30 |
| [0021](0021-OneCarPerPhone.md) | One car per phone, not per iCloud account | Accepted | 2026-10-31 |
| [0022](0022-CustomTripMapControls.md) | Custom trip map cards instead of Apple's sheet and glass | Accepted | 2026-11-05 |
| [0023](0023-CarPlayMirrorsTheTripMap.md) | CarPlay mirrors the trip map with Apple's templates | Accepted | 2026-11-07 |
| [0024](0024-VoiceGuidanceAndAlertSounds.md) | Voice guidance and alert sounds on the trip map | Accepted | 2026-11-09 |
| [0025](0025-OneCustomAlertForTheWholeApp.md) | One custom alert for the whole app | Accepted | 2026-11-09 |
| [0026](0026-ManualPromotionWorkflow.md) | Manual workflow that promotes trunk branches without a pull request | Accepted | 2026-11-10 |
| [0027](0027-ChooseOnMapWithNativeMapKit.md) | Choose on map with native SwiftUI Map and MapKit | Accepted | 2026-11-12 |
| [0028](0028-LiveActivityInAWidgetExtension.md) | Live Activity for the trip in a widget extension | Accepted | 2026-11-12 |
| [0029](0029-AskForAlwaysLocationWhenTheTripStarts.md) | Ask for "Always" location when the trip starts | Accepted | 2026-11-12 |
| [0030](0030-SiriWithAppIntents.md) | Siri questions about the trip with App Intents | Accepted | 2026-11-12 |
| [0031](0031-OneTripPerIcloudAccount.md) | One trip per iCloud account, checked in CloudKit | Accepted | 2026-11-16 |
| [0032](0032-TintedGlassButtons.md) | Apple's glass for every button, always tinted | Accepted | 2026-11-17 |
| [0033](0033-OneSetOfSurfaceColours.md) | One set of surface colours, text greys and corner radii | Accepted | 2026-11-17 |
| [0034](0034-OnTheGoScreenWhileCarPlayIsConnected.md) | The iPhone shows the On the Go list while CarPlay is connected | Accepted | 2026-11-18 |
| [0035](0035-VersionFromThePromoteWorkflow.md) | The app version comes from a release tag that Promote creates | Accepted | 2026-11-19 |
| [0036](0036-InviteLinkAndWebsiteOnJoinlezgoApp.md) | The invite link and the website live on joinlezgo.app | Accepted | 2026-11-19 |
| [0037](0037-TripHistoryAndRecapScreen.md) | Trip history and recap screen | Accepted | 2026-11-30 |
