import Foundation

/// Korean when that is the user's first language, English otherwise.
/// Another choice for this app only: defaults write local.besidesk AppleLanguages -array ko
func text(_ korean: String, _ english: String) -> String { prefersKorean ? korean : english }

private let prefersKorean = Locale.preferredLanguages.first?.hasPrefix("ko") ?? false
