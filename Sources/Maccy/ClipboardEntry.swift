import Foundation

enum ClipboardEntry: Equatable {
    case text(String)
    case image(Data)
}
