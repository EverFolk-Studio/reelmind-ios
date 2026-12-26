import UIKit
import CloudKit
import SwiftUI

// MARK: - CloudKitShareSheet (ReelMind target only)

public struct CloudKitShareSheet: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer

    public init(share: CKShare, container: CKContainer) {
        self.share = share
        self.container = container
    }

    public func makeUIViewController(context: Context) -> UICloudSharingController {
        let sharingController = UICloudSharingController(share: share, container: container)
        // Set available permissions for iOS 16+
        if #available(iOS 16.0, *) {
            sharingController.availablePermissions = [.allowReadWrite, .allowPrivate]
        }
        return sharingController
    }

    public func updateUIViewController(_ uiViewController: UICloudSharingController, context: Context) {
        // No-op: the sharing controller's state is managed by the system.
    }
}