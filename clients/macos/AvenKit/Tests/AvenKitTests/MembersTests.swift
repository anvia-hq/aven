import Foundation
import Testing
@testable import AvenKit

struct MembersTests {
    @Test func decodesFullOrganizationWithActiveAndPendingMembers() throws {
        let json = """
        {
          "id": "org-1",
          "name": "Acme",
          "members": [
            {
              "id": "m-1",
              "role": "owner",
              "user": {
                "name": "Randy Pamungkas",
                "email": "randy@example.com",
                "image": "https://example.com/avatar.png"
              }
            }
          ],
          "invitations": [
            {
              "id": "inv-1",
              "email": "teammate@example.com",
              "role": "admin",
              "status": "pending"
            },
            {
              "id": "inv-2",
              "email": "old@example.com",
              "role": "member",
              "status": "canceled"
            }
          ]
        }
        """
        let org = try JSONDecoder().decode(FullOrganization.self, from: Data(json.utf8))
        #expect(org.id == "org-1")
        #expect(org.members.count == 2)
        #expect(org.members[0].status == .active)
        #expect(org.members[0].role == "owner")
        #expect(org.members[0].image == "https://example.com/avatar.png")
        #expect(org.members[1].id == "inv-1")
        #expect(org.members[1].status == .pending)
        #expect(org.members[1].name == "teammate@example.com")
    }

    @Test func decodesFullOrganizationWithMissingOptionalArrays() throws {
        let json = """
        {
          "id": "org-empty"
        }
        """
        let org = try JSONDecoder().decode(FullOrganization.self, from: Data(json.utf8))
        #expect(org.id == "org-empty")
        #expect(org.name == "Workspace")
        #expect(org.members.isEmpty)
    }

    @Test func formatsRoleLabelsInitialsAndInviteLinks() throws {
        #expect(MembersFormatting.roleLabel("owner") == "Owner")
        #expect(MembersFormatting.roleLabel("admin") == "Admin")
        #expect(MembersFormatting.roleLabel("member") == "Member")
        #expect(MembersFormatting.roleLabel("custom") == "custom")

        #expect(MembersFormatting.initials(for: "Randy Pamungkas") == "RP")
        #expect(MembersFormatting.initials(for: "alice@example.com") == "A")

        let remoteAPI = try #require(URL(string: "https://aven.example.com/api"))
        #expect(
            MembersFormatting.inviteLink(baseURL: remoteAPI, invitationId: "inv-123")
                == "https://aven.example.com/accept-invitation/inv-123"
        )
        let localServer = try #require(URL(string: "http://localhost:8000"))
        #expect(
            MembersFormatting.inviteLink(baseURL: localServer, invitationId: "inv-123")
                == "http://localhost:8000/accept-invitation/inv-123"
        )
    }
}
