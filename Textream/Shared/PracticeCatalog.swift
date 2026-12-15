import Foundation

enum PracticeCatalog {
    static let groups: [PracticeSoundGroup] = [
        .init(
            id: "ich-laut",
            title: "Ich-Laut «ch»",
            explanation: "Im Ich-Laut liegt die Zunge vorn und der Luftstrom bleibt weich.",
            focusGraphemes: ["ch"],
            examples: ["ich", "Licht", "Küche", "Bücher"],
            sentences: ["Ich möchte das Licht noch ein wenig heller machen."],
            pairs: [.init(first: "Kirche", second: "Kirsche")]
        ),
        .init(
            id: "ach-laut",
            title: "Ach-Laut «ch»",
            explanation: "Im Ach-Laut entsteht der Reibelaut weiter hinten im Mund.",
            focusGraphemes: ["ch"],
            examples: ["Bach", "Buch", "Nacht", "lachen"],
            sentences: ["Nach dem Gespräch machen wir einen kurzen Spaziergang."],
            pairs: [.init(first: "Bach", second: "Dach")]
        ),
        .init(
            id: "sch",
            title: "«sch»",
            explanation: "Runde die Lippen leicht und halte den Zischlaut gleichmässig.",
            focusGraphemes: ["sch"],
            examples: ["Schule", "Fisch", "Tasche", "Tischtennis"],
            sentences: ["Tischtennis enthält «sch»; «tsch» hörst du in «Tschüss» und «Deutsch»."],
            pairs: [.init(first: "waschen", second: "wachen")]
        ),
        .init(
            id: "tsch",
            title: "«tsch» in «Deutsch»",
            explanation: "«Tsch» beginnt mit einem kurzen Verschluss und löst sich in «sch» auf.",
            focusGraphemes: ["tsch"],
            examples: ["Deutsch", "Tschüss", "Quatsch", "klatschen"],
            sentences: ["Tischtennis ist ein Beispiel für «sch»; «tsch» hörst du in «Deutsch»."],
            pairs: []
        ),
        .init(
            id: "chs",
            title: "«chs»",
            explanation: "Sprich «chs» in diesen Wörtern wie /ks/, zum Beispiel in «Fuchs».",
            focusGraphemes: ["chs"],
            examples: ["Fuchs", "sechs", "wachsen", "wechseln"],
            sentences: ["Sechs junge Füchse wachsen in der Nähe des Waldes auf."],
            pairs: []
        ),
        .init(
            id: "sibilants",
            title: "S- und Zischlaute",
            explanation: "Achte auf den Unterschied zwischen «s», «ss», «ß» und «sch».",
            focusGraphemes: ["ss", "ß", "s", "sch"],
            examples: ["Sonne", "Wasser", "Straße", "Reise"],
            sentences: ["Sie weiss, dass Wasser leise über die Steine fliesst."],
            pairs: [.init(first: "reisen", second: "reissen"), .init(first: "Busch", second: "Bus")]
        ),
        .init(
            id: "st-sp",
            title: "«st» und «sp» am Wortanfang",
            explanation: "Am Wortanfang klingen «st» und «sp» oft wie «scht» und «schp».",
            focusGraphemes: ["st", "sp"],
            examples: ["Straße", "spielen", "Stein", "Sport"],
            sentences: ["Später sprechen wir über Sport und starke Ideen."],
            pairs: [.init(first: "Stiel", second: "Spiel"), .init(first: "stehen", second: "stehlen")]
        ),
        .init(
            id: "z-tz",
            title: "«z» und «tz»",
            explanation: "Sprich «z» und «tz» als /ts/.",
            focusGraphemes: ["tz", "z"],
            examples: ["Zeit", "Katze", "Platz", "sitzen"],
            sentences: ["Die Katze setzt sich plötzlich neben das Fenster."],
            pairs: [.init(first: "heizen", second: "heissen"), .init(first: "Katze", second: "Kasse")]
        ),
        .init(
            id: "umlauts",
            title: "Umlaute «ä», «ö», «ü»",
            explanation: "Forme die Lippen für «ö» und «ü» rund. «Ä» klingt hell und offen.",
            focusGraphemes: ["ä", "ö", "ü"],
            examples: ["schön", "schon", "schwül", "schwul"],
            sentences: ["Früh am Morgen sehen die Hügel besonders schön aus."],
            pairs: [.init(first: "schön", second: "schon"), .init(first: "schwül", second: "schwul")]
        ),
        .init(
            id: "vowel-length",
            title: "Lange und kurze Vokale",
            explanation: "Halte lange Vokale ruhig. Sprich kurze Vokale knapp und klar.",
            focusGraphemes: ["ie", "ee", "eh", "oo", "i", "o"],
            examples: ["bieten", "bitten", "Ofen", "offen"],
            sentences: ["Wir sehen das Meer und geniessen die ruhige Reise."],
            pairs: [.init(first: "bieten", second: "bitten"), .init(first: "Ofen", second: "offen")]
        ),
        .init(
            id: "voicing",
            title: "«b/p», «d/t», «g/k»",
            explanation: "Sprich den Wortanfang präzise und lass das Wortende deutlich ausklingen.",
            focusGraphemes: ["b", "p", "d", "t", "g", "k"],
            examples: ["Bahn", "Panne", "Dach", "Tag", "Garten", "Karten"],
            sentences: ["Bitte denke daran, die Karten gut einzupacken."],
            pairs: [.init(first: "Bein", second: "Pein"), .init(first: "danken", second: "tanken"), .init(first: "Garten", second: "Karten")]
        ),
        .init(
            id: "clusters",
            title: "Konsonantenverbindungen",
            explanation: "Teile lange Verbindungen zunächst in kleine, klare Abschnitte.",
            focusGraphemes: ["pf", "str", "bst", "ng"],
            examples: ["Pflanze", "Strumpf", "Herbst", "selbstverständlich"],
            sentences: ["Im Herbst pflanzen wir Sträucher und kräftige Blumen."],
            pairs: [.init(first: "Strumpf", second: "Trumpf")]
        ),
        .init(
            id: "tongue-twisters",
            title: "Zungenbrecher",
            explanation: "Beginne langsam. Steigere das Tempo erst, wenn jedes Wort verständlich bleibt.",
            focusGraphemes: ["f", "sch", "s"],
            examples: ["Fischers Fritze fischt frische Fische.", "Zwischen zwei Zwetschgenzweigen sitzen zwei zwitschernde Schwalben."],
            sentences: ["Fischers Fritze fischt frische Fische; frische Fische fischt Fischers Fritze."],
            pairs: []
        ),
        .init(
            id: "numbers",
            title: "Zahlen",
            explanation: "Sprich Zahlwörter deutlich und lass zwischen Zahlengruppen eine kurze Pause.",
            focusGraphemes: ["13", "30", "333", "1.234,56", "ch", "z", "ss"],
            examples: ["13", "30", "333", "1.234,56"],
            sentences: ["Drei, dreizehn, dreissig, dreiunddreissig und dreihundertdreissig."],
            pairs: []
        ),
        .init(
            id: "presentation",
            title: "Präsentieren",
            explanation: "Setze kleine Pausen an Satzzeichen und betone pro Satz nur eine Hauptidee.",
            focusGraphemes: ["sch", "st", "sp", "ierung"],
            examples: ["Wirtschaftswachstum", "Digitalisierung"],
            sentences: ["Guten Morgen. Heute stelle ich Ihnen unsere Idee vor. Danach sprechen wir gemeinsam über die nächsten Schritte."],
            pairs: []
        )
    ]

    private static func spokenExample(_ text: String) -> String {
        switch text {
        case "13": "dreizehn"
        case "30": "dreissig"
        case "333": "dreihundertdreiunddreissig"
        case "1.234,56": "eintausendzweihundertvierunddreissig Komma fünf sechs"
        default: text
        }
    }

    static func group(id: String) -> PracticeSoundGroup? {
        groups.first { $0.id == id }
    }

    static func prompts(
        for mode: PracticeMode,
        script: String = "",
        weakSoundIDs: [String] = [],
        weakWords: [String] = []
    ) -> [PracticePrompt] {
        if mode == .personalScript {
            return scriptPrompts(script)
        }
        if mode == .soundChoice {
            return soundChoicePrompts
        }

        let selectedGroups: [PracticeSoundGroup]
        if mode == .weakReview {
            if !weakWords.isEmpty {
                let wordPrompts = weakWords.prefix(8).enumerated().map { index, word in
                    let group = groups.first { $0.examples.contains(word) } ?? groups.first { item in
                        item.focusGraphemes.contains { word.range(of: $0, options: [.caseInsensitive]) != nil }
                    } ?? groups[0]
                    return prompt(
                        mode: mode,
                        group: group,
                        index: index,
                        text: word,
                        audioText: word,
                        expected: word
                    )
                }
                return wordPrompts
            }
            let chosen = weakSoundIDs.compactMap { group(id: $0) }
            selectedGroups = chosen.isEmpty ? Array(groups.prefix(5)) : chosen
        } else {
            selectedGroups = groups
        }

        var prompts: [PracticePrompt] = []
        for group in selectedGroups {
            switch mode {
            case .listenRepeat, .readAloud:
                for (index, example) in group.examples.enumerated() {
                    prompts.append(prompt(
                        mode: mode,
                        group: group,
                        index: index,
                        text: example,
                        audioText: spokenExample(example),
                        expected: example
                    ))
                }
            case .sentences, .speedChallenge, .weakReview:
                let sentence = group.sentences.first ?? group.examples.first ?? ""
                prompts.append(prompt(
                    mode: mode,
                    group: group,
                    index: 0,
                    text: sentence,
                    audioText: sentence,
                    expected: sentence
                ))
            case .soundChoice:
                break
            case .minimalPairs:
                for (pairIndex, pair) in group.pairs.enumerated() {
                    let answer = Bool.random() ? pair.first : pair.second
                    prompts.append(prompt(
                        mode: mode,
                        group: group,
                        index: pairIndex,
                        text: "Welches Wort hörst du?",
                        audioText: answer,
                        expected: answer,
                        choices: [pair.first, pair.second],
                        answer: answer
                    ))
                }
            case .personalScript:
                break
            }
        }
        return prompts
    }

    private static var soundChoicePrompts: [PracticePrompt] {
        let examples: [(group: String, word: String, choices: [String], answer: String)] = [
            ("ich-laut", "Licht", ["Ich-Laut «ch»", "Ach-Laut «ch»"], "Ich-Laut «ch»"),
            ("ach-laut", "Bach", ["Ach-Laut «ch»", "Ich-Laut «ch»"], "Ach-Laut «ch»"),
            ("sch", "Kirsche", ["«sch»", "Ich-Laut «ch»"], "«sch»"),
            ("tsch", "Tschüss", ["«tsch»", "«sch»"], "«tsch»"),
            ("chs", "Fuchs", ["/ks/", "/ʃ/"], "/ks/"),
            ("sibilants", "reisen", ["stimmhaftes «s»", "stimmloses «ss»"], "stimmhaftes «s»"),
            ("st-sp", "Strasse", ["«st» am Wortanfang", "«sp» am Wortanfang"], "«st» am Wortanfang"),
            ("z-tz", "Katze", ["/ts/", "/s/"], "/ts/"),
            ("umlauts", "schön", ["«ö»", "«o»"], "«ö»"),
            ("vowel-length", "Beet", ["langes «e»", "kurzes «e»"], "langes «e»"),
            ("voicing", "Pein", ["«p»", "«b»"], "«p»"),
            ("clusters", "Strumpf", ["«str»", "«tr»"], "«str»")
        ]
        return examples.enumerated().compactMap { index, sample in
            guard let group = group(id: sample.group) else { return nil }
            return prompt(
                mode: .soundChoice,
                group: group,
                index: index,
                text: sample.word,
                audioText: sample.word,
                expected: sample.answer,
                choices: sample.choices,
                answer: sample.answer
            )
        }
    }

    static func scriptPrompts(_ script: String) -> [PracticePrompt] {
        let plain = script.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
        var seen = Set<String>()
        var result = [PracticePrompt]()
        for token in plain.split(whereSeparator: { !$0.isLetter }) {
            let word = String(token)
            let key = word.lowercased()
            guard seen.insert(key).inserted else { continue }
            let id: String
            if key.contains("tsch") { id = "tsch" }
            else if key.contains("sch") { id = "sch" }
            else if key.contains("chs") { id = "chs" }
            else if ["ach", "och", "uch"].contains(where: key.contains) { id = "ach-laut" }
            else if key.contains("ch") { id = "ich-laut" }
            else if key.contains(where: { "äöü".contains($0) }) { id = "umlauts" }
            else if key.hasPrefix("sp") || key.hasPrefix("st") { id = "st-sp" }
            else if key.count >= 8 { id = "presentation" }
            else { continue }
            guard let group = group(id: id) else { continue }
            result.append(prompt(mode: .personalScript, group: group, index: result.count,
                                 text: word, audioText: word, expected: word))
            if result.count == 20 { break }
        }
        return result
    }

    private static func prompt(
        mode: PracticeMode,
        group: PracticeSoundGroup,
        index: Int,
        text: String,
        audioText: String,
        expected: String,
        choices: [String] = [],
        answer: String? = nil
    ) -> PracticePrompt {
        PracticePrompt(
            id: "\(mode.rawValue).\(group.id).\(index)",
            soundID: group.id,
            instruction: group.explanation,
            text: text,
            audioText: audioText,
            expectedText: expected,
            focusGraphemes: group.focusGraphemes.contains(where: { text.localizedCaseInsensitiveContains($0) })
                ? group.focusGraphemes : [text],
            choices: choices.shuffled(),
            answer: answer
        )
    }
}
