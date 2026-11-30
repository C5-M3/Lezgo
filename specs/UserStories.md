# Lezgo User Stories

- **Challenge statement:** Make group road trips feel together.
- **App statement:** An app that helps a group of cars stay coordinated during casual trips by sharing a dynamic route guided by a lead driver.

Every story title follows one format: **As a [user], I want [something] so that [benefit].**
The lo-fi screens attached to each GitHub issue are the source of truth for screens and copy. Anything that has no lo-fi yet is marked **Needs lo-fi**.
Each story becomes one parent issue in the GitHub Project; its tasks become sub-issues.

## Stories

| ID | Story |
| --- | --- |
| [US-01](#us-01) | As a leader, I want to plan a route with a start point, checkpoints and a destination so that the group knows where we are going. |
| [US-02](#us-02) | As a member, I want to join a trip with a room code or an invite link so that my car is added to the group in seconds. |
| [US-03](#us-03) | As a leader or member, I want to see my unfinished trip when I open the app so that I can continue it or start a new one. |
| [US-04](#us-04) | As a leader or member, I want a Trip Room that shows the route, who joined and who is ready so that the group can gather before leaving. |
| [US-05](#us-05) | As a leader, I want to manage the group and start the trip for everyone so that the right cars leave together. |
| [US-06](#us-06) | As a leader or member, I want to see the shared route, every car and alerts on one map so that we stay together on the road. |
| [US-07](#us-07) | As a leader or member, I want to arrive, continue, leave or end the trip clearly so that nobody is ever stuck in a trip. |
| [US-08](#us-08) | As a leader or member, I want to ask Siri about the trip so that I know where the group is without looking at the phone. |

---

## Shared rules

### Roles

There are only two roles.

| Role | Who |
| --- | --- |
| **Leader** | The one person who leads the trip: plans and changes the route, manages the group, starts and ends the trip. Exactly one per trip. |
| **Member** | Everyone else in the trip. |

- **One car = one person = one phone.** Only one person per car joins the trip, usually the driver. Passengers in that car do not join.
- A member who is driving alone is simply a member. There is no separate "driver" role.
- "Leader or member" in a story means everyone in the trip.

### Words (use them everywhere: UI, code, tests)

| Term | Meaning |
| --- | --- |
| Trip | One group journey. One room code and one route at a time. |
| Trip Room | The waiting room before the trip starts. |
| Room code | 6 digits, numbers only (`897654`), typed with the number pad. |
| Invite link | `https://joinlezgo.app/join?code=897654`, a universal link that opens Lezgo ([ADR 0036](../docs/adr/0036-InviteLinkAndWebsiteOnJoinlezgoApp.md)). Older links, `https://lezgo-trip.netlify.app/join?code=897654` and `lezgo://join?code=897654`, still open it. |
| Start point, checkpoint, destination | The three kinds of waypoint: 1 start point, 0 or more checkpoints, 1 destination. |
| Ready | The member's car is within 100 m of the start point (detected automatically). |
| Arrived | The member's car is within 20 m of the destination. |
| Start Trip / New Trip / Continue Trip / New Destination / End Trip / Exit Trip | The only names for these actions. |

All user-facing copy is English and goes through the String Catalog.

### Trip status

```
LOBBY ──Start Trip──► IN_TRIP ──End Trip / leader leaves──► ENDED
  ▲                      │
  └───New Destination────┘
LOBBY ──leader leaves──► CANCELLED
```

- The leader owns the trip. When the leader leaves on purpose (Exit, New Trip, End Trip), the trip ends for everyone, after a warning, like "End meeting for all" in Zoom. To leave without ending it, the leader hands over the lead first.
- A trip can be joined in `LOBBY` (opens the Trip Room) and `IN_TRIP` (late joiner, opens the map). `ENDED` and `CANCELLED` reject joins.

### Data model

| Entity | Fields | Notes |
| --- | --- | --- |
| `Trip` | `id`, `roomCode`, `status`, `leaderParticipantID`, `currentWaypointIndex`, `routeVersion`, `createdAt`, `startedAt`, `endedAt` | The leader is stored **only** here, so there can never be two leaders. |
| `Waypoint` | `id`, `tripID`, `orderIndex`, `kind` (`start`, `checkpoint`, `destination`), `name`, `latitude`, `longitude` | Order: start point `0`, checkpoints `1…n`, destination `n + 1`. Visited when `orderIndex < Trip.currentWaypointIndex`. |
| `Participant` | `id`, `tripID`, `userRecordID`, `displayName` (unique in the trip, ignoring upper/lower case and spaces at the ends), `carDescription`, `avatar` (`Yellow`, `Blue`, `Green`, `Pink`, `Purple`), `latitude`, `longitude`, `speedKmh`, `motionState` (`driving`, `stopped`), `alert` (`none`, `offRoute`, `passedCheckpoint`, `aheadOfLeader`), `lastSeenAt`, `course` (degrees clockwise from north, empty when unknown) | One record per person (= per car). `id` is the CloudKit record name; `userRecordID` is the iCloud user, unique per trip. Leader when `id == Trip.leaderParticipantID`, otherwise member. |
| `Route` | `id`, `tripID`, `version`, `polyline` | The road path. A new version replaces the old one. |

### Sync and timing

- Each phone sends its location **every 1 second** while the trip is open, moving or stopped. Sharing starts in the Trip Room and runs in the background during the trip ("Always" location permission, asked with a clear reason).
- Every phone shows another car's new position and any status change (join, leave, remove, start, end, new route, new leader) **within 2 seconds**. Start Trip reaches every phone **within 1 second**. Phones listen to a CloudKit subscription and also fetch every 1 second while the app is open; silent pushes alone are not enough because iOS delays and drops them.
- Arrival and checkpoints use a **20 m radius**, checked on every 1-second location update instead of an iOS region geofence (region geofences fire late or not at all for a radius this small). At highway speed a car moves about 28 m per second, so a car also counts as arriving when the line between two updates passes within 20 m of the point.
- A person is **offline** when `lastSeenAt` is older than **2 minutes**.
- Alerts on the road are visual and spoken, with no vibration ([ADR 0024](../docs/adr/0024-VoiceGuidanceAndAlertSounds.md)). The next turn is spoken, and a new alert plays a short chime and speaks its text once. One button on the trip map mutes both.
- Every destructive action asks for confirmation, and every flow has a way out.

### CarPlay

While the trip map is open on the iPhone, CarPlay shows the same trip (#257, [ADR 0023](../docs/adr/0023-CarPlayMirrorsTheTripMap.md)). The map shows the route, the stops and the cars as on the phone; everything else uses Apple's CarPlay templates with the phone's copy:

| Phone | CarPlay |
| --- | --- |
| Turn card, time left | Guidance panel and trip estimates |
| Alert and notice banners | Navigation alert with "OK"; the phone's chime and voice play through the car |
| Car status card | "Cars" button, then a panel with the car's status |
| "You have arrived!" card | Panel with the title, subtitle and "2/3 arrived" |
| End Trip / Exit Trip | Navigation bar button, then the same question with "Cancel" and "Confirm" |
| "The leader ended the trip." / "You were removed from the trip." | The same message as an alert with "OK" |

Without a trip map on the phone, CarPlay shows the map and "No trip yet · Start or join a trip on your iPhone, and it shows here." New Destination and Edit Route stay on the phone.

If the car's own navigation, or another app, takes over, Lezgo's turn-by-turn guidance stops at once. The map and the cars stay, and a "Resume" button in the navigation bar turns guidance back on.

### Not in scope (no lo-fi, not in the app statement)

SOS button, prolonged-stop alerts, vibration, "Cancel Trip" menu item.

---

<a id="us-01"></a>
## US-01 — As a leader, I want to plan a route with a start point, checkpoints and a destination so that the group knows where we are going.

**Lo-fi:** `HOME`, `SEARCH ROUTE`, `ADD CHECKPOINT`, `PREVIEW ROUTE Copy`, `PREVIEW ROUTE CHECKPOINT Copy`, `EDIT ROUTE`

### Rules

- Whoever creates the trip becomes its leader.
- One iCloud account is in one trip at a time (US-03). With an open trip already, I cannot create another: "You are already in a trip. Leave it first, or continue it from Home."
- The planner opens from the search bar on Home ("Where do you want to travel?").
- The start point is the current location by default and can be changed by search. The planner says "Current Location", but the trip saves the real place (a street or place name from the map), because "Current Location" means nothing to a member in the Trip Room. A place the map has no name for is saved as "Leader's starting point".
- Search uses MapKit suggestions with distance. A picked result stores its name and coordinate.
- Checkpoints: 0 or more; add with "+ Add Stop", remove, and reorder with the drag handle.
- The preview map shows the road route and travel time before saving.
- Saving creates the trip in `LOBBY` with a unique 6-digit room code and opens the Trip Room.
- The same planner is reused to change the route on the road and to plan a New Destination (US-06, US-07).

### Acceptance criteria

```gherkin
Feature: Plan a route

  Scenario: Pick a destination from search
    Given I am on Home
    When I tap "Where do you want to travel?" and type "Pakuwon"
    Then I see matching places with their distance
    When I pick "Pakuwon mall"
    Then the preview shows a route from my current location to "Pakuwon mall"

  Scenario: Add, reorder and remove checkpoints
    Given the preview goes from "Jl. Surabaya no 203" to "Pakuwon mall"
    When I tap "Add Stop" and pick "Ciputra World"
    Then "Ciputra World" is a checkpoint between the start point and the destination
    When I drag "Ciputra World" below "Pakuwon mall"
    Then "Ciputra World" becomes the destination and the route is recalculated
    When I remove a checkpoint
    Then the route is recalculated without it

  Scenario: Save and open the Trip Room
    Given the route has a start point and a destination
    When I save the route
    Then a trip in LOBBY is created with a 6-digit room code
    And I am the leader in the Trip Room

  Scenario: No search results
    When I search for "xqzv"
    Then I see "No places found. Check the spelling."

  Scenario: No road route
    Given MapKit cannot find a road route between the points
    Then I see "We couldn't find a route. Try another place."
    And saving is disabled
```

### Data

| Input | Entity | Fields |
| --- | --- | --- |
| Start point / checkpoints / destination | `Waypoint` | `kind`, `orderIndex`, `name`, `latitude`, `longitude` |
| Road path | `Route` | `version: 1`, `polyline` |
| New trip | `Trip` | `status: LOBBY`, `roomCode`, `leaderParticipantID`, `currentWaypointIndex: 0`, `routeVersion: 1` |

---

<a id="us-02"></a>
## US-02 — As a member, I want to join a trip with a room code or an invite link so that my car is added to the group in seconds.

**Lo-fi:** `HOME`, `JOIN ROUTE`, `JOIN ROUTE KEYBOARD SHOW`

### Rules

- "Enter room code" opens from the join button on Home. The field uses the number pad: digits only, exactly 6. "Enter" is disabled until 6 digits are typed.
- An invite link opens the same dialog with the code filled in. A link with no valid 6-digit code is ignored.
- No form, and the app never asks for a name. iOS does not tell apps the iCloud account's name, so a car whose driver typed no name is called "Leader" (the leader) or "Car 2", "Car 3", … (members, in the order they joined; the leader counts as car 1). A name typed in "Edit my name and car" (US-04) is shown instead and saved on the phone for every later trip I create or join.
- `LOBBY` → I join as a member and the Trip Room opens. `IN_TRIP` → I join as a late member and the map opens.
- `ENDED` or `CANCELLED` → join is rejected.
- Joining the same trip again with the same iCloud account returns to my existing record; it never adds a second car. This holds from any phone of the account: the phone that joins last takes the trip over, and the phone that was in it is told (US-03).
- One iCloud account is in one trip at a time. Joining a different trip while in an open one is refused: "You are already in a trip. Leave it first, or continue it from Home."
- If my saved name is already used by another car in the trip, I still join: my name is left empty, so I am shown as "Car 2", "Car 3", …, and my car and avatar are kept. I can then change my name in Edit Profile (US-04), where the name is checked as usual.

### Acceptance criteria

```gherkin
Feature: Join a trip

  Scenario: Join a trip in the Trip Room
    Given trip "897654" is in LOBBY
    When I enter "897654" and tap "Enter"
    Then I am a member of the trip and the Trip Room opens

  Scenario: Join with an invite link
    When I open "https://joinlezgo.app/join?code=897654"
    Then "Enter room code" shows "897654"
    When I tap "Enter"
    Then the Trip Room opens

  Scenario: Join late
    Given trip "897654" is IN_TRIP
    When I enter "897654" and tap "Enter"
    Then I am a member of the trip and the map opens with the current route

  Scenario: Wrong or closed code
    When I enter "000000" and tap "Enter"
    Then I see "No trip found with this code."
    Given trip "897654" is ENDED
    When I enter "897654" and tap "Enter"
    Then I see "This trip has already ended."

  Scenario: Code not complete
    When I have entered "8976"
    Then "Enter" is disabled

  Scenario: Name already used
    Given trip "897654" has a member called "Budi"
    And my saved name is "budi "
    When I enter "897654" and tap "Enter"
    Then I am added to the trip and the Trip Room opens
    And my car is shown as "Car 2" with my car and avatar kept
    And I can change my name in Edit Profile

  Scenario: Join twice
    Given I already joined trip "897654"
    When I enter "897654" again
    Then I return to the same trip without a second car

  Scenario: Go back
    When I tap "Back"
    Then I am on Home
```

### Data

| Item | Entity | Fields |
| --- | --- | --- |
| Lookup | `Trip` | `roomCode`, `status` |
| New member | `Participant` | `userRecordID`, `displayName`, `carDescription`, `motionState: stopped` |
| Local pointer | Device | `activeTripID` |

---

<a id="us-03"></a>
## US-03 — As a leader or member, I want to see my unfinished trip when I open the app so that I can continue it or start a new one.

**Lo-fi:** `SPLASH SCREEN`, `Draft road trip`, `Confirm New Trip`

### Rules

- After the splash screen the app checks the trip of my iCloud account, so every phone of the account gives the same answer. If the account is in no open trip, Home opens.
- If it is in one, the card "You have a trip in progress" shows the start point, destination and people in the trip, with "New Trip" and "Continue Trip". It appears at once from the summary saved on the phone, when there is one; iCloud is asked in the background and decides. A summary of another iCloud account is dropped. With no connection the saved summary stays.
- One iCloud account is in one trip at a time. When I join the trip on a second phone, the first phone stops sharing its location, tells me "You joined this trip on another device." and goes back to Home, which offers the trip again. Continuing on a phone that did not save the trip asks "Continue this trip here?" first ("Your other device will be disconnected from this trip."). Continue never adds a car, and a member who was removed cannot continue.
- "Continue Trip" opens the Trip Room (`LOBBY`) or the map (`IN_TRIP`).
- "New Trip" asks first, leaves the old trip like Exit (US-07), then opens the planner:
  - Member: "Create a new trip?"
  - Leader: "Create a new trip? Your current trip will end for everyone." The old trip ends for all members.
- If the server says the trip is `ENDED` or `CANCELLED`, the card is removed and Home shows "Your last trip has ended."

### Acceptance criteria

```gherkin
Feature: Resume an unfinished trip

  Scenario: Continue a trip
    Given my device has trip "897654" saved
    When I open the app
    Then I see "You have a trip in progress"
    When I tap "Continue Trip"
    Then the Trip Room opens if the trip is in LOBBY
    And the map opens if the trip is IN_TRIP

  Scenario: Member starts a new trip
    Given I am a member of trip "897654"
    When I tap "New Trip" and confirm "Create"
    Then I leave trip "897654" and the planner opens

  Scenario: Leader starts a new trip
    Given I am the leader of trip "897654" with 2 members
    When I tap "New Trip"
    Then I see "Create a new trip? Your current trip will end for everyone."
    When I tap "Create"
    Then trip "897654" ends and the 2 members see "The leader ended the trip."
    And the planner opens for me

  Scenario: Cancel
    When I tap "New Trip" and then "Cancel"
    Then nothing changes

  Scenario: Another phone of my account is in the trip
    Given my iCloud account is in trip "897654" on another phone
    When I open the app on this phone
    Then I see "You have a trip in progress"
    When I tap "Continue Trip" and confirm "Continue here"
    Then the trip opens on this phone
    And the other phone says "You joined this trip on another device." and returns to Home

  Scenario: Create or join a second trip
    Given my iCloud account is in trip "897654"
    When I try to create a trip or join another one
    Then I see "You are already in a trip. Leave it first, or continue it from Home."

  Scenario: Saved trip has ended
    Given my device has trip "897654" saved but it is ENDED
    When I open the app
    Then Home opens with "Your last trip has ended."
```

### Data

| Item | Where | Fields |
| --- | --- | --- |
| Pointer and card summary | Device | `activeTripID`, `roomCode`, `startName`, `destinationName`, `memberNames`, `status` |
| Status check | `Trip` | `status` |

---

<a id="us-04"></a>
## US-04 — As a leader or member, I want a Trip Room that shows the route, who joined and who is ready so that the group can gather before leaving.

**Lo-fi:** `TRIP ROOM (LEADER)`, `TRIP ROOM (JOINER)`, `TRIP ROOM (INVITE FRIENDS)`, `TRIP ROOM (INVITE FRIENDS) (JOINER)`

**Hi-fi:** Trip Room, Add Participants, Edit Profile, Start Trip confirmation, hold menu on an avatar (#166). The hi-fi wins where it differs from the lo-fi.

### Rules

**Room**
- Always dark: the Trip Room and its sheets never show in light mode.
- At the top, a map preview shows the start point, the destination and the road route only: no checkpoints, no other routes, no cars.
- The title is "Lez Get Ready!".
- "Overview" shows STARTING POINT, DESTINATION and "# OF STOPS" (the number of checkpoints, without the start point and the destination).
- Only the leader sees "Edit" next to "Overview". It opens the same Edit Route planner as on the trip map (US-06), but starting from the trip's start point, the checkpoints and the destination, not from the leader's position. "Save" closes the planner and every phone in the room shows the new route within 2 seconds; "Back" without saving changes nothing. The trip stays in the Trip Room. If the leader hands over the lead while the planner is open, it closes. Once the trip has started, "Edit" is gone (the map has its own Edit Route).
- "Participants" shows everyone's avatar, name and car description; the leader has a crown. Under the list a hint says "Hold to manage participants" to the leader and "Hold to edit your profile" to a member.
- The list updates within 2 seconds when someone joins, leaves, is removed, edits their profile, or the leader changes.
- The leader sees "Start Trip". Members see "Waiting for others ...".
- Under the participants: the leader has "End Trip", a member has "Exit Trip" (US-07). Text buttons, no icon, except in the Trip Room where the leave button is the round Back-style button at the top left shown in the hi-fi (see US-07 "Leave and end"); the hi-fi wins where it differs from this rule. When the trip starts, every phone moves to the map.

**Invite**
- "Add" next to "Participants" opens "Add Participants": the room code in large text and "Share Link" (iOS share sheet with the invite link). Leader and members can both invite.
- Tapping the room code copies the 6 digits and shows "Copied" in the box for 2 seconds. Touching and holding it shows "Copy Code". The lo-fi has no copy button, so copying lives on the code itself.
- "Share Link" sends "Join my Lezgo trip with code 897654" together with the invite link.
- Copying and "Share Link" stay disabled until the room code has loaded.

**Manage participants** (hold an avatar)
- Tapping an avatar does nothing. Holding it lifts the avatar to the centre of the screen with its name and car; the background turns dark and blurred, and a menu appears under it.
- The leader holding a member: "Set as Trip Leader", "Edit Details", "Remove from Trip" (US-05).
- The leader or a member holding their own avatar: "Edit Details" only.
- A member holding someone else's avatar: nothing opens.
- "Edit Details" opens Edit Profile. Not available during the trip (safety).

**Edit Profile**
- A member can only edit their own profile; the leader can edit everyone's. Avatar: one of the five. Name: 1–30 characters, required. Car details: optional, up to 40 characters ("White Avanza"). Spaces at the start and the end are removed.
- Avatars scroll sideways; the one in the middle is chosen at once and shows the whole mascot, the others show only their heads with the screen off, smaller towards the edges. There is no select button. Tapping an avatar scrolls it to the middle.
- Names are unique in the trip, ignoring upper/lower case and spaces at the ends. The name is checked twice: when I leave the field, and when I tap "Save". A name already used by another car turns the field's border red with "Name already used in this trip" under it, and "Save" is disabled and grey. Tapping the field again clears the red. If "Save" is tapped before the first check ran, the second check shows the same red field and an alert with "Name already used in this trip". Keeping my own name is never a clash.
- My own details are saved on my device and reused next time I create or join a trip; details the leader changes for a member are not saved on either device. Not editable during the trip (safety).

**Confirmations**
- Every confirmation in the Trip Room is the same dialog: a title (and optional message), "Cancel" in red text and one main button in yellow (the LEZGO logo for "Start Trip?"). It is one shared component, so its text colours, background and button content can be set per use, and other screens use it too. A message with only "OK" uses the same dialog with one button.

**Avatar**
- Five avatars: Yellow, Blue, Green, Pink, Purple. Each is a set of finished mascot images told apart by asset name (`MainSelectedBlue`, `MainUnselectedBlue`, …); the trip stores only the key (`Blue`).
- Several cars may have the same avatar.
- Every trip starts with the role's avatar, whatever was picked in an earlier trip: Yellow for whoever creates the trip and a random other avatar for whoever joins. It is only a default: in the Trip Room the leader can pick another avatar and a member can pick any of the five, Yellow included.
- Records without a known avatar show Yellow.

**Ready**
- Detected automatically; nobody taps a button.
- Ready = within 100 m of the start point. Unknown location (no permission or offline) = not ready.
- Each avatar shows it: the selected image (with the burst behind the mascot) when ready, the unselected image when not. The two differ in shape, not only colour, and VoiceOver reads "Ready at start point" or "Not ready at start point".
- Not ready never blocks the start; it only adds a warning (US-05).

### Acceptance criteria

```gherkin
Feature: Trip Room

  Background:
    Given trip "897654" is in LOBBY with start point "Universitas Ciputra"
    And leader "Agus" and member "Budi" are in the Trip Room

  Scenario: See the shared plan
    When "Budi" opens the Trip Room
    Then "Budi" sees the map preview, the overview, "Agus" with a crown and "Budi"
    And "Budi" sees "Waiting for others ..." and "Exit Trip"
    And "Agus" sees "Start Trip" and "End Trip"

  Scenario: Count the stops
    Given the route has 2 checkpoints
    Then the overview shows "2" under "# OF STOPS"

  Scenario: The leader edits the route
    Given "Agus" is the leader in the Trip Room
    When "Agus" taps "Edit", changes the destination to "Pakuwon city mall" and taps "Save"
    Then "Agus" is back in the Trip Room
    And "Agus" and "Budi" see "Pakuwon city mall" as the destination within 2 seconds
    And the trip is still in the Trip Room

  Scenario: Back from the planner changes nothing
    When "Agus" taps "Edit" and then "Back"
    Then "Agus" is back in the Trip Room and the route is unchanged

  Scenario: A member has no Edit
    Given "Budi" is a member
    Then "Budi" sees no "Edit" next to "Overview"

  Scenario: The lead is handed over while the planner is open
    Given "Agus" has the route planner open
    When the lead is handed over to "Budi"
    Then the planner closes on "Agus"'s phone

  Scenario: Someone joins
    When "Citra" joins with the room code
    Then "Agus" and "Budi" see "Citra" within 2 seconds

  Scenario: Invite friends
    When "Budi" taps "Add"
    Then "Budi" sees "897654" in large text
    When "Budi" taps "Share Link"
    Then the share sheet opens with "Join my Lezgo trip with code 897654" and "https://joinlezgo.app/join?code=897654"

  Scenario: Copy the room code
    When "Budi" taps "Add" and then the room code
    Then "897654" is on the pasteboard
    And "Budi" sees "Copied"

  Scenario: Edit my profile
    When "Budi" holds his own avatar and taps "Edit Details"
    And scrolls to the Pink avatar and sets "Budi" and "White Avanza"
    Then everyone sees the Pink avatar and "White Avanza" for "Budi" within 2 seconds
    And next time "Budi" joins a trip he joins as "Budi" with "White Avanza" and an avatar that is not Yellow

  Scenario: Default avatars
    Given "Citra" had the Yellow avatar in an earlier trip
    When "Citra" joins
    Then "Citra" has an avatar that is not Yellow
    And "Citra" can still pick the Yellow avatar in Edit Profile

  Scenario: The creator starts yellow
    Given "Agus" had the Blue avatar in an earlier trip
    When "Agus" creates a trip
    Then "Agus" has the Yellow avatar

  Scenario: Tapping an avatar does nothing
    When "Agus" taps the avatar of "Budi"
    Then nothing opens

  Scenario: Hold menu of a member for the leader
    When "Agus" holds the avatar of "Budi"
    Then the avatar of "Budi" moves to the centre and the background turns dark and blurred
    And "Agus" sees "Set as Trip Leader", "Edit Details" and "Remove from Trip"

  Scenario: Hold menu of my own avatar
    When "Budi" holds his own avatar
    Then "Budi" sees only "Edit Details"

  Scenario: A member cannot edit someone else
    When "Budi" holds the avatar of "Agus"
    Then no menu opens

  Scenario: Choose an avatar by scrolling
    Given "Budi" is in Edit Profile
    When "Budi" scrolls the Green avatar to the middle
    Then Green is chosen and bigger than the others

  Scenario: Name already used, checked when leaving the field
    Given "Agus" is in the trip
    When "Budi" types "agus " and leaves the name field
    Then the field has a red border with "Name already used in this trip"
    And "Save" is disabled
    When "Budi" taps the name field
    Then the red border and the text are gone

  Scenario: Name already used, checked on Save
    When "Budi" types "Agus" and taps "Save" at once
    Then "Budi" sees an alert "Name already used in this trip"
    And the name field has a red border with the same text

  Scenario: Keep my own name
    When "Budi" changes only his car details and taps "Save"
    Then it is saved

  Scenario: The leader edits a member
    When "Agus" holds the avatar of "Budi", taps "Edit Details" and sets "Budi Santoso"
    Then everyone sees "Budi Santoso" within 2 seconds
    And next time "Agus" joins a trip he still joins as "Agus"

  Scenario: Empty name
    When "Budi" clears his name
    Then saving is disabled

  Scenario: Arrive at the start point
    Given "Budi" is 2 km away and his avatar shows not ready
    When "Budi" comes within 100 m of "Universitas Ciputra"
    Then "Agus" sees the avatar of "Budi" as ready within 2 seconds

  Scenario: No location permission
    Given "Budi" denied location permission
    Then the avatar of "Budi" shows not ready
    And "Budi" sees how to turn on location in Settings
```

### Data

| Element | Entity | Fields |
| --- | --- | --- |
| Route | `Waypoint` | `name`, `kind`, `orderIndex` |
| Map preview | `Waypoint`, `Route` | start point, destination, `polyline` |
| Participants | `Participant` | `displayName`, `carDescription`, `avatar`, `latitude`, `longitude`, `lastSeenAt` |
| Crown | `Trip` | `leaderParticipantID` |
| Saved profile | Device | `displayName`, `carDescription`, `avatar` |

---

<a id="us-05"></a>
## US-05 — As a leader, I want to manage the group and start the trip for everyone so that the right cars leave together.

**Hi-fi:** the hold menu on an avatar, Start Trip confirmation (#166). It replaces the swipe, Select and picker lo-fi below.

**Lo-fi:** `TRIP ROOM (EDIT)`, `SLIDE DELETE IF NOT LEADER`, `SLIDE DELETE IF LEADER`, `REMOVE PERSON POP UP ALERT CONFIRM VIA SLIDER`, `SELECT MEMBERS`, `MORE THAN 3 REMOVAL POP UP ALERT CONFIRM`, `SET LEAD IF NOT LEADER VIA SLIDER`, `SET LEAD IF LEADERS IS SELECTED VIA SLIDER`, `POP UP ALERT CONFIRM SET LEADER`, `PICK LEADER`, `LEADER POP UP ALERT CONFIRM`, `LEADER BECOMES JOINER`, `CONFIRM START TRIP`, `CONFIRM START TRIP WHEN NOT ALL MEMBER READY`

### Rules

Only the leader sees these actions, and only in the Trip Room. The hi-fi has no swipe actions, `...` menu or Select mode: removing and handing over happen one car at a time from the menu that opens when the leader holds an avatar (US-04).

**Remove members**
- Hold a member's avatar → "Remove from Trip" (red).
- The leader's own avatar has no "Remove from Trip" and no "Set as Trip Leader", so the leader cannot remove or hand over to themselves.
- Confirm: "Remove XX from the trip?" → "Cancel" / "Remove".
- A removed member sees "You were removed from the trip." and returns to Home. They can join again with the code.

**Hand over the lead**
- Hold a member's avatar → "Set as Trip Leader".
- Confirm: "Set XX as Trip Leader?" → "Cancel" / "Confirm".
- The crown moves; the new leader gets "Start Trip" and "End Trip"; the old leader becomes a member ("Waiting for others ..." and "Exit Trip"). Saved with a conditional write so two leaders can never exist.
- Handing over is how a leader leaves without ending the trip: hand over, then "Exit Trip" as a member.

**Start the trip**
- The leader can start the trip alone. "Start Trip" is never disabled for the leader in the lobby; it is disabled only while the start is saving.
- Leader alone → "You are the only one in this trip. Start the trip alone?". Otherwise: everyone ready → "Start Trip?"; someone not ready → "Some participants are not yet ready, are you sure you want to start the trip?". The alone title wins over the not-ready title. All three → "Cancel" / the LEZGO logo button (VoiceOver: "Start").
- Start sets the trip to `IN_TRIP` and moves every phone to the map within 1 second.

### Acceptance criteria

```gherkin
Feature: Manage the group and start

  Background:
    Given trip "897654" is in LOBBY with leader "Agus" and members "Budi", "Citra", "Doni", "Eka", "Fajar"

  Scenario: Remove a member
    When "Agus" holds the avatar of "Doni", taps "Remove from Trip" and confirms "Remove Doni from the trip?"
    Then "Doni" is no longer in Participants
    And "Doni" sees "You were removed from the trip." and returns to Home

  Scenario: Cancel a removal
    When "Agus" holds the avatar of "Doni", taps "Remove from Trip" and then "Cancel"
    Then "Doni" stays

  Scenario: Leader cannot remove or hand over to himself
    When "Agus" holds his own avatar
    Then the menu shows only "Edit Details"

  Scenario: Members cannot manage the group
    When "Budi" holds his own avatar
    Then the menu shows only "Edit Details"

  Scenario: Hand over the lead
    When "Agus" holds the avatar of "Budi", taps "Set as Trip Leader" and confirms "Set Budi as Trip Leader?"
    Then "Budi" has the crown and sees "Start Trip"
    And "Agus" sees "Waiting for others ..."

  Scenario: Start with everyone ready
    Given everyone is "ready at startpoint"
    When "Agus" taps "Start Trip" and confirms "Start Trip?"
    Then the trip is IN_TRIP
    And every phone shows the map within 1 second

  Scenario: Start with someone not ready
    Given "Budi" is "not ready at startpoint"
    When "Agus" taps "Start Trip"
    Then "Agus" sees "Some participants are not yet ready, are you sure you want to start the trip?"
    When "Agus" taps the LEZGO button
    Then the trip is IN_TRIP

  Scenario: Leader alone
    Given every member left
    When "Agus" taps "Start Trip"
    Then "Agus" sees "You are the only one in this trip. Start the trip alone?"
    When "Agus" taps the LEZGO button
    Then the trip is IN_TRIP
```

### Data

| Action | Entity | Effect |
| --- | --- | --- |
| Remove | `Participant` | delete the member's record |
| Hand over | `Trip` | `leaderParticipantID` (conditional save) |
| Start | `Trip` | `status: IN_TRIP`, `startedAt: now`, `currentWaypointIndex: 1` |

---

<a id="us-06"></a>
## US-06 — As a leader or member, I want to see the shared route, every car and alerts on one map so that we stay together on the road.

**Lo-fi:** `TRIP COORDINATE`, `TRIP COORDINATE 2`, `MEMBER`, `MEMBER FOCUS`, `FOCUS ON ONE OF CAR`, `FOCUS ON ONE OF CAR 5`, `MEMBER WRONG ROUTE`, `MEMBER WRONG ROUTE FOCUS`, `MEBER PASS CHECKPOINT`, `MEBER PASS CHECKPOINT FOCUS`, `MEBER PRECEDE LEADER`, `MEBER PRECEDE LEADER FOCUS`, `EDGE CASE - OUT OF THE WAY`, `EDGE CASE - OUT OF THE WAY Copy`, `EDIT ROUTE`

### Rules

**Map**
- Shows the route still ahead of the group, the checkpoints not visited yet, the destination and every car. The line starts at the rearmost car on the group's road and is the same on every phone: a part goes away only once the last car has driven it, so a car in the middle never cuts it off for the cars behind. A car off the road counts at the point where its way back joins the road. The start point and visited checkpoints are not drawn. The turn card and the time left still count from my own car.
- My own car is my robot like every other car, labelled "You", with a blue glow that shows which way it faces. It is never put on a card with other cars, so I can always find myself.
- Top card: next turn ("200 m, Turn right"). Bottom card: "To [destination]" and time left ("50 min").
- Members are measured against the group's road: the leader's footprint, then the leader, then the route ahead of the leader. A member behind the leader on the footprint is not off route, even after the leader was rerouted and the route now starts at the leader.
- The bottom card is a sheet. Pulled up, it adds only End Trip (leader) or Exit Trip (member), and Edit Route for the leader. The cars are on the map, and the room code is in the Trip Room, so the sheet lists neither.
- One map camera button, as in Apple Maps on CarPlay: while the map follows my car it shows the whole route; otherwise (the whole route, a map moved by hand, another car) it follows my car again. CarPlay has the same button.
- Checkpoints follow the leader: when the leader's car is within 20 m of the next checkpoint, it is visited for everyone. The app does not wait for members.

**Footprint**
- The leader's phone records the road the leader drives (a point every 20 m, the last 1,500 points, about 30 km) and saves it every 5 seconds; the other phones read it every 3 seconds.
- A member is guided along the footprint to the leader, then along the route ahead of the leader. The turn card follows that line ("Turn right", "Follow the leader's route"); the time and distance left stay MapKit's.
- **Shortcut:** when the leader drove a loop, a member behind them is not sent round it. While the footprint ahead to the leader is more than 1.5 times the straight distance to the leader (and that distance is over 200 m), the member's phone checks every 15 seconds for a shorter road. It asks MapKit for a road to up to 4 points: the 3 points of the footprint ahead nearest the car (at least 150 m apart along it) and the leader. Each is scored by the road's length plus the footprint left from that point to the leader, plus 500 m if the road starts by turning back against the car's heading (MapKit does not know which way the car faces). The best one becomes the member's way back if it is at least 250 m shorter (about 30 seconds in town) than staying on the footprint. While the member drives it, they are not off route: no banner, no alert on the other phones.
- A member more than 50 m off the group's road for 5 seconds gets a way back to it, drawn and guided like the rest of the line. It is chosen like a shortcut, from the points of the road at least 50 m beyond where the member left it, so it leads on towards the leader instead of back to the junction behind them. It is asked again after 10 seconds if they leave that way too, and it goes away once they reach the end of it, or are back on the road and off it.
- A member's phone shares their way back (`Participant.wayBack`). Every other phone shows what is left of it as a dashed line in the colour of that car's robot, so everyone sees how a car that took another road will catch up. On the member's own phone it is the solid route line. Offline cars' way backs are not shown.
- Location runs in the background (screen locked, another app in front) only on the trip map. Home, Set Route and the Trip Room stop using it when the app leaves the screen, and closing the app stops it.

**Car status**
- Tap a car → card with the name, the car, "Status: Driving" (yellow; "Status: Stopped" and "Status: Offline" in grey) and the time left with where the car is heading ("50 min  To Tunjungan Plaza"). The card shows no street (the hi-fi has none); CarPlay still says "Driving at Ahmad Yani Street".
- The time and the name are for the car's next stop: the next checkpoint it has not passed, or the destination once every checkpoint is visited.
- The camera moves to the tapped car and follows it while its card is open. Closing the card takes the camera back to where it was (following this car or showing the whole route); a map moved by hand meanwhile stays where it is.
- "Driving" while moving; "Stopped" after speed 0 for 30 seconds, shown on the pin by colour **and** icon, without sound.
- Offline cars are faded at their last position and show "Last seen 3 min ago".
- Tap elsewhere or swipe down to close.
- Cars so close that their robots would overlap on screen are drawn side by side on one dark card, each with the driver's name under the robot ("You" under this phone's own car). This phone's own car and a car with an alert join the card too, so they never cover the cars under them; on the card the leader comes first, then "You", then cars with an alert, and each car keeps its pause or warning badge.
- The leader's car has a crown beside it, on its own or on a card, where the leader always comes first.
- A card shows at most 4 cars and counts the rest ("+6"), for example 10 cars at the start point. Tapping the count opens the card to show every car; tapping a car on the card opens its status, and the car glows in its place.
- An offline car's card shows no ETA, because its last position is out of date.
- Until the street and ETA are known (or without network), the card shows the status alone ("Driving").

**Formation alerts (members only)**

| Alert | When | Banner | Map |
| --- | --- | --- | --- |
| Off route | More than 50 m from the group's road for 5 s | "You're out of the way" | Way back to the road, towards the leader |
| Passed checkpoint | Past the next unvisited checkpoint by more than 200 m | "You pass a checkpoint" | Guides back to that checkpoint |
| Passed destination | More than 100 m past the end of the route, every checkpoint visited, for 5 s | "You passed the destination" | Nothing; only that car sees it |
| Ahead of leader | More than 100 m ahead of the leader for 5 s | "You Precede The Leader" | Nothing; slow down or wait |

- Under the turn card, with a chime and its text spoken once when it appears (muted with the mute button). One banner at a time (passed destination > off route > passed checkpoint > ahead of leader). It disappears when the condition ends; ⓧ hides it until it happens again.
- Everyone else sees "[name] has gone out of route" / "[name] - Precede The Leader" ("Car 3 has gone out of route", "Budi has gone out of route") and the car highlighted. The lo-fi's "Car X" put "Car" before the name; with automatic names that read "Car Car 3".
- **Stopped car:** another online car that was driving and has been at speed 0 for 30 seconds, before it has arrived (US-07), shows "[name] has stopped" on a red banner, after every formation alert. It hides until that car has driven again. A car still waiting at the start does not count.
- A tap on the banner hides it (the hi-fi has no ⓧ). Banners are yellow, and red for a stopped car.
- The time and distance limits stop flicker from GPS noise. They were 100 m and 15 s at first; on the road a wrong turn then showed far too late, so they match the leader's reroute now (50 m, 5 s).

**Sound** ([ADR 0024](../docs/adr/0024-VoiceGuidanceAndAlertSounds.md))
- Voice guidance speaks the turn card's instruction in the phone's language: "In 500 metres, turn right" (only when the turn was further than 500 m), "In 200 metres, turn right", and "Turn right" at 30 m. Each turn is spoken at most once per distance.
- A formation alert, a "[name] has stopped" banner and the red notices ("Couldn't update the route. Trying again.", "Agus is offline") play a short chime and speak the banner text once when they appear. The same banner staying on screen, or coming back after a tap, is not spoken again until it ends and happens again. Car pins are silent.
- Other audio (music, podcasts) is lowered while the app speaks, and comes back after. Sound plays with the screen locked and through CarPlay.
- A "Mute" button on the trip map turns off voice and chime; "Unmute" turns them back on. The phone remembers it for the next trip, and CarPlay follows it.

**Route changes (leader only)**
- Automatic: the leader more than 50 m off the route for 5 s → new route from the leader through the unvisited checkpoints to the destination. These limits are tighter than a member's off-route alert so the group is rerouted within seconds, as in Apple Maps; 5 s still ignores short GPS jumps. A failed reroute is tried again after 10 s.
- Manual: Edit Route opens the planner (US-01) with the leader's position as start point. The button that opens it on the map **needs lo-fi**.
- Each new route has `routeVersion + 1`; members switch within 2 seconds and never go back to an older version.
- **Rerouting notice** (like Apple Maps and Google Maps), shown and spoken ("New route", "Route updated"); "Rerouting…" is not spoken. Lo-fi: `B6 Rerouting (leader)`.
  - From 2 seconds off the road until the new route arrives, the turn card shows "Rerouting…" in its place: "Finding a new route for everyone" on the leader's phone, "Finding the way back to your group" on a member's phone looking for a way back. It replaces the turn card, so nothing is added on top of the map.
  - When the new route arrives, every phone shows a yellow banner under the turn card for 5 seconds, then it hides on its own:
    - The same stops: "New route · Following Agus · 52 min" ("New route · 52 min" on the leader's phone).
    - Changed stops: "Route updated by Agus · 58 min" ("Route updated · 58 min" on the leader's phone). The bottom card shows the new destination.
  - The map animates to the new route line and the old line disappears; guidance continues without any tap.
  - A formation alert (off route, passed checkpoint, ahead of leader) has priority and stays on top; the rerouting notice waits until it is gone.
  - Several reroutes in a row show only the latest one.
- No network → the old route stays, the leader sees a red banner "Couldn't update the route. Trying again." and the app retries. It hides once a new route is saved or the leader is back on the route.

**Leader offline**
- Covers a leader who disappears without leaving (dead phone, no signal, app deleted). A leader who leaves on purpose ends the trip (US-07).
- Offline 2 min → everyone sees a red banner "Agus is offline". It goes when the leader is back; a tap hides it until then.
- Everyone keeps navigating on the same current route. Checkpoint progress and "ahead of leader" pause, because the leader's phone drives them.
- The leader never changes on the road, however long the leader is offline: nobody picks a new one and nobody takes over. The lead is handed over only in the Trip Room (US-05).
- Why: the driver must not be distracted, and the group already has the route it needs.

### Acceptance criteria

```gherkin
Feature: Drive together

  Background:
    Given trip "897654" is IN_TRIP with leader "Agus" and members "Budi" and "Citra"
    And the route goes through checkpoint "Ciputra World" to "Pakuwon mall"

  Scenario: See the group
    When "Budi" opens the map
    Then "Budi" sees the route, "Ciputra World", "Pakuwon mall" and every car
    And the bottom card shows "To Pakuwon mall" with the time left

  Scenario: Leader reaches a checkpoint
    When "Agus" comes within 20 m of "Ciputra World"
    Then "Ciputra World" is visited on every phone within 2 seconds
    And guidance points to "Pakuwon mall"

  Scenario: Member reaches a checkpoint first
    When "Budi" comes within 20 m of "Ciputra World" before "Agus"
    Then "Ciputra World" stays not visited

  Scenario: Tap a car
    Given "Budi" is driving, 50 minutes from the destination, with every checkpoint visited
    When "Agus" taps the car of "Budi"
    Then "Agus" sees "Budi", "Status: Driving" and "50 min" next to "To Pakuwon mall"
    And the map moves to the car of "Budi" and follows it

  Scenario: Close a car's card
    Given "Agus" is following his own car and has tapped the car of "Budi"
    When "Agus" closes the card
    Then the map follows the car of "Agus" again

  Scenario: A car stops
    Given "Budi" has had speed 0 for 30 seconds
    Then the pin of "Budi" shows the stopped style
    And "Agus" hears a chime and "Budi has stopped" once

  Scenario: Member leaves the route
    When "Budi" is more than 50 m off the route for 5 seconds
    Then "Budi" sees "You're out of the way" and the way back
    And "Agus" sees "Budi has gone out of route"
    When "Budi" is back on the route
    Then the banner disappears

  Scenario: Every phone sees a member's way back
    Given "Budi" (purple robot) is more than 50 m off the route with a way back
    Then "Agus" and "Citra" see Budi's way back as a dashed purple line
    And "Budi" sees it as the solid route line

  Scenario: Member takes a shortcut past the leader's loop
    Given "Agus" drove a loop and "Budi" is at its start on the footprint
    And a side road reaches the footprint near "Agus" at least 250 m sooner
    Then "Budi" is guided along the side road
    And "Budi" sees no "You're out of the way" banner

  Scenario: The route line starts at the last car
    Given "Citra" is behind "Budi" on the route
    Then "Budi" sees the route line from "Citra" to the destination

  Scenario: My own car
    Then "Budi" sees his own car as his robot labelled "You"

  Scenario: Member passes a checkpoint
    When "Budi" passes unvisited "Ciputra World" by more than 200 m
    Then "Budi" sees "You pass a checkpoint" and is guided back to it

  Scenario: Member drives ahead of the leader
    When "Budi" is 150 m ahead of "Agus" for 5 seconds
    Then "Budi" sees "You Precede The Leader"

  Scenario: GPS jump
    When "Budi" appears 150 m off the route for 3 seconds
    Then no alert appears

  Scenario: Leader takes another road
    When "Agus" is more than 50 m off the route for 5 seconds
    Then a new route through "Ciputra World" to "Pakuwon mall" reaches every phone within 2 seconds

  Scenario: Members see the rerouting notice
    When the leader's phone is calculating a new route
    Then "Agus" sees "Rerouting…" on the turn card
    When the new route arrives
    Then "Budi" and "Citra" see "New route · Following Agus" with the new time for 5 seconds
    And the map shows the new route line without any tap
    And "Budi" and "Citra" hear "New route"

  Scenario: Hear the next turn
    Given "Budi" is 800 m from a right turn
    When "Budi" drives to 500 m, 200 m and 30 m from the turn
    Then "Budi" hears "In 500 metres, turn right", "In 200 metres, turn right" and "Turn right", each once

  Scenario: Mute the trip map
    Given "Budi" tapped "Mute"
    When "Budi" is more than 50 m off the route for 5 seconds
    Then "Budi" sees "You're out of the way" and hears nothing

  Scenario: Leader edits the route
    When "Agus" opens Edit Route, changes the destination to "Pakuwon city mall" and saves
    Then every phone shows "Route updated by Agus" and "To Pakuwon city mall" within 2 seconds

  Scenario: Leader offline, then back
    When "Agus" sends no location for 2 minutes
    Then "Budi" and "Citra" see "Agus is offline" and keep navigating
    When "Agus" is back after 3 minutes
    Then the banner disappears and "Agus" is still the leader

  Scenario: Leader stays offline
    When "Agus" sends no location for 5 minutes
    Then "Budi" and "Citra" still see "Agus is offline" and keep navigating on the same route
    And "Agus" is still the leader
    And nobody is asked to pick a new leader
```

### Data

| Element | Entity | Fields |
| --- | --- | --- |
| Route | `Route`, `Trip` | `polyline`, `version`, `routeVersion` |
| Progress | `Trip` | `currentWaypointIndex` (written by the leader only) |
| Cars | `Participant` | `latitude`, `longitude`, `speedKmh`, `motionState`, `alert`, `lastSeenAt`, `course` |
| Street and ETA | Derived | reverse geocode (at most every 30 s per car), MapKit travel time |
| Way back | Device only | MapKit directions; never saved to the server |

---

<a id="us-07"></a>
## US-07 — As a leader or member, I want to arrive, continue, leave or end the trip clearly so that nobody is ever stuck in a trip.

**Lo-fi:** `FOCUS ON ONE OF CAR 2`, `FOCUS ON ONE OF CAR 3`, `FOCUS ON ONE OF CAR 4`, `FOCUS ON ONE OF CAR 6`, `END ROUTE (LEADER)`, `END ROUTE POP UP ALERT CONFIRM (LEADER)`, `EXIT ROUTE (JOINER)`, `EXIT ROUTE POP UP ALERT CONFIRM (JOINER)`, `TRIP ROOM POP UP CONFIRM ALERT(JOINER)`, `LEADER EXIT POP UP ALERT CONFIRM`

### Rules

**Arrive**
- Arrived = within 20 m of the destination, or "I've Arrived" (below). Offline members count as not arrived; members who exited are not counted.
- **I've Arrived:** a destination's point is not always where the group parks; in a big mall a car can stop 200 m away and never come within 20 m. Within 1 km of the point, the pulled-up card shows "I've Arrived" (leader and members), between Edit Route and End Trip or Exit Trip. It hides once the car has arrived.
  - Tapping it asks first: "Arrived at Tunjungan Plaza?" · "You are 200 m from the destination point. Are you sure you have arrived?" with "Cancel" and "I've Arrived". The distance is rounded to 10 m.
  - Confirming counts the car as arrived on every phone, as if it were within 20 m. It counts for that destination only: a New Destination starts afresh. A reroute or Edit Route that keeps the destination in the same place keeps it.
  - A car that has arrived this way is not "stopped": it gets no "[name] has stopped" banner.
  - If saving fails (no network), a message says why and the button stays, so the driver can try again.

| Who | Not everyone arrived | Everyone arrived |
| --- | --- | --- |
| Member who arrived | "You have arrived" · "Waiting for everyone to arrive" | "Everyone has arrived!" |
| Leader who arrived | "You have arrived" · "Waiting for everyone to arrive" + "New Destination" + "End Trip" | "Everyone has arrived!" · "Continue your trip?" + "New Destination" + "End Trip" |
| Leader alone (US-05, "Leader alone") | — | "You have arrived!" · "Continue your trip?" + "New Destination" (yellow) + "End Trip" |

- The leader is never blocked by late cars.
- A leader alone has nobody to wait for, so the card never says "everyone", and the map, CarPlay and the Live Activity show no "1/1" count.

**New Destination**
- Opens the planner (US-01) with the start point locked to the current destination.
- Saving keeps the same trip, room code and members, sets the trip back to `LOBBY` with the new route, and moves every phone to the Trip Room; ready status then uses the new start point.
- Going back without saving returns to the map.

**Leave and end**

| Who | Where | Button | Confirmation | Result |
| --- | --- | --- | --- | --- |
| Member | Trip Room | "Exit Trip" (round button at the top left, in the place of Back) | "Exit the room?" | I leave; Home opens |
| Member | On the road | "Exit Trip" | "Exit trip?" · "Your car disappears from every map." | I leave; my car disappears from every map |
| Leader | Trip Room | "End Trip" (round button at the top left, in the place of Back) | "Exit and end the trip for everyone? All members will leave this trip." | Trip `CANCELLED` for everyone |
| Leader | On the road | "End Trip" | "End trip?" — or, if not everyone arrived, "End trip?" · "Not everyone has arrived yet." | Trip `ENDED` for everyone |
| Leader | Draft card | "New Trip" (US-03) | "Create a new trip? Your current trip will end for everyone." | Old trip ends for everyone |

- Every confirmation is the shared dialog (US-04, "Confirmations") with "Cancel" and "Confirm".
- When the trip ends, every member sees "The leader ended the trip." and returns to Home within 2 seconds. Members who are offline get it when they reconnect.
- Leaving or ending stops location sharing and removes the trip from the device.
- If the last member leaves, the leader stays in the trip and can still exit or end it.

**Needs lo-fi**
- `LEADER EXIT POP UP ALERT CONFIRM` ("Exit the room and set a new leader?") must change to the end-for-everyone warning above.
- Copy check for "End trip?" · "Not everyone has arrived yet."
- Lo-fi grammar is corrected: "Everyone has arrived!", "Waiting for everyone to arrive".

### Acceptance criteria

```gherkin
Feature: Arrive, continue, leave and end

  Background:
    Given trip "897654" is IN_TRIP with leader "Agus" and members "Budi" and "Citra"
    And the destination is "Ciputra World Surabaya"

  Scenario: Member arrives first
    When "Budi" comes within 20 m of the destination
    Then "Budi" sees "You have arrived" and "Waiting for everyone to arrive"

  Scenario: Member says they arrived in a big mall
    Given "Budi" is parked 200 m from the destination's point
    When "Budi" taps "I've Arrived"
    Then "Budi" sees "Arrived at Ciputra World Surabaya?" and "You are 200 m from the destination point. Are you sure you have arrived?"
    When "Budi" taps "I've Arrived" again
    Then every phone counts "Budi" as arrived
    And "Budi" sees "You have arrived" and "Waiting for everyone to arrive"

  Scenario: Arrival survives a reroute
    Given "Budi" said "I've Arrived" 200 m from the destination's point
    When the route is recalculated with the same destination
    Then every phone still counts "Budi" as arrived
    And no phone shows "Budi has stopped"

  Scenario: Far from the destination
    Given "Budi" is 5 km from the destination
    Then the card has no "I've Arrived"

  Scenario: Leader arrives before everyone
    Given "Citra" is 500 m behind
    When "Agus" arrives
    Then "Agus" sees "Waiting for everyone to arrive" with "New Destination" and "End Trip"

  Scenario: Everyone arrives
    When "Agus", "Budi" and "Citra" have all arrived
    Then "Agus" sees "Everyone has arrived!", "Continue your trip?", "New Destination" and "End Trip"
    And "Budi" and "Citra" see "Everyone has arrived!"

  Scenario: Leader arrives alone
    Given "Agus" started the trip alone
    When "Agus" arrives
    Then "Agus" sees "You have arrived!", "Continue your trip?", "New Destination" and "End Trip"
    And the map, CarPlay and the Live Activity show no arrived count

  Scenario: Continue to a new destination
    When "Agus" taps "New Destination"
    Then the planner opens with the start point "Ciputra World Surabaya" locked
    When "Agus" picks "Pakuwon mall" and saves
    Then the trip is in LOBBY with the same room code and members
    And every phone shows the Trip Room with the new route within 2 seconds

  Scenario: End after everyone arrived
    Given everyone has arrived
    When "Agus" taps "End Trip" and confirms "End trip?"
    Then the trip is ENDED
    And "Budi" and "Citra" see "The leader ended the trip." and return to Home within 2 seconds

  Scenario: End before everyone arrived
    Given "Citra" has not arrived
    When "Agus" taps "End Trip"
    Then "Agus" sees "End trip?" and "Not everyone has arrived yet."
    When "Agus" taps "Confirm"
    Then the trip is ENDED

  Scenario: Member exits on the road
    When "Budi" taps "Exit Trip" and confirms "Exit trip?"
    Then "Budi" is on Home and stops sharing location
    And the car of "Budi" disappears from every map within 2 seconds
    And the trip continues for "Agus" and "Citra"

  Scenario: Member exits the Trip Room
    Given the trip is in LOBBY
    When "Budi" taps "Exit Trip" and confirms "Exit the room?"
    Then "Budi" is on Home and the others no longer see him

  Scenario: Leader exits the Trip Room
    Given the trip is in LOBBY
    When "Agus" taps "End Trip"
    Then "Agus" sees "Exit and end the trip for everyone? All members will leave this trip."
    When "Agus" taps "Confirm"
    Then the trip is CANCELLED and every phone returns to Home

  Scenario: Leader leaves without ending
    Given the trip is in LOBBY and "Agus" handed the lead to "Budi"
    When "Agus" taps "Exit Trip" and confirms "Exit the room?"
    Then the trip continues with "Budi" as leader

  Scenario: Cancel
    When anyone taps "Cancel" on a confirmation
    Then nothing changes
```

### Data

| Action | Entity | Effect |
| --- | --- | --- |
| Arrived | Derived | distance to destination ≤ 20 m, or `arrivedAtWaypointID` = the destination |
| I've Arrived | `Participant` | `arrivedAtWaypointID: destination.id` |
| New Destination | `Waypoint`, `Route`, `Trip` | replace waypoints (new start = old destination); new route version; `status: LOBBY`, `currentWaypointIndex: 0` |
| Member exits | `Participant` | delete own record |
| Leader exits or ends | `Trip` | `status: CANCELLED` (LOBBY) or `ENDED` (IN_TRIP), `endedAt: now` |
| Every phone | Device | stop location updates, clear `activeTripID` |

---

<a id="us-08"></a>
## US-08 — As a leader or member, I want to ask Siri about the trip so that I know where the group is without looking at the phone.

**Lo-fi:** none; Siri draws its own screens. Mockup: the Siri screens in the feature proposal shared with the team. Decision record: [ADR 0030](../docs/adr/0030-SiriWithAppIntents.md).

### Rules

**When Siri can answer**
- Siri answers while the trip map is open on this phone, also with the screen locked, another app in front, or on CarPlay. It never opens the app.
- Otherwise (no trip, the Trip Room, or the app was closed) every phrase answers "No trip is on the road. Open Lezgo to start or join one."
- Every answer is spoken. On the phone, Siri also shows it as a small card; on CarPlay it is spoken only.
- Siri cannot end or exit a trip, remove a participant or hand over the lead. Those stay on the screen with their confirmation (US-05, US-07).
- "Join a trip" and "Create a trip" work without a trip on the road. "Join a trip" joins right away and opens the Trip Room; "Create a trip" opens Set Route with the destination filled in, and the person finishes on the screen.

**Phrases**

Each action has more than one phrase; the app's name is always in it. These are the main ones.

| Phrase | Who | Answer |
| --- | --- | --- |
| "Where's the leader in Lezgo" | Member | Where the leader is |
| "Where's [name] in Lezgo" | Everyone | Where that car is. Siri asks "Which car?" when the name is unclear |
| "Is everyone with me in Lezgo" | Everyone | Which cars are with the group |
| "How long left in Lezgo" | Everyone | Time and distance to the destination |
| "Mute Lezgo" / "Unmute Lezgo" | Everyone | Turns voice guidance and chimes off or on |
| "I've arrived in Lezgo" | Everyone | "I've Arrived" (US-07), after a question |
| "Join a trip in Lezgo" | Anyone | Asks for the room code, joins the trip, then opens the Trip Room |
| "Create a trip in Lezgo" | Anyone | Asks "Where to?", then opens Set Route searching for that place |

**Where a car is** (the leader, or a car by name)
- "Agus is 1.2 km ahead, on Ahmad Yani Street." "ahead" or "behind" follows the group's road; "away" when either car is off it. Under 1 km the distance is in metres, rounded to 10 m; from 1 km, in km with one decimal.
- Within 50 m: "Agus is right next to you."
- Street not known yet: "Agus is 1.2 km ahead."
- Location not known yet: "Agus's location isn't known yet." This phone's own location not known yet: "Your location isn't known yet."
- Offline: "Agus is offline. Last seen 3 min ago."
- The leader asking for the leader: "You're the leader." Anyone asking for themself: "That's you." A car that left the trip: "That car isn't on this trip."
- A car with no name uses its group name ("Car 3"), as on the map.

**Is everyone with me**
- A car is with the group when it is online and has no formation alert. The leader counts. This phone's own car always counts as online.
- Everyone with the group: "All 4 cars are with the group." Alone in the trip: "You're the only car in the trip."
- Otherwise: "3 of 4 cars are with the group." and then one sentence for each car that is not, in the order of the alert banners (US-06), offline cars last: "Budi passed the destination.", "Budi is off the route.", "Budi passed a checkpoint.", "Citra is ahead of the leader.", "Dewi is offline." For this phone's own car: "You're off the route." and so on.
- A car that has arrived (US-07) is with the group, whatever its last alert. A stopped car is still with the group: it is on the road.

**How long left**
- "14 min to Pantai Parangtritis, 12 km." Without a known distance: "14 min to Pantai Parangtritis." Over an hour: "1 hr, 5 min to Pantai Parangtritis."
- With an unvisited checkpoint ahead, then: "Next stop: Rest Area KM 57, 4.1 km away." (distance along the group's road). MapKit only gives the time to the destination, so the checkpoint has no time.
- Without guidance yet: "The time left isn't known yet."

**Mute and unmute**
- The same switch as the map's Mute button (US-06, "Sound"); the map and CarPlay show the new state at once.
- "Voice alerts are off. Banners still show on the map." / "Voice alerts are on." Asking for the state it is already in gives the same answer.

**Join a trip**
- Siri asks "What's the room code?". The driver says the 6 digits, with or without pauses ("245 245"), or as words ("two four five two four five").
- The code cannot be said in the first sentence: Apple lets a Siri phrase hold only fixed words or values the app lists in advance, never a free number. "Join 245245 in Lezgo" matches no phrase, so Siri only opens Lezgo. Other ways to start: "Join a room in Lezgo", "Join trip in Lezgo", "Join a Lezgo room", "Enter a room code in Lezgo".
- Anything that is not 6 digits: Siri asks again, "That isn't a 6-digit room code. What's the room code?"
- A valid code joins the trip at once, exactly as "Enter" in the join dialog does (US-02), and Lezgo opens the Trip Room (or the map for a trip already on the road). Siri says "You joined room 245245." A misheard code that happens to exist joins that trip; the person leaves it with "Exit Trip" in the Trip Room.
- A code with no trip, or an ended trip: Siri says the same message as the join dialog ("No trip found with this code.", "This trip has ended.") and nothing opens.
- With a trip already on the phone: "You're already in a trip. Open Lezgo to continue it." and nothing changes.

**Create a trip**
- Siri asks "Where to?". The place cannot be said in the first sentence, for the same reason as a room code. Other phrases: "Plan a trip in Lezgo", "Start a Lezgo trip".
- An empty answer: Siri asks again, "Where do you want to go?"
- Lezgo opens Set Route (US-01) with the current location as the start point and the destination search already showing the place ("Malang"). The person picks the right result, checks the route and taps "Next" as usual. Siri never picks a place or creates the trip itself: "Malang" can mean several places, and the route needs a look on the map.
- With a trip already on the phone (on the road, in the Trip Room or a draft, US-03): "You're already in a trip. Open Lezgo to continue it." and nothing opens. The place is cut to 100 characters.

**I've arrived**
- Follows the "I've Arrived" rules (US-07): only within 1 km of the destination, and only before the car has arrived.
- Siri asks first: "Arrived at Pantai Parangtritis?" The driver answers "Yes" or "No", or taps on the phone.
- Yes: "You've arrived. Waiting for everyone to arrive.", or "Everyone has arrived!" when this car was the last.
- Further than 1 km: "You're 5.2 km from Pantai Parangtritis. Say it again when you're closer."
- Already arrived: "You've already arrived."
- Saving fails: "Couldn't save your arrival. Check your connection and try again."

### Acceptance criteria

```gherkin
Feature: Ask Siri about the trip

  Background:
    Given trip "897654" is IN_TRIP with leader "Agus" and members "Budi" and "Citra"
    And the destination is "Pantai Parangtritis"
    And the trip map is open on "Budi"'s phone, with the screen locked

  Scenario: Where is the leader
    Given "Agus" is 1.2 km ahead of "Budi" on "Ahmad Yani Street"
    When "Budi" asks Siri "Where's the leader in Lezgo"
    Then Siri says "Agus is 1.2 km ahead, on Ahmad Yani Street."
    And the app does not open

  Scenario: Leader is offline
    Given "Agus" was last seen 3 minutes ago
    When "Budi" asks Siri "Where's the leader in Lezgo"
    Then Siri says "Agus is offline. Last seen 3 min ago."

  Scenario: Leader asks for the leader
    When "Agus" asks Siri "Where's the leader in Lezgo"
    Then Siri says "You're the leader."

  Scenario: Where is a car by name
    Given "Citra" is 400 m behind "Budi" on "Jalan Malioboro"
    When "Budi" asks Siri "Where's Citra in Lezgo"
    Then Siri says "Citra is 400 m behind, on Jalan Malioboro."

  Scenario: Everyone is with the group
    Given no car has an alert and every car is online
    When "Agus" asks Siri "Is everyone with me in Lezgo"
    Then Siri says "All 3 cars are with the group."

  Scenario: A car is off the route
    Given "Citra" is off the route
    When "Agus" asks Siri "Is everyone with me in Lezgo"
    Then Siri says "2 of 3 cars are with the group. Citra is off the route."

  Scenario: Time left with a checkpoint
    Given the next unvisited checkpoint is "Rest Area KM 57", 4.1 km along the road
    And the destination is 14 minutes and 12 km away
    When "Budi" asks Siri "How long left in Lezgo"
    Then Siri says "14 min to Pantai Parangtritis, 12 km. Next stop: Rest Area KM 57, 4.1 km away."

  Scenario: Mute by voice
    When "Budi" asks Siri "Mute Lezgo"
    Then Siri says "Voice alerts are off. Banners still show on the map."
    And the trip map and CarPlay show "Unmute"

  Scenario: Arrive by voice
    Given "Budi" is parked 200 m from the destination's point
    When "Budi" asks Siri "I've arrived in Lezgo"
    Then Siri asks "Arrived at Pantai Parangtritis?"
    When "Budi" answers "Yes"
    Then every phone counts "Budi" as arrived
    And Siri says "You've arrived. Waiting for everyone to arrive."

  Scenario: Arrive by voice too far away
    Given "Budi" is 5.2 km from the destination
    When "Budi" asks Siri "I've arrived in Lezgo"
    Then Siri says "You're 5.2 km from Pantai Parangtritis. Say it again when you're closer."
    And nothing changes

  Scenario: No trip on the road
    Given no trip map is open on the phone
    When anyone asks Siri "Where's the leader in Lezgo"
    Then Siri says "No trip is on the road. Open Lezgo to start or join one."

  Scenario: Join a trip by voice
    Given "Dewi" has no trip
    When "Dewi" asks Siri "Join a trip in Lezgo"
    Then Siri asks "What's the room code?"
    When "Dewi" answers "897 654"
    Then "Dewi" joins trip "897654"
    And Siri says "You joined room 897654."
    And Lezgo opens the Trip Room

  Scenario: Join a trip that does not exist
    Given there is no trip "111111"
    When "Dewi" asks Siri "Join a trip in Lezgo" and answers "111111"
    Then Siri says the join dialog's not-found message
    And "Dewi" has no trip

  Scenario: Join with a wrong code
    When "Dewi" asks Siri "Join a trip in Lezgo" and answers "89765"
    Then Siri says "That isn't a 6-digit room code. What's the room code?"

  Scenario: Create a trip by voice
    Given "Dewi" has no trip
    When "Dewi" asks Siri "Create a trip in Lezgo"
    Then Siri asks "Where to?"
    When "Dewi" answers "Malang"
    Then Lezgo opens Set Route with the destination search showing "Malang"

  Scenario: Create a trip while already in one
    Given "Budi" is in trip "897654"
    When "Budi" asks Siri "Create a trip in Lezgo" and answers "Malang"
    Then Siri says "You're already in a trip. Open Lezgo to continue it."

  Scenario: Siri cannot end the trip
    When "Agus" asks Siri "End my trip in Lezgo"
    Then Lezgo offers no action for it and the trip continues
```

### Data

| Action | Entity | Effect |
| --- | --- | --- |
| Questions | Derived | read from the open trip map; nothing is saved |
| Mute / Unmute | Device | the trip map's mute setting (ADR 0024) |
| I've arrived | `Participant` | `arrivedAtWaypointID: destination.id`, as in US-07 |

---

## Trip history / recap (supporting screen, not a user story)

This section documents a screen that already ships, not a new user story. It has no US ID and no row in the Stories table because there is no new story to turn into a parent issue: the decision to keep the recap is recorded in [ADR 0037](../docs/adr/0037-TripHistoryAndRecapScreen.md) (issue #418), and the copy below is the copy in `Lezgo/Resources/Localizable.xcstrings`.

**Needs lo-fi:** no lo-fi screen for the recap has been attached to an issue yet.

### Rules

- Home has a "Trip History" button that opens the recap as a full-screen cover; "Back to Home" closes it.
- The list shows ended and cancelled trips with a route thumbnail, destination, date, avatars and "N people · N km". "Search" matches destination name or date; the sort menu offers "Newest First" and "Oldest First".
- With no history the list says "No Past Trips" · "Completed trips will appear here."; a search with no match says "No Trips Found" · "Try searching with a different destination name."
- If fetching fails and there is no cached history, the list says "Unable to Load Trips" · "Failed to retrieve trip history from iCloud." with "Retry".
- Tapping a trip opens its detail: route map, "Overview" with "Time Spent" and "Total Distance", and "Participants".
- "Share Trip Recap" opens a carousel of recap cards. A card can be shared or saved to Photos. Saving asks for add-only Photos access the first time and changes no trip data; refusing it leaves the trip as it was. If a picture cannot be made, "Couldn't make the picture" · "Check your connection and try again." with "OK".

### Copy

| Key | Where |
| --- | --- |
| `Trip History` | Home button and recap screen title |
| `Share Trip Recap` | Detail view's share button |
| `Time Spent` | Detail view's overview figure |
| `Total Distance` | Detail view's overview figure |

### Acceptance criteria

```gherkin
Feature: Trip history and recap

  Scenario: No ended or cancelled trips
    Given no ended or cancelled trip is available on this phone
    When I open "Trip History" from Home
    Then I see "No Past Trips" and "Completed trips will appear here."

  Scenario: Search by destination and sort
    Given one ended trip to Surabaya and one to Bandung, with different dates
    When I search "Surabaya"
    Then only the trip to Surabaya is listed
    When I choose "Oldest First"
    Then the listed trips run from oldest to newest

  Scenario: Search by date
    Given one ended trip dated "12 November 2026" and one dated "10 November 2026"
    When I search "12 November 2026"
    Then only the trip dated "12 November 2026" is listed

  Scenario: Detail and recap cards
    Given an ended trip is listed
    When I tap its card
    Then I see the route, "Time Spent", "Total Distance" and the participants
    When I tap "Share Trip Recap"
    Then I see recap cards I can share or save

  Scenario: Save a card to Photos
    Given the recap card carousel is open
    When I tap "Save" and allow adding photos
    Then the selected card is saved to Photos
    When I tap "Save" and do not allow adding photos
    Then no card is saved and the ended trip is unchanged
```

### Data

| Action | Entity | Effect |
| --- | --- | --- |
| Read | Derived from `Trip`, `Waypoint`, `Route`, `Participant` | one recap per ended or cancelled trip: destination, date, distance from the route polyline, duration, stops, start point and participants with their avatars |
| Offline fallback | Device | `UserDefaults` key `trip_recaps_history` caches the last fetched recaps; CloudKit stays the source |
| Save card | Device | add-only Photos access; no trip or participant record is written |
