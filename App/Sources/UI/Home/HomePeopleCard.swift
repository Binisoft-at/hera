import SwiftUI
import HeraCore

/// The people somebody shares with, on Home. Nothing without any: Home doesn't advertise.
struct HomePeopleCard: View {
    @Environment(AppModel.self) private var app

    private static let most = 3

    var body: some View {
        let friends = app.circle.friends
        if !friends.isEmpty || app.circle.needsConsent {
            HomeSection(title: CircleTexts.title, actionTitle: tr("All", "Alle"), action: { app.open(.circle) }) {
                if app.circle.needsConsent { CircleConsentCard(isRow: true) }
                if !friends.isEmpty { FriendList(friends: Array(friends.prefix(Self.most))) }
            }
        }
    }
}
