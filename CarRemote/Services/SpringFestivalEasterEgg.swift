import Foundation
import CarCore

// MARK: - 1.35.0 春节彩蛋：按中国农历自动切换装扮与祝福语音

/// 覆盖范围：除夕 00:00 起 → 正月初七 23:59 止（共 8 天）。
/// 使用系统中国农历 Calendar(identifier: .chinese)，无需联网、无需额外依赖，
/// 腊月按当月实际天数（29/30）判定最后一天为除夕，闰月不误判。
enum SpringFestivalEasterEgg {

    struct DayInfo {
        /// 除夕 / 新年 / 初一 ~ 初七
        let tag: String
        /// 播报与气泡完整文案（与语音库逐字一致，命中本地同音色 MP3）
        let greeting: String
        /// 本地短语库文件名
        let voiceName: String
    }

    static func current(now: Date = Date()) -> DayInfo? {
        var cal = Calendar(identifier: .chinese)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let comps = cal.dateComponents([.month, .day, .hour], from: now)
        guard let month = comps.month, let day = comps.day else { return nil }
        // iOS 15 兼容：农历月份名带「闰」字前缀即为闰月，不误判春节日期
        let fmt = DateFormatter()
        fmt.calendar = cal
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "MMMM"
        guard !fmt.string(from: now).hasPrefix("闰") else { return nil }

        if month == 12 {
            // 腊月最后一天即除夕（大小月自动识别）
            let range = cal.range(of: .day, in: .month, for: now)
            let lastDay = range?.count ?? 30
            guard day == lastDay else { return nil }
            return info(for: "除夕")
        }
        if month == 1, (1...7).contains(day) {
            // 初一零点（00:00~00:59）为「新年」跨年钟声时段，其后按初一~初七逐日祝福
            let tag = (day == 1 && (comps.hour ?? 12) < 1) ? "新年" : chineseDay(day)
            return info(for: tag)
        }
        return nil
    }

    /// 「我的」页春节装扮预览仅对站主账号开放，其他账号不显示入口也不生效
    static let previewOwnerPhone = "18595464954"
    static var isPreviewOwner: Bool {
        SharedStore.loadCredentials()?.phone == previewOwnerPhone
    }

    /// 「我的」页春节装扮预览开关打开时，用于节前展示与试听的除夕祝福
    static var previewDay: DayInfo { info(for: "除夕") }

    private static func chineseDay(_ day: Int) -> String {
        switch day {
        case 1: return "初一"
        case 2: return "初二"
        case 3: return "初三"
        case 4: return "初四"
        case 5: return "初五"
        case 6: return "初六"
        case 7: return "初七"
        default: return "初\(day)"
        }
    }

    private static func info(for tag: String) -> DayInfo {
        switch tag {
        case "除夕":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主除夕快乐，阖家团圆，平安顺遂咩～", voiceName: "spring_chuxi")
        case "新年":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主新年快乐，新春大吉，万事如意咩～", voiceName: "spring_xinnian")
        case "初一":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主初一快乐，新春大吉，出入平安咩～", voiceName: "spring_chuyi")
        case "初二":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主初二快乐，好运连连，平安喜乐咩～", voiceName: "spring_chuer")
        case "初三":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主初三快乐，顺风顺水，万事顺心咩～", voiceName: "spring_chusan")
        case "初四":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主初四快乐，平安喜乐，阖家安康咩～", voiceName: "spring_chusi")
        case "初五":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主初五快乐，迎财纳福，财源滚滚咩～", voiceName: "spring_chuwu")
        case "初六":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主初六快乐，六六大顺，一路顺风咩～", voiceName: "spring_chuliu")
        case "初七":   return DayInfo(tag: tag, greeting: "祝尊贵的长安车主初七快乐，开工大吉，岁岁平安咩～", voiceName: "spring_chuqi")
        default:       return DayInfo(tag: tag, greeting: "祝尊贵的长安车主新年快乐，万事如意咩～", voiceName: "spring_xinnian")
        }
    }
}
