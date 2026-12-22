import SwiftUI

/// The Emoji menu behind a Note's Emoji tile: search by name, browse by category, or remove the Emoji.
struct EmojiPicker: View {
    let selected: String?
    let choose: (String?) -> Void

    @State private var query = ""
    @FocusState private var isSearchFocused: Bool

    private let columns = Array(repeating: GridItem(.fixed(EmojiPickerMetrics.cell), spacing: 2), count: 8)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Search Emoji", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .focused($isSearchFocused)
                if selected != nil {
                    Button("Remove") { choose(nil) }
                }
            }
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 2, pinnedViews: [.sectionHeaders]) {
                    ForEach(sections, id: \.name) { section in
                        Section {
                            ForEach(section.emoji, id: \.self) { emoji in
                                cell(emoji)
                            }
                        } header: {
                            Text(section.name)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 4)
                                .background(.background.opacity(0.001))
                        }
                    }
                }
            }
            if sections.isEmpty {
                Text("No Emoji found")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 8)
            }
        }
        .padding(12)
        .frame(width: EmojiPickerMetrics.cell * 8 + 2 * 7 + 24 + 12, height: 340)
        .onAppear { isSearchFocused = true }
    }

    private func cell(_ emoji: String) -> some View {
        Button { choose(emoji) } label: {
            Text(emoji)
                .font(.system(size: 22))
                .frame(width: EmojiPickerMetrics.cell, height: EmojiPickerMetrics.cell)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(emoji == selected ? Color.accentColor.opacity(0.25) : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(EmojiCatalog.name(of: emoji).capitalized)
        .accessibilityLabel(EmojiCatalog.name(of: emoji))
    }

    private var sections: [EmojiCatalog.Category] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return EmojiCatalog.categories }
        // An Emoji typed or pasted into the search field can be chosen directly.
        if NoteEngine.isSingleEmoji(trimmed) {
            return [EmojiCatalog.Category(name: "Results", emoji: [trimmed])]
        }
        let terms = trimmed.lowercased().split(separator: " ")
        var seen = Set<String>()
        let matches = EmojiCatalog.categories.flatMap(\.emoji).filter { emoji in
            let name = EmojiCatalog.name(of: emoji)
            return terms.allSatisfy { name.contains($0) } && seen.insert(emoji).inserted
        }
        return matches.isEmpty ? [] : [EmojiCatalog.Category(name: "Results", emoji: matches)]
    }
}

private enum EmojiPickerMetrics {
    static let cell: CGFloat = 32
}

enum EmojiCatalog {
    struct Category {
        let name: String
        let emoji: [String]
    }

    /// The Unicode name of each scalar, lowercased, which is what search matches against.
    static func name(of emoji: String) -> String {
        emoji.unicodeScalars.compactMap { scalar in
            scalar.properties.isEmojiPresentation || scalar.properties.isEmoji ? scalar.properties.name : nil
        }
        .joined(separator: " ").lowercased()
    }

    static let categories: [Category] = [
        ("Smileys", "😀😃😄😁😆😅😂🤣🥲☺️😊😇🙂🙃😉😌😍🥰😘😗😙😚😋😛😝😜🤪🤨🧐🤓😎🥸🤩🥳😏😒😞😔😟😕🙁😣😖😫😩🥺😢😭😤😠😡🤯😳🥵🥶😱😨😰😥😓🤗🤔🫡🤭🤫🤥😶😐😑😬🙄😯😦😧😮😲🥱😴🤤😪😵🤐🥴🤢🤮🤧😷🤒🤕🤑🤠😈👿👻💀☠️👽🤖🎃😺"),
        ("People", "👋🤚🖐️✋🖖👌🤌🤏✌️🤞🫰🤟🤘🤙👈👉👆👇☝️👍👎✊👊🤛🤜👏🙌🫶👐🤲🤝🙏✍️💅💪🧠👀👁️👶🧒👦👧🧑👨👩🧓👴👵🧑‍💻🧑‍🎓🧑‍🏫🧑‍🍳🧑‍🔬🧑‍🎨🧑‍🚀🧑‍⚕️🦸🧙🧚🧜🏃🚶🧘🏋️🚴👪"),
        ("Animals & Nature", "🐶🐱🐭🐹🐰🦊🐻🐼🐨🐯🦁🐮🐷🐸🐵🐔🐧🐦🐤🦆🦅🦉🦇🐺🐗🐴🦄🐝🐛🦋🐌🐞🐢🐍🦖🐙🦑🦀🐠🐟🐬🐳🦈🐊🐘🦒🦘🐕🐈🐇🦔🌵🎄🌲🌳🌴🌱🌿☘️🍀🍁🍂🍃🌷🌹🌺🌸🌼🌻🌞🌝🌛🌚🌍🌙⭐️🌟✨⚡️🔥🌈☀️⛅️☁️🌧️⛈️❄️☃️🌊💧"),
        ("Food & Drink", "🍏🍎🍐🍊🍋🍌🍉🍇🍓🫐🍈🍒🍑🥭🍍🥥🥝🍅🍆🥑🥦🥬🥒🌶️🌽🥕🧄🧅🥔🍠🥐🥯🍞🥖🧀🥚🍳🥞🧇🥓🍗🍖🌭🍔🍟🍕🥪🌮🌯🥗🍝🍜🍲🍛🍣🍱🥟🍤🍙🍚🍘🍥🥮🍢🍡🍧🍨🍦🥧🧁🍰🎂🍮🍭🍬🍫🍿🍩🍪🥜🍯🥛☕️🍵🧋🥤🍺🍻🍷🥂🍸🍹🧃🧊"),
        ("Activities", "⚽️🏀🏈⚾️🎾🏐🏉🎱🏓🏸🏒⛳️🏹🎣🥊🥋⛸️🎿🏂🏆🥇🥈🥉🏅🎖️🎗️🎫🎟️🎪🎭🎨🎬🎤🎧🎼🎹🥁🎷🎺🎸🎻🎲♟️🎯🎳🎮🕹️🧩"),
        ("Travel & Places", "🚗🚕🚙🚌🏎️🚓🚑🚒🚲🛵🏍️🚨🚃🚄🚅✈️🛫🛬🚀🛸🚁⛵️🚤🛳️⚓️🗺️🗽🗼🏰🏯🏟️🎡🎢⛲️🏖️🏝️⛰️🏔️🗻🏕️🏠🏡🏢🏬🏥🏦🏨🏫⛪️🕌🛕🌃🌆🌇🌉🎑"),
        ("Objects", "⌚️📱💻⌨️🖥️🖨️🖱️💾💿📷📸🎥📞☎️📺📻🎙️⏰⏳⌛️📡🔋🔌💡🔦🕯️🧯💸💵💳💎⚖️🧰🔧🔨⚒️🛠️⚙️🧲🔫💣🔪🛡️🔮🧿💈🔭🔬🩺💊💉🧬🧪🌡️🧹🧺🧻🚽🛁🔑🗝️🚪🛋️🛏️🧸🎁🎈🎉🎊✉️📩📨📧💌📦🏷️📪📬📮📜📃📄📑📊📈📉📆📅🗓️📇🗃️🗳️🗄️📋📁📂🗂️🗞️📰📓📔📒📕📗📘📙📚📖🔖🔗📎🖇️📐📏📌📍✂️🖊️🖋️✒️🖌️🖍️📝✏️🔍🔎🔒🔓"),
        ("Symbols", "❤️🧡💛💚💙💜🖤🤍🤎💔❣️💕💞💓💗💖💘💝💟☮️✝️☯️🕉️☸️✡️♈️♉️♊️♋️♌️♍️♎️♏️♐️♑️♒️♓️⚛️🆔☢️☣️📴📳✅☑️✔️❌❎➕➖➗✖️♾️‼️⁉️❓❔❕❗️〰️💱💲⚕️♻️⚜️🔱📛🔰⭕️✳️❇️🔆🔅〽️⚠️🚸🔞🚫⛔️📵🚭💯🔟🔢#️⃣*️⃣0️⃣1️⃣2️⃣3️⃣4️⃣5️⃣6️⃣7️⃣8️⃣9️⃣🔠🔡🔤🅰️🆎🅱️🆑🆒🆓ℹ️🆕🆖🅾️🆗🅿️🆘🆙🆚🔴🟠🟡🟢🔵🟣⚫️⚪️🟤🟥🟧🟨🟩🟦🟪⬛️⬜️🟫🔶🔷🔸🔹🔺🔻💠🔘🏁🚩🎌🏴🏳️"),
    ].map { Category(name: $0.0, emoji: $0.1.map(String.init)) }
}
