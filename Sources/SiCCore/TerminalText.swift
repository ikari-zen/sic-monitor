import Foundation

extension String {
    /// 端末に出す前に、制御文字（ESC、BEL、改行、C1 など）を `?` にする。
    /// プロセス名は任意のプロセスが決められるので、そのまま出すと端末のエスケープシーケンスを注入される。
    public var sanitizedForTerminal: String {
        String(String.UnicodeScalarView(unicodeScalars.map { $0.properties.generalCategory == .control ? "?" : $0 }))
    }
}
