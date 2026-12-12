import FirebaseCore
import SwiftUI
import XCTest
@testable import Pawly

/// Exercise the initial compact-iPhone layout of each screen independently of its navigation entry point.
@MainActor
final class PawlyScreenLayoutTests: XCTestCase {
    private func render<Screen: View>(_ screen: @autoclosure () -> Screen,
                                      file: StaticString = #filePath, line: UInt = #line) throws
    {
        guard PawlyApp.usesLocalEmulators, FirebaseApp.app()?.options.projectID == "demo-pawly" else {
            throw XCTSkip("Screen fixtures require the local demo project")
        }
        let root = screen().environmentObject(PawlyPetStore()).environmentObject(PawlySession())
            .environmentObject(PawlyPushRouter.shared)
        let host = UIHostingController(rootView: root)
        let fit = host.sizeThatFits(in: CGSize(width: 375, height: 667))
        XCTAssertTrue(fit.width.isFinite && fit.width > 0, file: file, line: line)
        XCTAssertTrue(fit.height.isFinite && fit.height > 0, file: file, line: line)
    }

    private var post: PawlyFeedPost {
        PawlyFeedPost(id: "post", authorId: "author", authorName: "Test", authorPhoto: "", petName: "Uma",
                      text: "Paseo", imageURL: "", videoURL: "", category: "STORY", likeCount: 0,
                      commentCount: 0, likedByMe: false, createdAt: nil)
    }

    func testPawlyTabView() throws { try render(PawlyTabView()) }
    func testPawlyMyPetView() throws { try render(PawlyMyPetView()) }
    func testHomeView() throws { try render(HomeView()) }
    func testPetFormSheet() throws { try render(PetFormSheet()) }
    func testCareView() throws { try render(CareView()) }
    func testPassportEntrySheet() throws { try render(PassportEntrySheet { _ in }) }
    func testCareTaskSheet() throws { try render(CareTaskSheet { _ in }) }
    func testPetSharingSheet() throws { try render(PetSharingSheet()) }
    func testDiaryView() throws { try render(DiaryView()) }
    func testCommunityView() throws { try render(CommunityView()) }
    func testPawlyNotificationsView() throws { try render(PawlyNotificationsView()) }
    func testPeopleSearchSheet() throws { try render(PeopleSearchSheet(store: PawlyCommunityStore())) }
    func testPostComposerSheet() throws { try render(PostComposerSheet { _, _, _, _, _, _ in }) }
    func testCommentsView() throws { try render(CommentsView(store: PawlyCommunityStore(), post: post)) }
    func testMessagesView() throws { try render(MessagesView()) }
    func testNewChatSheet() throws { try render(NewChatSheet { _ in }) }
    func testChatView() throws { try render(ChatView(
        store: PawlyCommunityStore(),
        chat: .init(id: "chat", otherUserID: "other", otherUserName: "Alex", lastMessage: "", updatedAt: nil)
    )) }
    func testAccountView() throws { try render(AccountView()) }
    func testPawlyMoreHubView() throws { try render(PawlyMoreHubView()) }
    func testPawlySettingsView() throws { try render(PawlySettingsView()) }
    func testPawlyProfileEditorView() throws { try render(PawlyProfileEditorView()) }
    func testPawlyAboutView() throws { try render(PawlyAboutView()) }
    func testPawlyExploreView() throws { try render(PawlyExploreView()) }
    func testPawlySavedPlacesView() throws { try render(PawlySavedPlacesView()) }
    func testPawlyLearningHubView() throws { try render(PawlyLearningHubView()) }
    func testPawlyGuideDetailView() throws { try render(PawlyGuideDetailView(
        title: "Guía",
        subtitle: "Resumen",
        icon: "pawprint",
        content: "Texto"
    )) }
    func testPawlyMarketView() throws { try render(PawlyMarketView()) }
    func testPawlyProfessionalDirectoryView() throws { try render(PawlyProfessionalDirectoryView()) }
    func testPawlyLostPetView() throws { try render(PawlyLostPetView()) }
    func testPawlySongSearch() throws { try render(PawlySongSearch { _ in }) }
}
