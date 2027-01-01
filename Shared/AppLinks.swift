import SwiftUI

enum AppLinks {
    static let privacyPolicy = URL(string: "https://mmmmmmarcus.github.io/Hexjot/privacy.html")!
}

struct PrivacyPolicyLink: View {
    var body: some View {
        Link("Privacy Policy", destination: AppLinks.privacyPolicy)
            .font(.footnote)
            .accessibilityIdentifier("settings.privacyPolicy")
    }
}
