import Foundation

public enum MembersFormatting {
    public static let invitableRoles = ["admin", "member"]

    public static func roleLabel(_ role: String) -> String {
        switch role {
        case "owner": "Owner"
        case "admin": "Admin"
        case "member": "Member"
        default: role
        }
    }

    public static func initials(for name: String) -> String {
        name.split(whereSeparator: \.isWhitespace)
            .prefix(2)
            .compactMap(\.first)
            .map { String($0).uppercased() }
            .joined()
    }

    public static func inviteLink(baseURL: URL, invitationId: String) -> String {
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        components?.path = "/accept-invitation/\(invitationId)"
        components?.query = nil
        components?.fragment = nil
        return components?.string
            ?? "\(baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/accept-invitation/\(invitationId)"
    }
}
