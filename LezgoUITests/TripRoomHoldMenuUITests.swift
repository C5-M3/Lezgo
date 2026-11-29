//
//  TripRoomHoldMenuUITests.swift
//  LezgoUITests
//
//  Created by Oky Faishal on 28/10/26.
//

import XCTest

/// The menu of a held avatar and Edit Profile (US-04, "Manage participants"; US-05, "Remove members"). These run as
/// UI tests because a hold, the menu and the sheet are SwiftUI behavior that a view model test cannot see.
final class TripRoomHoldMenuUITests: TripRoomUITestCase {
    /// "Cancel" keeps Budi; "Remove" takes Budi out of the trip.
    @MainActor
    func testRemoveFromTripRemovesTheMemberOnlyAfterConfirming() throws {
        Launch(debugScreen: "tripRoomLeader")

        app.HoldAvatar(named: "Budi")
        let remove = app.buttons["Remove from Trip"]
        XCTAssertTrue(remove.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Set as Trip Leader"].exists)
        XCTAssertTrue(app.buttons["Edit Details"].exists)
        Attach(named: "Menu of Budi held by the leader")

        remove.tap()
        XCTAssertTrue(app.Dialog("Remove Budi from the trip?").waitForExistence(timeout: 3))
        Attach(named: "Remove dialog")
        app.dialog.buttons["Cancel"].tap()
        XCTAssertTrue(app.ParticipantAvatar(named: "Budi").exists, "Cancel must keep Budi")

        app.HoldAvatar(named: "Budi")
        app.buttons["Remove from Trip"].tap()
        app.Dialog("Remove Budi from the trip?").buttons["Remove"].tap()

        let budi = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Budi,")).firstMatch
        XCTAssertFalse(budi.waitForExistence(timeout: 3))
        Attach(named: "Participants after removing Budi")
    }

    /// The leader cannot remove or hand over to themselves, so their own menu has only "Edit Details".
    @MainActor
    func testLeaderHoldingTheirOwnAvatarSeesOnlyEditDetails() throws {
        Launch(debugScreen: "tripRoomLeader")

        app.HoldAvatar(named: "Agus")

        XCTAssertTrue(app.buttons["Edit Details"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Remove from Trip"].exists)
        XCTAssertFalse(app.buttons["Set as Trip Leader"].exists)
    }

    @MainActor
    func testMemberHoldingTheirOwnAvatarSeesOnlyEditDetails() throws {
        Launch(debugScreen: "tripRoomMember")

        app.HoldAvatar(named: "Budi")

        XCTAssertTrue(app.buttons["Edit Details"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Remove from Trip"].exists)
        XCTAssertFalse(app.buttons["Set as Trip Leader"].exists)
        // The lobby hint leaves the accessibility tree with the rest of the room while the modal menu is up (#394).
        XCTAssertFalse(app.staticTexts["Hold to edit your profile"].exists)
    }

    @MainActor
    func testMemberHoldingSomeoneElseGetsNoMenu() throws {
        Launch(debugScreen: "tripRoomMember")

        app.HoldAvatar(named: "Agus")

        XCTAssertFalse(app.buttons["Edit Details"].waitForExistence(timeout: 2))
    }

    /// Tapping an avatar does nothing: only a hold opens something.
    @MainActor
    func testTappingAnAvatarDoesNothing() throws {
        Launch(debugScreen: "tripRoomLeader")

        app.ParticipantAvatar(named: "Budi").tap()

        XCTAssertFalse(app.buttons["Save"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.buttons["Edit Details"].exists)
        XCTAssertTrue(app.staticTexts["Hold to manage participants"].exists)
    }

    /// Picking another avatar and saving shows it in Participants.
    @MainActor
    func testChosenAvatarShowsInParticipants() throws {
        Launch(debugScreen: "tripRoomLeader")

        app.HoldAvatar(named: "Budi")
        app.buttons["Edit Details"].tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 3))
        Attach(named: "Edit Profile of Budi")
        let pink = app.buttons["Pink avatar"].firstMatch
        XCTAssertTrue(pink.waitForExistence(timeout: 3))

        pink.tap()
        XCTAssertTrue(pink.waitForExistence(timeout: 2))
        app.buttons["Save"].tap()

        let budi = app.ParticipantAvatar(named: "Budi")
        XCTAssertTrue(budi.waitForExistence(timeout: 3))
        XCTAssertTrue(budi.label.contains("Pink avatar"), "Budi's avatar is \(budi.label)")
        Attach(named: "Budi with the pink avatar")
    }

    /// Scrolling the avatars chooses the one in the middle: there is no select button, and the list has no end.
    @MainActor
    func testScrollingChoosesTheAvatarInTheMiddle() throws {
        Launch(debugScreen: "tripRoomLeader")

        app.HoldAvatar(named: "Budi")
        app.buttons["Edit Details"].tap()
        let chosen = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'avatar' AND isSelected == true"))
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 3))
        XCTAssertEqual(chosen.count, 1)
        XCTAssertEqual(chosen.firstMatch.label, "Purple avatar")

        for _ in 0..<8 {
            // The chosen avatar always stays in the middle, so it is always on screen to swipe.
            chosen.firstMatch.swipeLeft()
        }

        XCTAssertEqual(chosen.count, 1)
        XCTAssertNotEqual(chosen.firstMatch.label, "Purple avatar", "Scrolling must choose another avatar")
        Attach(named: "Edit Profile after scrolling the avatars")
    }

    /// The overlay claims `.isModal`, so the room behind it must not stay in the accessibility tree (ROOM-03, #394).
    @MainActor
    func testHeldAvatarMenuHidesBackgroundControlsFromAccessibility() throws {
        Launch(debugScreen: "tripRoomLeader")

        app.HoldAvatar(named: "Budi")
        XCTAssertTrue(app.buttons["Remove from Trip"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Start Trip"].exists, "Start Trip stayed behind the modal menu")
        XCTAssertFalse(app.buttons["Add participants"].exists, "Add participants stayed behind the modal menu")
        XCTAssertFalse(app.buttons["End Trip"].exists, "End Trip stayed behind the modal menu")
        XCTAssertFalse(app.staticTexts["Participants"].exists, "Participants stayed behind the modal menu")
        // A direct cell-label query: ParticipantAvatar(named:) waits and scrolls, so it cannot assert absence.
        // "avatar" keeps it from matching the overlay's own "Budi, White Brio" details.
        let budiCell = app.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "Budi,", "avatar")
        ).firstMatch
        XCTAssertFalse(budiCell.exists, "A participant cell stayed behind the modal menu")
        Attach(named: "Hold menu with the room hidden from VoiceOver")
    }

    /// The Precise Location notice keeps its place while the modal menu is up, but its glass Settings button must
    /// leave the accessibility tree: removing the whole notice reflowed the room (ROOM-03, #437).
    @MainActor
    func testHeldAvatarMenuHidesPreciseLocationSettingsButton() throws {
        Launch(debugScreen: "tripRoomLeader", extraArguments: ["-ForceImpreciseLocation", "-RevealRoomForLayout"])

        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 10))

        // The notice's button must leave the tree while the room keeps its layout; press an avatar that is wholly
        // above the inset, so the hold cannot land on a button instead (#437).
        HoldAvatarAboveBottomAction(named: "Agus")
        XCTAssertTrue(app.buttons["Edit Details"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Open Settings"].exists, "Precise Location's glass button stayed behind the menu")
        Attach(named: "Hold menu with the Precise Location notice hidden from VoiceOver")
    }

    /// The bottom action keeps the glass button's real height while the menu is up, so a lobby scrolled to the bottom
    /// does not jump when the inset is resized (#437). At AX5 that button is taller than the reserved 56 pt row.
    @MainActor
    func testBottomActionKeepsItsFrameWhileHoldingAtAX5() throws {
        Launch(debugScreen: "tripRoomLeader", extraArguments: ["-ForceAccessibility5", "-RevealRoomForLayout"])

        let bottomAction = app.descendants(matching: .any).matching(identifier: "TripRoomBottomAction").firstMatch
        XCTAssertTrue(bottomAction.waitForExistence(timeout: 10))
        let startTrip = app.buttons["Start Trip"]
        XCTAssertTrue(startTrip.waitForExistence(timeout: 10))

        let before = bottomAction.frame
        let buttonHeight = startTrip.frame.height
        XCTAssertGreaterThan(buttonHeight, 90, "The AX5 glass button must be taller than the old 56 pt row")
        XCTAssertGreaterThan(before.height, 90, "AX5 must set the inset from the glass button, not the 56 pt row")

        app.HoldAvatar(named: "Agus")
        XCTAssertTrue(app.buttons["Edit Details"].waitForExistence(timeout: 3))

        let after = bottomAction.frame
        XCTAssertEqual(after.height, before.height, accuracy: 1, "The bottom inset shrank while the menu was open")
        XCTAssertEqual(after.origin.y, before.origin.y, accuracy: 1, "The bottom inset moved while the menu was open")
        XCTAssertGreaterThanOrEqual(after.height, buttonHeight, "The inset must still fit the AX5 button")
        Attach(named: "Hold menu at AX5 with the bottom inset kept")
    }

    /// Keeping the Precise Location card while only its Settings button leaves the tree must not reflow the page:
    /// the overview and the participants keep their positions while the menu is open (#437).
    @MainActor
    func testHoldingKeepsPreciseLocationNoticeLayout() throws {
        Launch(
            debugScreen: "tripRoomLeader",
            extraArguments: ["-ForceImpreciseLocation", "-RevealRoomForLayout"]
        )

        XCTAssertTrue(app.buttons["Open Settings"].waitForExistence(timeout: 10))
        // Scroll before measuring, so the scroll is not read as a reflow and the press cannot land on Start Trip
        // instead of the cell (#437).
        let avatar = ScrollAvatarAboveBottomAction(named: "Agus")

        let overview = app.staticTexts["Overview"]
        let participants = app.staticTexts["Participants"]
        XCTAssertTrue(overview.exists)
        XCTAssertTrue(participants.exists)
        let overviewBefore = overview.frame
        let participantsBefore = participants.frame

        avatar.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["Edit Details"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Open Settings"].exists, "Precise Location's glass button stayed behind the menu")

        XCTAssertEqual(overview.frame.origin.y, overviewBefore.origin.y, accuracy: 1, "Overview moved while held")
        XCTAssertEqual(overview.frame.height, overviewBefore.height, accuracy: 1, "Overview resized while held")
        XCTAssertEqual(
            participants.frame.origin.y, participantsBefore.origin.y, accuracy: 1, "Participants moved while held"
        )
        XCTAssertEqual(
            participants.frame.height, participantsBefore.height, accuracy: 1, "Participants resized while held"
        )
        Attach(named: "Hold menu with the Precise Location card kept in place")
    }
}
