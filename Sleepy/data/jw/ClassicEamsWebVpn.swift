// ClassicEamsWebVpn.swift — ← ClassicEamsWebVpn.kt
//
// 桌面 UA 初值 (设计 §3.5): 判据 = type==classic_eams ∧ enableFetch ∧
// hostOf(url)=="webvpn.nbcc.edu.cn" (宁波城市职业技术学院 webvpn 门户 Q1 形态)。
// Q2 直链 (jwgl.webvpn.nbcc.cn) 本身就是 PC 教务页, 无需桌面 UA 切换;
// 其余校 enableFetch 恒 false 或 host 不匹配 → false, 零影响。
import Foundation

enum ClassicEamsWebVpn {
    static func initialDesktopUa(_ school: JwSchoolInfo) -> Bool {
        school.type == JwProtocol.TYPE_CLASSIC_EAMS && school.enableFetch &&
            hostOf(school.url) == "webvpn.nbcc.edu.cn"
    }

    private static func hostOf(_ url: String) -> String? {
        guard let u = URL(string: url),
              ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
        return u.host?.lowercased()
    }
}

/// 便捷入口 (照 Eams5PathPrefix.swift 风格)。
func initialDesktopUa(_ school: JwSchoolInfo) -> Bool { ClassicEamsWebVpn.initialDesktopUa(school) }
