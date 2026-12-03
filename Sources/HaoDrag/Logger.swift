import OSLog

enum Log {
    static let subsystem = "com.maverickli.hao-drag"

    static let app = Logger(subsystem: subsystem, category: "app")
    static let accessibility = Logger(subsystem: subsystem, category: "accessibility")
    static let drag = Logger(subsystem: subsystem, category: "drag")
    static let window = Logger(subsystem: subsystem, category: "window")
}
