//
//  RouteLinePieces.swift
//  Lezgo
//

import CoreLocation

/// Cuts a route line into short pieces that meet end to end.
///
/// MapKit draws a line tile by tile, and with a line a hundred kilometres long it sometimes leaves the tiles around
/// the car empty while the map is zoomed in on the street, so the route ahead vanishes for a few seconds. Short pieces
/// are each drawn in full.
enum RouteLinePieces {
    /// The longest piece, in metres, unless one leg of the line is longer by itself.
    static let pieceLength: CLLocationDistance = 1_000

    /// `line` in pieces of at most `pieceLength`; each piece starts where the one before ends. A line with fewer than
    /// two points has no pieces.
    static func Split(_ line: [Coordinate]) -> [[Coordinate]] {
        guard let first = line.first, line.count > 1 else { return [] }
        var pieces: [[Coordinate]] = []
        var piece = [first]
        var length: CLLocationDistance = 0
        for point in line.dropFirst() {
            let leg = piece[piece.count - 1].Distance(to: point)
            if length + leg > pieceLength, piece.count > 1 {
                pieces.append(piece)
                piece = [piece[piece.count - 1]]
                length = 0
            }
            piece.append(point)
            length += leg
        }
        pieces.append(piece)
        return pieces
    }
}
