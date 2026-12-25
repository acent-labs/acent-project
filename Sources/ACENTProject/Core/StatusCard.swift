import Foundation

package struct StatusCard: Equatable {

    package init(session: UUID, projectID: String, itemID: String, fieldID: String, original: String?) {
        self.session = session

        self.projectID = projectID

        self.itemID = itemID

        self.fieldID = fieldID

        self.original = original

    }

    package let session: UUID
    package let projectID: String
    package let itemID: String
    package let fieldID: String
    package let original: String?
}
