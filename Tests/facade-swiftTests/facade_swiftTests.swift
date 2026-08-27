import Testing
@testable import facade_swift

@Test func test_basics() async throws {
    var user = User()

    let firstValue = try await user.avatarURL
    #expect(firstValue == nil)
    #expect(user._avatarURL == nil)

    let secondValue = user._email
    #expect(secondValue == "test@example.com")
    #expect(user._loadedFields.contains(User._emailID))
    #expect(!user._loadedFields.contains(User._avatarURLID))

    // A nil response leaves avatarURL unloaded and retryable
    let thirdValue = try await user.avatarURL
    #expect(thirdValue == nil)
}
