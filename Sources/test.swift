import Foundation
import FacadeMacros

@Facade
struct User {
    var userID: String = "a"

    @NetworkBacked var email: String?
    @NetworkBacked var avatarURL: String?
}

@Response(for: User.self)
struct UserMetadata: Sendable {
    let account: Account
    let profile: Profile?
}

@Response
struct Account: Sendable {
    @Provides(\User._email)
    let email: String
}

@Response(for: User.self)
struct Profile: Sendable {
    let media: Media
}

@Response
struct Media: Sendable {
    @Provides(\User._avatarURL)
    let avatarURL: String?
}

@Provider
final class UserMetadataClient: Sendable {
    static let shared = UserMetadataClient()

    // simulate network fetch
    func getUserMetadata(userID: String) async throws -> UserMetadata {
        try await Task.sleep(until: .now + .seconds(1))
        return UserMetadata(
            account: Account(email: "test@example.com"),
            profile: Profile(media: Media(avatarURL: nil))
        )
    }

    @IgnoreProvider
    func helper() -> String {
        "not a network provider"
    }
}
