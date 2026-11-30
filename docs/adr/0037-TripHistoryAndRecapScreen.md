# 0037. Trip history and recap screen

- Status: Proposed
- Date: 2026-11-30
- Deciders: okyFaishal (project owner) and the team (issue #418)

## Context

Home ships a "Trip History" button that opens `TripRecapView` as a full-screen cover. The screen lists ended and cancelled trips with search and newest/oldest sort. A detail view shows the route, the participants, distance, duration and stops, and shareable recap cards turn a trip into an image. Trips come from CloudKit through `CloudKitTripRecapService`, with a local `UserDefaultsTripRecapStorage` cache as fallback.

The spec contradicts the app: `specs/UserStories.md` lists "Trip recap, trip history" as Not in scope and says "There is no recap screen." The audit recorded this as CI-01 (#418). The project owner decided the recap stays, and recorded the team's agreement in issue #418. Keeping a screen is a choice that is hard to undo, so it needs a record before the spec can describe it ([ADR 0016](0016-UserStoriesInTheRepository.md)).

## Decision

We will keep the shipped Trip History / recap screen as part of the app. The spec moves trip recap out of "Not in scope" and describes the recap instead of saying there is none. The shipped implementation stays as it is: `TripRecapView` reached from Home, its detail view and share cards, backed by CloudKit with the local cache fallback.

## Alternatives considered

- **Remove the shipped recap and its code:** makes the spec true again, but deletes a feature the team chose to keep and the work behind it.
- **Leave the spec as it is:** the app keeps offering a screen the spec forbids, and the drift that CI-01 found stays.
- **Hide the recap behind a debug flag:** removes the contradiction for users, but makes a feature the team agreed to keep unreachable.

## Consequences

- `specs/UserStories.md` no longer forbids the recap: the "Not in scope" list drops it and the "There is no recap screen" rule is replaced with what the screen does. Copy and rules for the recap come from the spec, as for every screen ([ADR 0016](0016-UserStoriesInTheRepository.md)).
- Changes to the recap screen follow the same MVVM, layer-first structure as the rest of the app; see [Architecture: MVVM, layer first](../../AGENTS.md#architecture-mvvm-layer-first) and the shared components in `Views/Components/`.
- The recap reads ended and cancelled trips from CloudKit and falls back to the local cache, so trip sync needs no new entitlement. Saving a recap card asks for add-only Photos access the first time (`Lezgo/Services/PhotoLibrarySaver.swift:15`, called from `TripRecapSharePreviewView.swift:119`); the app declares `INFOPLIST_KEY_NSPhotoLibraryAddUsageDescription` for that flow.
- Removing the recap later needs a new record that supersedes this one, not an edit to this decision.
