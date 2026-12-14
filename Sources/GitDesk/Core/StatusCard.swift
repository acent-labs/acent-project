import Foundation
import CoreTransferable
import UniformTypeIdentifiers

struct StatusCard: Codable, Equatable, Transferable {
    let session: UUID
    let projectID: String
    let itemID: String
    let fieldID: String
    let original: String?

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "app.git-desk.mac.status-card"))
            .visibility(.ownProcess)
    }
}
