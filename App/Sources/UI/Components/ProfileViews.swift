import SwiftUI
import HeraCore

/// The person as a small round picture.
struct ProfilePhoto: View {
    let name: String?
    let photo: Data?
    let size: CGFloat

    var body: some View { Circle().fill(Palette.raised).frame(width: size, height: size) }
}

/// Name, picture and body of the person.
struct ProfileView: View {
    var body: some View { EmptyView() }
}
