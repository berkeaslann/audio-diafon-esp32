import SwiftUI

/// The whole palette comes from the door drawing: green door, brass handle, warm light from inside.
extension Color {
    static let canvas = Color(light: 0xEEF1EF, dark: 0x0C1211)
    static let surface = Color(light: 0xFFFFFF, dark: 0x18211F)
    static let casing = Color(light: 0xCFD7D3, dark: 0x43534F)
    static let door = Color(light: 0x1F6655, dark: 0x2C8470)
    static let doorDark = Color(light: 0x174E41, dark: 0x1F6354)
    static let night = Color(hex: 0x0D3A31)        // background of the bell screen
    static let navy = Color(hex: 0x14315F)    // background of the security screen
    static let brass = Color(hex: 0xE2B461)
    static let glow = Color(hex: 0xFFD58A)
    static let live = Color(hex: 0xE0503C)       // microphone is on
    static let sky = Color(light: 0x2C62C4, dark: 0x6D9BF0)

    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
    }
}

extension Date {
    static let turkish = Locale(identifier: "tr_TR")
    var clockTime: String { formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Self.turkish)) }
}
