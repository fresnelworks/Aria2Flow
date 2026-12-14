import Aria2Core
import Foundation

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english
    case chinese

    var id: String { rawValue }

    var isChinese: Bool {
        switch self {
        case .english:
            return false
        case .chinese:
            return true
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("zh")
        }
    }

    func label(zh: Bool) -> String {
        switch self {
        case .system: return zh ? "跟随系统" : "System Default"
        case .english: return "English"
        case .chinese: return "简体中文"
        }
    }
}

func tr(_ zh: Bool, _ enText: String, _ zhText: String) -> String {
    zh ? zhText : enText
}

func localizedErrorText(_ error: Error, zh: Bool) -> String {
    if let ariaErr = error as? Aria2Error {
        return ariaErr.localizedMessage(zh: zh)
    }
    return error.localizedDescription
}
