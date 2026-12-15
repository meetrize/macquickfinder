import Foundation

/// Shell 单引号转义，用于将字符串安全嵌入 `/bin/sh -c` 等命令。
enum ShellQuoting {
  static func singleQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// 转义后可安全放入 AppleScript `"..."` 字符串字面量（不含外层引号）。
  static func appleScriptString(_ value: String) -> String {
    value
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
  }
}
