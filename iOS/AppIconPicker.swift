import SwiftUI
import UIKit

/// A choice stays on this device. iOS owns the current icon, including changes made outside this view.
struct AppIconPicker: View {
    static let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
    private static let primary = "J"

    static var currentLetter: String {
        let name = UIApplication.shared.alternateIconName
        return letters.first { "Stud-\($0)" == name } ?? primary
    }

    let isWelcome: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var selection = currentLetter
    @State private var isApplying = false
    @State private var failure: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image("Preview-\(selection)")
                    .resizable()
                    .frame(width: 144, height: 144)
                    .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 5)
                    .accessibilityLabel("App icon preview, \(selection)")
                VStack(spacing: 8) {
                    Text(isWelcome ? "Welcome to Hexjot" : "Choose a letter")
                        .font(.title2.bold())
                    Text(isWelcome ? "Pick a letter for your Home Screen icon. You can change it later in Settings." :
                            "Your Home Screen icon changes only on \(NotesModel.device). J is the default.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.center)

                ViewThatFits(in: .horizontal) {
                    keyboard(columns: 7)
                    keyboard(columns: 6)
                    keyboard(columns: 5)
                }

                Button(action: apply) {
                    Group {
                        if isApplying {
                            ProgressView()
                        } else {
                            Text(isWelcome ? "Continue" : "Use \(selection)")
                                .fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.primary)
                .foregroundStyle(Color(uiColor: .systemBackground))
                .disabled(!isWelcome && selection == Self.currentLetter)
            }
            .frame(maxWidth: 344)
            .padding(.horizontal, 16)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity)
        }
        .disabled(isApplying)
        .interactiveDismissDisabled(isApplying)
        .navigationBarBackButtonHidden(isApplying)
        .navigationTitle(isWelcome ? "" : "App Icon")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isWelcome {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Skip") { dismiss() }.disabled(isApplying)
                }
            }
        }
        .alert("Couldn’t change the app icon", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func keyboard(columns: Int) -> some View {
        let rows = Array(stride(from: 0, to: Self.letters.count, by: columns))
        return VStack(spacing: 4) {
            ForEach(rows, id: \.self) { start in
                HStack(spacing: 4) {
                    ForEach(Self.letters.dropFirst(start).prefix(columns), id: \.self) { letter in
                        let selected = letter == selection
                        Button {
                            selection = letter
                        } label: {
                            Text(letter)
                                .font(.system(.title3, design: .monospaced))
                                .minimumScaleFactor(0.5)
                                .frame(width: 44, height: 44)
                                .foregroundStyle(selected ? Color(uiColor: .systemBackground) : .primary)
                                .background(selected ? Color.primary : Color(uiColor: .secondarySystemBackground),
                                            in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(KeyEquivalent(Character(letter.lowercased())), modifiers: [])
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func apply() {
        guard !isApplying else { return }
        guard selection != Self.currentLetter else { dismiss(); return }
        isApplying = true
        Task {
            defer { isApplying = false }
            do {
                try await UIApplication.shared.setAlternateIconName(selection == Self.primary ? nil : "Stud-\(selection)")
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
