import SwiftUI

/// Small circular avatar representing the active workspace: the stored organization
/// logo when available, otherwise a neutral SF Symbol fallback.
///
/// `refreshToken` is part of the value so callers can rotate it after picking or
/// removing a logo; SwiftUI then re-evaluates `body`, which re-reads the on-disk cache.
public struct OrganizationBadgeView: View {
    public let organization: Organization?
    public var size: CGFloat = 18
    public var refreshToken: UUID = UUID()

    public init(
        organization: Organization?,
        size: CGFloat = 18,
        refreshToken: UUID = UUID()
    ) {
        self.organization = organization
        self.size = size
        self.refreshToken = refreshToken
    }

    public var body: some View {
        // Touch the token so a rotated value always produces a distinct view value.
        let _ = refreshToken

        Group {
            if organization == nil {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: size))
            } else if let uiImage = OrganizationLogoStore.shared.loadLogoImage(for: organization) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            } else {
                Image("EverFolkOrgLogo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(Circle())
            }
        }
    }
}
