//
//  RouteLinePiecesTests.swift
//  LezgoTests
//

import Testing
@testable import Lezgo

/// MapKit leaves parts of one very long line undrawn when the map is zoomed in on a street, so the trip map draws the
/// route as short pieces that meet end to end.
struct RouteLinePiecesTests {
    /// About 111 m apart, going north.
    private func Line(pointCount: Int) -> [Coordinate] {
        (0..<pointCount).map { Coordinate(latitude: -7.3 + Double($0) * 0.001, longitude: 112.63) }
    }

    @Test func ShortLineStaysOnePiece() {
        let line = Line(pointCount: 5)

        #expect(RouteLinePieces.Split(line) == [line])
    }

    @Test func NoLineGivesNoPieces() {
        #expect(RouteLinePieces.Split([]).isEmpty)
        #expect(RouteLinePieces.Split([Coordinate(latitude: -7.3, longitude: 112.63)]).isEmpty)
    }

    @Test func LongLineIsCutIntoShortPieces() {
        let pieces = RouteLinePieces.Split(Line(pointCount: 200))

        #expect(pieces.count > 1)
        for piece in pieces {
            let length = zip(piece, piece.dropFirst()).reduce(0) { $0 + $1.0.Distance(to: $1.1) }
            #expect(length <= RouteLinePieces.pieceLength)
        }
    }

    @Test func PiecesMeetWithoutAGap() {
        let line = Line(pointCount: 200)
        let pieces = RouteLinePieces.Split(line)

        for (piece, next) in zip(pieces, pieces.dropFirst()) {
            #expect(piece.last == next.first)
        }
        let joined = pieces.prefix(1).flatMap { $0 } + pieces.dropFirst().flatMap { $0.dropFirst() }
        #expect(joined == line)
    }

    @Test func LegLongerThanAPieceIsItsOwnPiece() {
        let start = Coordinate(latitude: -7.3, longitude: 112.63)
        let farAway = Coordinate(latitude: -7.4, longitude: 112.63)
        let afterThat = Coordinate(latitude: -7.4005, longitude: 112.63)

        let pieces = RouteLinePieces.Split([start, farAway, afterThat])

        #expect(pieces == [[start, farAway], [farAway, afterThat]])
    }
}
