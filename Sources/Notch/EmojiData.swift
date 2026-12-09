// EmojiData.swift: 노치 이모지 패널에 보일 이모지 목록(분류별), 한국어 이름, 최근 사용 목록.
//
// macOS에는 이모지 분류 목록을 꺼내 쓸 공개 방법이 없어(시스템 이모지 창 내부 데이터), 분류와 순서는
// Apple 이모지 창의 분류(스마일리 및 사람, 동물 및 자연, …)를 따라 여기 직접 적었다.
// 이름은 macOS의 CoreEmoji에 들어 있는 앱 언어의 이름표(<언어>.lproj/AppleName.strings)를 읽는다.
// 이름표에 없는 이모지(이 Mac이 그리지 못할 수 있는 것)는 목록에서 뺀다.

import Foundation

struct EmojiCategory: Identifiable {
    let id: String
    let title: String
    /// 분류 탭에 보일 SF Symbol
    let symbol: String
    var emojis: [String]
}

enum EmojiData {
    /// 이모지 → 한국어 이름(시스템 이름표)
    static let names: [String: String] = {
        // 앱 언어의 이름표(없으면 영어)
        let dir = "/System/Library/PrivateFrameworks/CoreEmoji.framework/Resources/"
        let path = dir + AppLanguage.emojiFolder + ".lproj/AppleName.strings"
        return (NSDictionary(contentsOfFile: path) as? [String: String])
            ?? (NSDictionary(contentsOfFile: dir + "en.lproj/AppleName.strings") as? [String: String]) ?? [:]
    }()

    /// 이름표의 키는 변형 선택자(U+FE0F)가 붙기도 하고 안 붙기도 해서 둘 다 찾아본다
    static func name(_ e: String) -> String? {
        if let n = names[e] { return n }
        let bare = e.replacingOccurrences(of: "\u{FE0F}", with: "")
        if let n = names[bare] { return n }
        if let n = names[e + "\u{FE0F}"] { return n }
        return nil
    }

    /// 패널을 열 때 처음 보이는 탭(설정 "emoji.firstTab"): "recents"(최근 사용) 또는 분류 ID. 기본은 첫 분류(스마일리 및 사람).
    static var firstTab: String {
        let id = UserDefaults.standard.string(forKey: SettingKey.emojiFirstTab.rawValue) ?? ""
        if id == "recents" || categories.contains(where: { $0.id == id }) { return id }
        return categories.first?.id ?? "people"
    }

    /// 분류별 목록(최근 사용 제외). 처음 쓸 때 한 번 만든다.
    static let categories: [EmojiCategory] = {
        let raw: [(String, String, String, String)] = [
            ("people", String(localized: "스마일리 및 사람"), "face.smiling", people),
            ("nature", String(localized: "동물 및 자연"), "pawprint", nature),
            ("food", String(localized: "음식 및 음료"), "fork.knife", food),
            ("activity", String(localized: "활동"), "basketball", activity),
            ("travel", String(localized: "여행 및 장소"), "car", travel),
            ("objects", String(localized: "사물"), "lightbulb", objects),
            ("symbols", String(localized: "기호"), "heart", symbols),
        ]
        var out = raw.map { id, title, symbol, list -> EmojiCategory in
            var seen = Set<String>()
            let emojis = list.split(separator: " ").map(String.init).filter { e in
                guard !e.isEmpty, name(e) != nil, !seen.contains(e) else { return false }
                seen.insert(e)
                return true
            }
            return EmojiCategory(id: id, title: title, symbol: symbol, emojis: emojis)
        }
        out.append(EmojiCategory(id: "flags", title: String(localized: "깃발"), symbol: "flag", emojis: flags()))
        let total = out.reduce(0) { $0 + $1.emojis.count }
        log("이모지: 이름표 \(names.count)개, 패널 목록 \(total)개(" + out.map { "\($0.title) \($0.emojis.count)" }.joined(separator: ", ") + ")")
        return out
    }()

    /// 깃발: 특별 깃발 몇 개 + 나라 깃발(지역 표시 문자 두 개 조합 중 이름표에 있는 것, 한국어 이름순)
    private static func flags() -> [String] {
        let special = "🏳️ 🏴 🏴‍☠️ 🏁 🚩 🏳️‍🌈 🏳️‍⚧️ 🇺🇳".split(separator: " ").map(String.init).filter { name($0) != nil }
        var countries: [(String, String)] = []
        for a in 0..<26 {
            for b in 0..<26 {
                let s = String(String.UnicodeScalarView([Unicode.Scalar(0x1F1E6 + a)!, Unicode.Scalar(0x1F1E6 + b)!]))
                if s == "🇺🇳" { continue }
                if let n = name(s) { countries.append((s, n)) }
            }
        }
        countries.sort { $0.1.compare($1.1, locale: AppLanguage.locale) == .orderedAscending }
        return special + countries.map(\.0)
    }

    // MARK: 검색

    /// 검색용 색인: (이모지, 한국어 이름, 영어 이름 낱말들). 한국어 이름은 띄어쓰기를 빼고 비교하고,
    /// 영어는 낱말 앞부분만 비교한다(그냥 포함으로 보면 "cat"이 indicator 같은 낱말 속에도 걸렸다).
    private static let index: [(emoji: String, ko: String, en: [String])] = {
        var seen = Set<String>()
        var out: [(String, String, [String])] = []
        for c in categories {
            for e in c.emojis where !seen.contains(e) {
                seen.insert(e)
                let ko = (name(e) ?? "").replacingOccurrences(of: " ", with: "")
                let en = (e.unicodeScalars.first?.properties.name?.lowercased() ?? "").split(separator: " ").map(String.init)
                out.append((e, ko, en))
            }
        }
        return out
    }()

    /// 이름에 검색어가 들어 있는 이모지(한국어 이름 또는 영어 이름). 이름이 검색어로 시작하는 것을 앞에 둔다.
    static func search(_ query: String) -> [String] {
        let q = query.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: " ", with: "").lowercased()
        guard !q.isEmpty else { return [] }
        var front: [String] = [], rest: [String] = []
        for item in index {
            if item.ko.hasPrefix(q) || item.en.first?.hasPrefix(q) == true {
                front.append(item.emoji)
            } else if item.ko.contains(q) || item.en.contains(where: { $0.hasPrefix(q) }) {
                rest.append(item.emoji)
            }
        }
        return front + rest
    }

    // MARK: 최근 사용

    private static let recentsKey = "emojiRecents"
    static let recentsLimit = 36

    static var recents: [String] {
        UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
    }

    static func addRecent(_ e: String) {
        var r = recents.filter { $0 != e }
        r.insert(e, at: 0)
        UserDefaults.standard.set(Array(r.prefix(recentsLimit)), forKey: recentsKey)
    }

    // MARK: 목록(공백으로 구분)

    private static let people = """
    😀 😃 😄 😁 😆 😅 🤣 😂 🙂 🙃 🫠 😉 😊 😇 🥰 😍 🤩 😘 😗 ☺️ 😚 😙 🥲 😋 😛 😜 🤪 😝 🤑 🤗 🤭 🫢 🫣 🤫 🤔 🫡 \
    🤐 🤨 😐 😑 😶 🫥 😶‍🌫️ 😏 😒 🙄 😬 😮‍💨 🤥 🫨 🙂‍↔️ 🙂‍↕️ 😌 😔 😪 🤤 😴 😷 🤒 🤕 🤢 🤮 🤧 🥵 🥶 🥴 😵 😵‍💫 \
    🤯 🤠 🥳 🥸 😎 🤓 🧐 😕 🫤 😟 🙁 ☹️ 😮 😯 😲 😳 🥺 🥹 😦 😧 😨 😰 😥 😢 😭 😱 😖 😣 😞 😓 😩 😫 🥱 😤 \
    😡 😠 🤬 😈 👿 💀 ☠️ 💩 🤡 👹 👺 👻 👽 👾 🤖 😺 😸 😹 😻 😼 😽 🙀 😿 😾 🙈 🙉 🙊 💋 \
    👋 🤚 🖐️ ✋ 🖖 🫱 🫲 🫳 🫴 🫷 🫸 👌 🤌 🤏 ✌️ 🤞 🫰 🤟 🤘 🤙 👈 👉 👆 🖕 👇 ☝️ 🫵 👍 👎 ✊ 👊 🤛 🤜 👏 🙌 🫶 \
    👐 🤲 🤝 🙏 ✍️ 💅 🤳 💪 🦾 🦿 🦵 🦶 👂 🦻 👃 🧠 🫀 🫁 🦷 🦴 👀 👁️ 👅 👄 🫦 \
    👶 🧒 👦 👧 🧑 👱 👨 🧔 👩 🧓 👴 👵 🙍 🙎 🙅 🙆 💁 🙋 🧏 🙇 🤦 🤷 👮 🕵️ 💂 🥷 👷 🫅 🤴 👸 👳 👲 🧕 🤵 👰 \
    🤰 🫃 🫄 🤱 👼 🎅 🤶 🦸 🦹 🧙 🧚 🧛 🧜 🧝 🧞 🧟 🧌 💆 💇 🚶 🧍 🧎 🏃 💃 🕺 🕴️ 👯 🧖 👭 👫 👬 💏 💑 👪 \
    🗣️ 👤 👥 🫂 👣 \
    🧳 🌂 🧵 🪡 🪢 🧶 👓 🕶️ 🥽 🥼 🦺 👔 👕 👖 🧣 🧤 🧥 🧦 👗 👘 🥻 🩱 🩲 🩳 👙 👚 🪭 👛 👜 👝 🎒 🩴 👞 👟 \
    🥾 🥿 👠 👡 🩰 👢 🪮 👑 👒 🎩 🎓 🧢 🪖 ⛑️ 💄 💍 💼
    """

    private static let nature = """
    🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐻‍❄️ 🐨 🐯 🦁 🐮 🐷 🐽 🐸 🐵 🐒 🐔 🐧 🐦 🐦‍⬛ 🐤 🐣 🐥 🪿 🦆 🦅 🦉 🦇 🐺 🐗 🐴 🦄 🫎 \
    🐝 🪱 🐛 🦋 🐌 🐞 🐜 🪰 🪲 🪳 🦟 🦗 🕷️ 🕸️ 🦂 🐢 🐍 🦎 🦖 🦕 🐙 🦑 🪼 🦐 🦞 🦀 🐡 🐠 🐟 🐬 🐳 🐋 🦈 🦭 🐊 \
    🐅 🐆 🦓 🦍 🦧 🦣 🐘 🦛 🦏 🐪 🐫 🦒 🦘 🦬 🐃 🐂 🐄 🫏 🐎 🐖 🐏 🐑 🦙 🐐 🦌 🐕 🐩 🦮 🐕‍🦺 🐈 🐈‍⬛ 🪶 🪽 \
    🐓 🦃 🦤 🦚 🦜 🦢 🦩 🕊️ 🐇 🦝 🦨 🦡 🦫 🦦 🦥 🐁 🐀 🐿️ 🦔 🐾 🐉 🐲 🐦‍🔥 \
    🌵 🎄 🌲 🌳 🌴 🪵 🌱 🌿 ☘️ 🍀 🎍 🪴 🎋 🍃 🍂 🍁 🪺 🪹 🍄 🍄‍🟫 🐚 🪸 🪨 🌾 💐 🌷 🌹 🥀 🪻 🪷 🌺 🌸 🌼 🌻 \
    🌞 🌝 🌛 🌜 🌚 🌕 🌖 🌗 🌘 🌑 🌒 🌓 🌔 🌙 🌎 🌍 🌏 🪐 💫 ⭐ 🌟 ✨ ⚡ ☄️ 💥 🔥 🌪️ 🌈 ☀️ 🌤️ ⛅ 🌥️ ☁️ \
    🌦️ 🌧️ ⛈️ 🌩️ 🌨️ ❄️ ☃️ ⛄ 🌬️ 💨 💧 💦 🫧 ☔ ☂️ 🌊 🌫️
    """

    private static let food = """
    🍏 🍎 🍐 🍊 🍋 🍋‍🟩 🍌 🍉 🍇 🍓 🫐 🍈 🍒 🍑 🥭 🍍 🥥 🥝 🍅 🍆 🥑 🥦 🫛 🥬 🥒 🌶️ 🫑 🌽 🥕 🫒 🧄 🧅 🥔 🍠 🫚 \
    🥐 🥯 🍞 🥖 🥨 🧀 🥚 🍳 🧈 🥞 🧇 🥓 🥩 🍗 🍖 🌭 🍔 🍟 🍕 🫓 🥪 🥙 🧆 🌮 🌯 🫔 🥗 🥘 🫕 🥫 🫙 \
    🍝 🍜 🍲 🍛 🍣 🍱 🥟 🦪 🍤 🍙 🍚 🍘 🍥 🥠 🥮 🍢 🍡 🍧 🍨 🍦 🥧 🧁 🍰 🎂 🍮 🍭 🍬 🍫 🍿 🍩 🍪 🌰 🥜 🫘 🍯 \
    🥛 🫗 🍼 🫖 ☕ 🍵 🧃 🥤 🧋 🍶 🍺 🍻 🥂 🍷 🥃 🍸 🍹 🧉 🍾 🧊 🥄 🍴 🍽️ 🥣 🥡 🥢 🧂
    """

    private static let activity = """
    ⚽ 🏀 🏈 ⚾ 🥎 🎾 🏐 🏉 🥏 🎱 🪀 🏓 🏸 🏒 🏑 🥍 🏏 🪃 🥅 ⛳ 🪁 🛝 🏹 🎣 🤿 🥊 🥋 🎽 🛹 🛼 🛷 ⛸️ 🥌 🎿 \
    ⛷️ 🏂 🪂 🏋️ 🤼 🤸 ⛹️ 🤺 🤾 🏌️ 🏇 🧘 🏄 🏊 🤽 🚣 🧗 🚵 🚴 🏆 🥇 🥈 🥉 🏅 🎖️ 🏵️ 🎗️ 🎫 🎟️ 🎪 🤹 🎭 \
    🎨 🎬 🎤 🎧 🎼 🎹 🪇 🥁 🪘 🎷 🎺 🪗 🎸 🪕 🎻 🪈 🎲 ♟️ 🎯 🎳 🎮 🎰 🧩
    """

    private static let travel = """
    🚗 🚕 🚙 🚌 🚎 🏎️ 🚓 🚑 🚒 🚐 🛻 🚚 🚛 🚜 🦯 🦽 🦼 🩼 🛴 🚲 🛵 🏍️ 🛺 🛞 🚨 🚔 🚍 🚘 🚖 🚡 🚠 🚟 🚃 🚋 \
    🚞 🚝 🚄 🚅 🚈 🚂 🚆 🚇 🚊 🚉 ✈️ 🛫 🛬 🛩️ 💺 🛰️ 🚀 🛸 🚁 🛶 ⛵ 🚤 🛥️ 🛳️ ⛴️ 🚢 🛟 ⚓ 🪝 ⛽ 🚧 🚦 🚥 \
    🚏 🗺️ 🗿 🗽 🗼 🏰 🏯 🏟️ 🎡 🎢 🎠 ⛲ ⛱️ 🏖️ 🏝️ 🏜️ 🌋 ⛰️ 🏔️ 🗻 🏕️ ⛺ 🛖 🏠 🏡 🏘️ 🏚️ 🏗️ 🏭 🏢 🏬 🏣 \
    🏤 🏥 🏦 🏨 🏪 🏫 🏩 💒 🏛️ ⛪ 🕌 🕍 🛕 🕋 ⛩️ 🛤️ 🛣️ 🗾 🎑 🏞️ 🌅 🌄 🌠 🎇 🎆 🌇 🌆 🏙️ 🌃 🌌 🌉 🌁
    """

    private static let objects = """
    ⌚ 📱 📲 💻 ⌨️ 🖥️ 🖨️ 🖱️ 🖲️ 🕹️ 🗜️ 💽 💾 💿 📀 📼 📷 📸 📹 🎥 📽️ 🎞️ 📞 ☎️ 📟 📠 📺 📻 🎙️ 🎚️ 🎛️ \
    🧭 ⏱️ ⏲️ ⏰ 🕰️ ⌛ ⏳ 📡 🔋 🪫 🔌 💡 🔦 🕯️ 🪔 🧯 🛢️ 💸 💵 💴 💶 💷 🪙 💰 💳 🪪 💎 ⚖️ 🪜 🧰 🪛 🔧 🔨 \
    ⚒️ 🛠️ ⛏️ 🪚 🔩 ⚙️ 🪤 🧱 ⛓️ ⛓️‍💥 🧲 🔫 💣 🧨 🪓 🔪 🗡️ ⚔️ 🛡️ 🚬 ⚰️ 🪦 ⚱️ 🏺 🔮 📿 🧿 🪬 💈 ⚗️ 🔭 🔬 \
    🕳️ 🩹 🩺 🩻 🩸 💊 💉 🧬 🦠 🧫 🧪 🌡️ 🧹 🪠 🧺 🧻 🚽 🚰 🚿 🛁 🛀 🧼 🪥 🪒 🧽 🪣 🧴 🛎️ 🔑 🗝️ 🚪 🪑 🛋️ \
    🛏️ 🛌 🧸 🪆 🖼️ 🪞 🪟 🛍️ 🛒 🎁 🎈 🎏 🎀 🪄 🪅 🎊 🎉 🎎 🏮 🎐 🪩 🧧 ✉️ 📩 📨 📧 💌 📥 📤 📦 🏷️ 🪧 \
    📪 📫 📬 📭 📮 📯 📜 📃 📄 📑 🧾 📊 📈 📉 🗒️ 🗓️ 📆 📅 🗑️ 📇 🗃️ 🗳️ 🗄️ 📋 📁 📂 🗂️ 🗞️ 📰 📓 📔 \
    📒 📕 📗 📘 📙 📚 📖 🔖 🧷 🔗 📎 🖇️ 📐 📏 🧮 📌 📍 ✂️ 🖊️ 🖋️ ✒️ 🖌️ 🖍️ 📝 ✏️ 🔍 🔎 🔏 🔐 🔒 🔓
    """

    private static let symbols = """
    ❤️ 🩷 🧡 💛 💚 💙 🩵 💜 🖤 🩶 🤍 🤎 💔 ❤️‍🔥 ❤️‍🩹 ❣️ 💕 💞 💓 💗 💖 💘 💝 💟 ☮️ ✝️ ☪️ 🪯 🕉️ ☸️ \
    ✡️ 🔯 🕎 ☯️ ☦️ 🛐 ⛎ ♈ ♉ ♊ ♋ ♌ ♍ ♎ ♏ ♐ ♑ ♒ ♓ 🆔 ⚛️ 🉑 ☢️ ☣️ 📴 📳 🈶 🈚 🈸 🈺 🈷️ ✴️ 🆚 💮 🉐 \
    ㊙️ ㊗️ 🈴 🈵 🈹 🈲 🅰️ 🅱️ 🆎 🆑 🅾️ 🆘 ❌ ⭕ 🛑 ⛔ 📛 🚫 💯 💢 ♨️ 🚷 🚯 🚳 🚱 🔞 📵 🚭 ❗ ❕ ❓ ❔ ‼️ ⁉️ \
    🔅 🔆 〽️ ⚠️ 🚸 🔱 ⚜️ 🔰 ♻️ ✅ 🈯 💹 ❇️ ✳️ ❎ 🌐 💠 Ⓜ️ 🌀 💤 🏧 🚾 ♿ 🅿️ 🛗 🈳 🈂️ 🛂 🛃 🛄 🛅 🛜 🚹 🚺 \
    🚼 ⚧️ 🚻 🚮 🎦 📶 🈁 🔣 ℹ️ 🔤 🔡 🔠 🆖 🆗 🆙 🆒 🆕 🆓 0️⃣ 1️⃣ 2️⃣ 3️⃣ 4️⃣ 5️⃣ 6️⃣ 7️⃣ 8️⃣ 9️⃣ 🔟 🔢 #️⃣ *️⃣ \
    ⏏️ ▶️ ⏸️ ⏯️ ⏹️ ⏺️ ⏭️ ⏮️ ⏩ ⏪ ⏫ ⏬ ◀️ 🔼 🔽 ➡️ ⬅️ ⬆️ ⬇️ ↗️ ↘️ ↙️ ↖️ ↕️ ↔️ ↪️ ↩️ ⤴️ ⤵️ 🔀 🔁 🔂 🔄 🔃 \
    🎵 🎶 ➕ ➖ ➗ ✖️ 🟰 ♾️ 💲 💱 ™️ ©️ ®️ 〰️ ➰ ➿ 🔚 🔙 🔛 🔝 🔜 ✔️ ☑️ 🔘 🔴 🟠 🟡 🟢 🔵 🟣 ⚫ ⚪ 🟤 🔺 🔻 \
    🔸 🔹 🔶 🔷 🔳 🔲 ▪️ ▫️ ◾ ◽ ◼️ ◻️ 🟥 🟧 🟨 🟩 🟦 🟪 ⬛ ⬜ 🟫 🔈 🔇 🔉 🔊 🔔 🔕 📣 📢 💬 💭 🗯️ 🗨️ ♠️ ♣️ ♥️ \
    ♦️ 🃏 🎴 🀄 🕐 🕑 🕒 🕓 🕔 🕕 🕖 🕗 🕘 🕙 🕚 🕛 🕜 🕝 🕞 🕟 🕠 🕡 🕢 🕣 🕤 🕥 🕦 🕧
    """
}
