import Foundation

struct StatusCard: Equatable {
    let session: UUID
    let projectID: String
    let itemID: String
    let fieldID: String
    let original: String?
}
