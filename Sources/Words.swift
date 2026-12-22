import Foundation

/// (1.0.1) The iPhone's language for texts that aren't written directly inside a SwiftUI view (labels handed on as text). The
/// same word list as everything else, Localizable.xcstrings; a text without a translation stays as it is.
func L(_ text:String) -> String { Bundle.main.localizedString(forKey:text,value:text,table:nil) }
