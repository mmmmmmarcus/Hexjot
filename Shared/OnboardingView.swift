import SwiftUI

struct ReplayOnboardingButton: View {
    @State private var showingTour = false

    var body: some View {
        Button("Replay onboarding") { showingTour = true }
            .font(.footnote)
            .buttonStyle(.borderless)
            .accessibilityIdentifier("settings.replayOnboarding")
            #if os(macOS)
            .sheet(isPresented: $showingTour) {
                OnboardingView()
                    .frame(width: 400, height: 580)
                    .buttonStyle(.plain)
            }
            #else
            .fullScreenCover(isPresented: $showingTour) { OnboardingView() }
            #endif
    }
}

struct OnboardingView: View {
    // Only first launch supplies a callback that changes the sync preference.
    var finish: ((Bool) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    private var replaying: Bool { finish == nil }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0
    private let titles: [LocalizedStringKey] = [
        "Welcome to Hexjot", "Just six notes", "Write in Markdown", "Sync with iCloud"
    ]
    private let details: [LocalizedStringKey] = [
        "Capture an idea, make a list, or add a photo. Swipe between notes to pick up where you left off.",
        "You have six notes. When they’re full, clear one you no longer need and start fresh.",
        "Use familiar Markdown syntax for headings, bold text, and checklists.",
        "Keep your notes in sync across iPhone, iPad, and Mac. You can also turn on sync later in Settings."
    ]

    private var isLastPage: Bool { page == titles.count - 1 }

    private var pageDetail: LocalizedStringKey {
        if replaying && isLastPage {
            return "Notes sync through your private iCloud database to every Mac, iPhone and iPad signed in to the same Apple Account."
        }
        return details[page]
    }

    private func move(by delta: Int) {
        guard titles.indices.contains(page + delta) else { return }
        page += delta
    }

    var body: some View {
        GeometryReader { bounds in
            ScrollView {
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(titles.indices, id: \.self) { index in
                            Button { page = index } label: {
                                Capsule().fill(index == page ? .white : .white.opacity(0.25))
                                    .frame(width: index == page ? 23 : 6, height: 6)
                                    .padding(.horizontal, 6)
                                    .frame(height: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel(titles[index])
                            .accessibilityValue(Text("Step \(index + 1) of 4"))
                            .accessibilityAddTraits(index == page ? .isSelected : [])
                            .accessibilityIdentifier("onboarding.step.\(index)")
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .overlay(alignment: .leading) {
                        if page > 0 {
                            Button { move(by: -1) } label: {
                                Image(systemName: "chevron.left").font(.headline)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .accessibilityLabel("Back")
                        }
                    }
                    Spacer(minLength: 16)
                    illustration
                        .frame(width: 300, height: 230)
                        .accessibilityHidden(true)
                    Spacer(minLength: replaying ? 12 : 32)
                    VStack(spacing: 16) {
                        Text(titles[page]).font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(pageDetail).font(.body).lineSpacing(5)
                            .foregroundStyle(.white.opacity(0.68))
                    }
                    .multilineTextAlignment(.center)
                    .frame(minHeight: replaying ? 116 : 144, alignment: .top)
                    .id(page)
                    Spacer(minLength: replaying ? 12 : 24)
                    Button {
                        if !isLastPage { move(by: 1) }
                        else if let finish { finish(true) }
                        else { dismiss() }
                    } label: {
                        Text(isLastPage ? (replaying ? "Done" : "Enable iCloud Sync") : "Next")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .foregroundStyle(.black)
                            .background(.white, in: Capsule())
                    }
                    .accessibilityIdentifier("onboarding.next")
                    if let finish {
                        Button("Not Now") { finish(false) }
                            .font(.body.weight(.medium))
                            .frame(minHeight: 56)
                            .opacity(isLastPage ? 1 : 0)
                            .accessibilityIdentifier("onboarding.skip")
                            .disabled(!isLastPage)
                            .accessibilityHidden(!isLastPage)
                    } else if !isLastPage {
                        Button("Close") { dismiss() }
                            .frame(minHeight: 44)
                            .keyboardShortcut(.cancelAction)
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 12)
                .frame(maxWidth: 460, minHeight: bounds.size.height)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 24).onEnded { gesture in
                    let drag = gesture.translation
                    guard abs(drag.width) > 50, abs(drag.width) > abs(drag.height) * 1.5 else { return }
                    move(by: drag.width < 0 ? 1 : -1)
                }
            )
        }
        .foregroundStyle(.white)
        .tint(.white)
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .animation(reduceMotion ? nil : .smooth(duration: 0.42), value: page)
    }

    private let colors: [Color] = [.pink, .orange, .yellow, .mint, .cyan, .purple]

    @ViewBuilder private var illustration: some View {
        ZStack {
            if page < 2 {
                ForEach(colors.indices, id: \.self) { i in
                    let fan = page == 0
                    let position = Double(i) - 2.5
                    paper(i)
                        .scaleEffect(fan ? 1 : 0.63)
                        .rotationEffect(.degrees(fan ? position * 13 : 0))
                        .offset(x: fan ? position * 28 : Double(i % 3 - 1) * 83,
                                y: fan ? position * position * 6 - 12 : (i < 3 ? -54 : 54))
                }
            } else if page == 2 {
                VStack(alignment: .leading, spacing: 18) {
                    Text(verbatim: "# Hexjot").font(.title.bold())
                    Text(verbatim: "**Bold**").bold()
                    Text(verbatim: "- [ ] To-do")
                }
                .font(.title3.monospaced())
                .foregroundStyle(.white)
                .padding(30)
                .frame(width: 250, alignment: .leading)
                .background(.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.2)))
                .rotationEffect(.degrees(-5))
            } else {
                Image(systemName: "icloud.fill")
                    .font(.system(size: 154))
                    .foregroundStyle(LinearGradient(colors: [.white, .cyan], startPoint: .top, endPoint: .bottom))
                    .shadow(color: .cyan.opacity(0.25), radius: 38)
                    .overlay {
                        HStack(spacing: 6) {
                            ForEach(colors.indices, id: \.self) { i in
                                Circle().fill(colors[i]).frame(width: 10, height: 10)
                            }
                        }.offset(y: 16)
                    }
            }
        }
    }

    private func paper(_ index: Int) -> some View {
        let color = colors[index]
        return RoundedRectangle(cornerRadius: 17, style: .continuous)
            .fill(color.gradient)
            .overlay {
                RoundedRectangle(cornerRadius: 17).strokeBorder(.white.opacity(0.42))
            }
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 10) {
                    Circle().frame(width: 16, height: 16).padding(.bottom, 6)
                    ForEach(0..<4) { line in
                        Capsule().frame(width: line == 3 ? 39 : 71, height: 5)
                    }
                }
                .foregroundStyle(.black.opacity(0.36))
                .padding(17)
            }
            .frame(width: 106, height: 146)
            .shadow(color: .black.opacity(0.4), radius: 9, x: -3, y: 6)
    }
}
