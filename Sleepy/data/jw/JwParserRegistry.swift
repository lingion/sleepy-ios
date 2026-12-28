// JwParserRegistry.swift — ← JwParserRegistry.kt + JwParser.kt (confidence/nameForDiag 部分)
//
// T8 — 统一解析分发与兜底裁决。
//
// 单一来源：协议 type → parser 工厂；type 为空时跑全部候选按 confidence/课程数裁决。
// ParserAttempt 快照供 T9 诊断（JwParseDiagnostics.classify）消费。

import Foundation

/// T8 新增：基于 HTML 结构锚点的命中置信度（0..100）。
/// 默认 0；有 confidence 的 parser 由各自类型实现 protocolConfidence()。
/// confidence 不调 generateCourseList（避免 N+1），只看 HTML 静态特征。
extension JwParser {
    var protocolConfidence: Int { (self as? JwParserConfidenceReporting)?.confidenceValue ?? 0 }
    var protocolMatchedFeatures: [String] { (self as? JwParserConfidenceReporting)?.matchedFeatureList ?? [] }
}

/// 有锚点置信度报告能力的 parser(对应 Kotlin open fun confidence()/matchedFeatures() 覆写)
protocol JwParserConfidenceReporting {
    var confidenceValue: Int { get }
    var matchedFeatureList: [String] { get }
}

/// 诊断用异常，带每个 parser 的尝试快照。
///
/// T9 通过 catch JwParseError 拿到 attempts 列表喂给 JwParseDiagnostics.classify。
struct JwParseError: Error {
    let message: String
    var attempts: [ParserAttemptSnapshot] = []

    /// T8: 缺表等已分类异常的语义标记(JwQzParser 找不到 #kbtable 时)
    static let NO_TABLE_CONTAINER_MARKER = "NO_TABLE_CONTAINER_MARKER"
}

/// Registry 侧 attempt 快照(Kotlin JwParserRegistry.ParserAttempt 1:1)
struct ParserAttemptSnapshot: Equatable {
    var parserName: String        // e.g. "JwOldZfParser(type=0)"
    var type: String?             // JwProtocol.TYPE_* 或 nil(兜底时未声明)
    var courseCount: Int
    var confidence: Int
    var matchedFeatures: [String]
    var exception: String?        // 简短异常类名+message，禁止含 HTML 全文

    /// ← JwParseDiagnostics.ParserAttempt 转换(Kotlin 里 T9 直接复用 data class)
    var asDiag: JwParseDiagnostics.ParserAttempt {
        JwParseDiagnostics.ParserAttempt(parserName: parserName, courseCount: courseCount, exception: exception)
    }
}

enum JwParserRegistry {

    /// 协议族优先级表。数字越小优先级越高（用于并列裁决）。
    /// 优先级反映"误抢风险"：协议族特征越窄、越独特，越优先。
    static let TYPE_PRIORITY: [(String, Int)] = [
        (JwProtocol.TYPE_KINGO_NEW, 8),
        (JwProtocol.TYPE_JZ, 9),
        (JwProtocol.TYPE_SOUTH_SOFT, 10),
        (JwProtocol.TYPE_CHAOXING_LEGACY, 11),
        (JwProtocol.TYPE_SHUWEI, 12),
        (JwProtocol.TYPE_UMOOC, 13),
        (JwProtocol.TYPE_YL, 13),
        (JwProtocol.TYPE_SUDA_POST, 13),
        (JwProtocol.TYPE_CUMTB, 14),
        (JwProtocol.TYPE_XJU_POST, 15),
        (JwProtocol.TYPE_ECUPL, 16),
        (JwProtocol.TYPE_ECUPL_SCRIPT, 17),
        (JwProtocol.TYPE_ECUPL_SUPER, 18),
        (JwProtocol.TYPE_NEW_URP_SUPER, 16),
        (JwProtocol.TYPE_THU, 16),
        (JwProtocol.TYPE_NWPU_POST, 16),
        (JwProtocol.TYPE_WISEDU, 20),
        (JwProtocol.TYPE_CQU, 25),
        (JwProtocol.TYPE_CHAOXING, 26),
        (JwProtocol.TYPE_BOYA_PP, 27),
        (JwProtocol.TYPE_EAMS5, 28),
        (JwProtocol.TYPE_CLASSIC_EAMS, 29),
        (JwProtocol.TYPE_NUIT, 30),
        (JwProtocol.TYPE_KUST, 31),
        (JwProtocol.TYPE_PKU, 30),
        (JwProtocol.TYPE_SEU, 32),
        (JwProtocol.TYPE_ZJU, 33),
        (JwProtocol.TYPE_USTC, 34),
        (JwProtocol.TYPE_SCU, 35),
        (JwProtocol.TYPE_NEU, 36),
        (JwProtocol.TYPE_BJTU, 37),
        (JwProtocol.TYPE_YETHAN, 38),
        (JwProtocol.TYPE_BNUZ, 40),
        (JwProtocol.TYPE_CF_NEW, 45),
        (JwProtocol.TYPE_CF, 50),
        (JwProtocol.TYPE_HNUST, 60),
        (JwProtocol.TYPE_HNIU, 65),
        (JwProtocol.TYPE_ZF, 70),
        (JwProtocol.TYPE_ZF_1, 75),
        (JwProtocol.TYPE_URP, 80),
        (JwProtocol.TYPE_URP_NEW, 85),
        (JwProtocol.TYPE_ZF_NEW, 90),
        (JwProtocol.TYPE_QZ, 100),
        (JwProtocol.TYPE_QZ_CRAZY, 110),
        (JwProtocol.TYPE_QZ_BR, 120),
        (JwProtocol.TYPE_QZ_WITH_NODE, 130),
        (JwProtocol.TYPE_QZ_IEAS, 140),
        (JwProtocol.TYPE_QZ_APP, 141),
        (JwProtocol.TYPE_UCAS, 142),
        (JwProtocol.TYPE_QZ_OLD, 145),
        (JwProtocol.TYPE_KINGO_ZX, 205),
        (JwProtocol.TYPE_SCAU, 200),
        (JwProtocol.TYPE_SG_ASSET, 210),
        (JwProtocol.TYPE_BANNER, 220),
        (JwProtocol.TYPE_STUDIP, 230),
    ]

    /// 单一来源：协议 type → parser 工厂。
    /// 注意：TYPE_ZF_1 复用 JwOldZfParser(type=1)。
    static func factoryFor(_ type: String) -> ((String) -> JwParser)? {
        switch type {
        case JwProtocol.TYPE_JLICT_QZ_OLD: return { JwOldQzSuperParser($0, declaredForm: .jlict) }
        case JwProtocol.TYPE_CCUT_QZ_OLD: return { JwOldQzSuperParser($0, declaredForm: .ccut) }
        case JwProtocol.TYPE_CCSU_QZ_OLD: return { JwOldQzSuperParser($0, declaredForm: .ccsu) }
        case JwProtocol.TYPE_SHUWEI_M: return { JwShuweiParser($0) }
        case JwProtocol.TYPE_XATU_SHUWEI: return { JwShuweiParser($0) }
        case JwProtocol.TYPE_SIAS_SHUWEI: return { JwShuweiParser($0) }
        case JwProtocol.TYPE_SNUT_SHUWEI: return { JwShuweiParser($0) }
        case JwProtocol.TYPE_UESTC_SHUWEI: return { JwShuweiParser($0) }
        case JwProtocol.TYPE_HUNNU_SHUWEI: return { JwShuweiParser($0) }
        case JwProtocol.TYPE_XSYU_SHUWEI: return { JwShuweiParser($0) }
        case JwProtocol.TYPE_NWPU: return { JwEams5Parser($0) }
        case JwProtocol.TYPE_JMU: return { JwEams5Parser($0) }
        case JwProtocol.TYPE_SHUWEI_NEW: return { JwEams5Parser($0) }
        case JwProtocol.TYPE_AHNU: return { JwCumtbParser($0) }
        case JwProtocol.TYPE_HFU: return { JwCumtbParser($0) }
        case JwProtocol.TYPE_HUAT: return { JwUndergradBHtmlParser($0, protocolType: JwProtocol.TYPE_HUAT) }
        case JwProtocol.TYPE_SEU_2017: return { JwUndergradBHtmlParser($0, protocolType: JwProtocol.TYPE_SEU_2017) }
        case JwProtocol.TYPE_SHU2024: return { JwUndergradBHtmlParser($0, protocolType: JwProtocol.TYPE_SHU2024) }
        case JwProtocol.TYPE_TJU: return { JwUndergradBHtmlParser($0, protocolType: JwProtocol.TYPE_TJU) }
        case JwProtocol.TYPE_HQU: return { JwUndergradBHtmlParser($0, protocolType: JwProtocol.TYPE_HQU) }
        case JwProtocol.TYPE_CHANGZHOU: return { JwUndergradBHtmlParser($0, protocolType: JwProtocol.TYPE_CHANGZHOU) }
        case JwProtocol.TYPE_SICNU: return { JwUndergradBGridParser($0, protocolType: JwProtocol.TYPE_SICNU) }
        case JwProtocol.TYPE_NUIST: return { JwUndergradBGridParser($0, protocolType: JwProtocol.TYPE_NUIST) }
        case JwProtocol.TYPE_SIT: return { JwUndergradBGridParser($0, protocolType: JwProtocol.TYPE_SIT) }
        case JwProtocol.TYPE_SYSU: return { JwUndergradBGridParser($0, protocolType: JwProtocol.TYPE_SYSU) }
        case JwProtocol.TYPE_SUES: return { JwSuesParser($0) }
        case JwProtocol.TYPE_JZ_1: return { JwDeclaredJinZhiParser($0, protocolType: JwProtocol.TYPE_JZ_1) }
        case JwProtocol.TYPE_JZ_X: return { JwDeclaredJinZhiParser($0, protocolType: JwProtocol.TYPE_JZ_X) }
        case JwProtocol.TYPE_WIST: return { JwDeclaredJinZhiParser($0, protocolType: JwProtocol.TYPE_WIST) }
        case JwProtocol.TYPE_XMU: return { JwDeclaredJinZhiParser($0, protocolType: JwProtocol.TYPE_XMU) }
        case JwProtocol.TYPE_SWJTU_POST: return { JwDeclaredJinZhiParser($0, protocolType: JwProtocol.TYPE_SWJTU_POST) }
        case JwProtocol.TYPE_KG_ZX: return { JwKingoZxParser($0) }
        case JwProtocol.TYPE_HBUT: return { JwSchoolTableParser($0, JwProtocol.TYPE_HBUT) }
        case JwProtocol.TYPE_HNJM: return { JwSchoolTableParser($0, JwProtocol.TYPE_HNJM) }
        case JwProtocol.TYPE_LZ: return { JwSchoolTableParser($0, JwProtocol.TYPE_LZ) }
        case JwProtocol.TYPE_NAU: return { JwSchoolTableParser($0, JwProtocol.TYPE_NAU) }
        case JwProtocol.TYPE_NJU: return { JwSchoolTableParser($0, JwProtocol.TYPE_NJU) }
        case JwProtocol.TYPE_CQUPT: return { JwSchoolTableParser($0, JwProtocol.TYPE_CQUPT) }
        case JwProtocol.TYPE_XHTD: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_XHTD) }
        case JwProtocol.TYPE_XYTC: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_XYTC) }
        case JwProtocol.TYPE_CIDP: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_CIDP) }
        case JwProtocol.TYPE_SDPEI: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_SDPEI) }
        case JwProtocol.TYPE_SHU: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_SHU) }
        case JwProtocol.TYPE_JMPT: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_JMPT) }
        case JwProtocol.TYPE_LNGD: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_LNGD) }
        case JwProtocol.TYPE_VATUU: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_VATUU) }
        case JwProtocol.TYPE_YZZY: return { JwUndergradCParser($0, protocolType: JwProtocol.TYPE_YZZY) }
        case JwProtocol.TYPE_HIT: return { JwHitParser($0) }
        case JwProtocol.TYPE_BUAA: return { JwBuaaParser($0) }
        case JwProtocol.TYPE_GXIC: return { JwSchoolGridParser($0, JwProtocol.TYPE_GXIC) }
        case JwProtocol.TYPE_GXNU: return { JwSchoolGridParser($0, JwProtocol.TYPE_GXNU) }
        case JwProtocol.TYPE_JXNU: return { JwSchoolGridParser($0, JwProtocol.TYPE_JXNU) }
        case JwProtocol.TYPE_NNUTC: return { JwSchoolGridParser($0, JwProtocol.TYPE_NNUTC) }
        case JwProtocol.TYPE_SHSMU: return { JwUndergradClockParser($0, protocolType: JwProtocol.TYPE_SHSMU) }
        case JwProtocol.TYPE_YGU: return { JwUndergradClockParser($0, protocolType: JwProtocol.TYPE_YGU) }
        case JwProtocol.TYPE_XJTU_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_XJTU_POST) }
        case JwProtocol.TYPE_UESTC_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_UESTC_POST) }
        case JwProtocol.TYPE_BFA_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_BFA_POST) }
        case JwProtocol.TYPE_GDBYXY: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_GDBYXY) }
        case JwProtocol.TYPE_CUPL_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_CUPL_POST) }
        case JwProtocol.TYPE_YSU_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_YSU_POST) }
        case JwProtocol.TYPE_WHU_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_WHU_POST) }
        case JwProtocol.TYPE_HRBEU_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_HRBEU_POST) }
        case JwProtocol.TYPE_SHTU_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_SHTU_POST) }
        case JwProtocol.TYPE_USTC_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_USTC_POST) }
        case JwProtocol.TYPE_XAUAT_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_XAUAT_POST) }
        case JwProtocol.TYPE_ZJU_POST: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_ZJU_POST) }
        case JwProtocol.TYPE_CSV: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_CSV) }
        case JwProtocol.TYPE_SHUWEI_OLD: return { JwPostgradSchoolParser($0, protocolType: JwProtocol.TYPE_SHUWEI_OLD) }
        case JwProtocol.TYPE_JNU: return { JwUndergradLegacyParser($0, protocolType: JwProtocol.TYPE_JNU) }
        case JwProtocol.TYPE_SWUST: return { JwUndergradLegacyParser($0, protocolType: JwProtocol.TYPE_SWUST) }
        case JwProtocol.TYPE_JMUCY: return { JwUndergradHtmlParser($0, protocolType: JwProtocol.TYPE_JMUCY) }
        case JwProtocol.TYPE_NUAAJC: return { JwUndergradHtmlParser($0, protocolType: JwProtocol.TYPE_NUAAJC) }
        case JwProtocol.TYPE_QMU: return { JwUndergradHtmlParser($0, protocolType: JwProtocol.TYPE_QMU) }
        case JwProtocol.TYPE_JAVTC: return { JwUndergradHtmlParser($0, protocolType: JwProtocol.TYPE_JAVTC) }
        case JwProtocol.TYPE_HITSZ: return { JwUndergradHtmlParser($0, protocolType: JwProtocol.TYPE_HITSZ) }
        case JwProtocol.TYPE_URP_NEW_AJAX: return { JwNewUrpParser($0) }
        case JwProtocol.TYPE_ZF_CLS: return { JwZfClassParser($0) }
        case JwProtocol.TYPE_QZ_2017: return { JwQzParser($0) }
        case JwProtocol.TYPE_QZ_2024: return { JwQzParser($0) }
        case JwProtocol.TYPE_QZ_FSPT: return { JwQzFsptParser($0) }
        case JwProtocol.TYPE_QZ_USTB: return { JwQzUstbParser($0) }
        case JwProtocol.TYPE_QZ_SINGLE_NODE: return { JwQzSchoolParser($0, protocolType: JwProtocol.TYPE_QZ_SINGLE_NODE) }
        case JwProtocol.TYPE_QZ_NJUST: return { JwQzSchoolParser($0, protocolType: JwProtocol.TYPE_QZ_NJUST) }
        case JwProtocol.TYPE_QZ_WIT: return { JwQzSchoolParser($0, protocolType: JwProtocol.TYPE_QZ_WIT) }
        case JwProtocol.TYPE_QZ_ECUST: return { JwQzSchoolParser($0, protocolType: JwProtocol.TYPE_QZ_ECUST) }
        case JwProtocol.TYPE_QZ_AHUT: return { JwQzSchoolParser($0, protocolType: JwProtocol.TYPE_QZ_AHUT) }
        case JwProtocol.TYPE_QZ_BJFU: return { JwQzSchoolParser($0, protocolType: JwProtocol.TYPE_QZ_BJFU) }
        case JwProtocol.TYPE_SIMC: return { JwSimcParser($0) }
        case JwProtocol.TYPE_SHTU_POST_2024: return { JwShtu2024Parser($0) }
        case JwProtocol.TYPE_RUC: return { JwRucParser($0) }
        case JwProtocol.TYPE_BFA: return { JwBfaParser($0) }
        case JwProtocol.TYPE_HUST: return { JwHustParser($0) }
        case JwProtocol.TYPE_AIC: return { JwAicParser($0) }
        case JwProtocol.TYPE_HBMZU: return { JwHbmzuParser($0) }
        case JwProtocol.TYPE_NUA: return { JwNuaParser($0) }
        case JwProtocol.TYPE_STUM: return { JwStumParser($0) }
        case JwProtocol.TYPE_AHMU: return { JwAhmuParser($0) }
        case JwProtocol.TYPE_GDEI: return { JwGdeiParser($0) }
        case JwProtocol.TYPE_JLU_POST: return { JwJluPostParser($0) }
        case JwProtocol.TYPE_CCIBE: return { JwCcibeParser($0) }
        case JwProtocol.TYPE_CPPU: return { JwCppuParser($0) }
        case JwProtocol.TYPE_SHCC: return { JwShccParser($0) }
        case JwProtocol.TYPE_FSTVC: return { JwFstvcParser($0) }
        case JwProtocol.TYPE_GDBH: return { JwGdbhParser($0) }
        case JwProtocol.TYPE_GLIET: return { JwGlietParser($0) }
        case JwProtocol.TYPE_CNU: return { JwCnuParser($0) }
        case JwProtocol.TYPE_XBELLSOFT: return { JwXbellsoftParser($0) }
        case JwProtocol.TYPE_CDUT: return { JwCdutParser($0) }
        case JwProtocol.TYPE_GZHUYJS: return { JwGzhuyjsParser($0) }
        case JwProtocol.TYPE_DHU: return { JwDhuParser($0) }
        case JwProtocol.TYPE_ECJTU: return { JwEcjtuParser($0) }
        case JwProtocol.TYPE_ZPTC: return { JwZptcParser($0) }
        case JwProtocol.TYPE_CTGU: return { JwCtguParser($0) }
        case JwProtocol.TYPE_NYIST: return { JwNyistParser($0) }
        case JwProtocol.TYPE_JXAU: return { JwJxauParser($0) }
        case JwProtocol.TYPE_FDU: return { JwFduParser($0) }
        case JwProtocol.TYPE_ZTVTIT: return { JwZtvtitParser($0) }
        case JwProtocol.TYPE_SDU: return { JwSduParser($0) }
        case JwProtocol.TYPE_SEIG: return { JwSeigParser($0) }
        case JwProtocol.TYPE_KINGOSOFT: return { JwKingosoftParser($0) }
        case JwProtocol.TYPE_CHAOXING_SHARE: return { JwChaoxingShareParser($0) }
        case JwProtocol.TYPE_SUSTECH: return { JwUndergradSchoolParser($0, protocolType: JwProtocol.TYPE_SUSTECH) }
        case JwProtocol.TYPE_UIC: return { JwUndergradSchoolParser($0, protocolType: JwProtocol.TYPE_UIC) }
        case JwProtocol.TYPE_CITYU: return { JwUndergradSchoolParser($0, protocolType: JwProtocol.TYPE_CITYU) }
        case JwProtocol.TYPE_STU: return { JwUndergradSchoolParser($0, protocolType: JwProtocol.TYPE_STU) }
        case JwProtocol.TYPE_NFU: return { JwUndergradSchoolParser($0, protocolType: JwProtocol.TYPE_NFU) }
        case JwProtocol.TYPE_JW_HOME: return { JwHomeParser($0) }
        case JwProtocol.TYPE_SG_ASSET: return { JwSgAssetParser($0) }
        case JwProtocol.TYPE_BANNER: return { JwBannerParser($0) }
        case JwProtocol.TYPE_STUDIP: return { JwStudIpParser($0) }
        case JwProtocol.TYPE_WISEDU: return { JwWiseduParser($0) }
        case JwProtocol.TYPE_WHUT: return { JwWhutParser($0) }
        case JwProtocol.TYPE_CQU: return { source in
            if source.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") && source.contains("print-schedule-table") {
                return JwUndergradCParser(source, protocolType: JwProtocol.TYPE_CQU)
            }
            return JwCquParser(source)
        }
        case JwProtocol.TYPE_CHAOXING: return { JwChaoxingParser($0) }
        case JwProtocol.TYPE_BOYA_PP: return { JwBoyaPpParser($0) }
        case JwProtocol.TYPE_EAMS5: return { JwEams5Parser($0) }
        case JwProtocol.TYPE_CLASSIC_EAMS: return { JwClassicEamsParser($0) }
        case JwProtocol.TYPE_SEU: return { JwSeuParser($0) }
        case JwProtocol.TYPE_ZJU: return { JwZjuParser($0) }
        case JwProtocol.TYPE_USTC: return { JwUstcParser($0) }
        case JwProtocol.TYPE_SCU: return { JwScuParser($0) }
        case JwProtocol.TYPE_NEU: return { JwNeuParser($0) }
        case JwProtocol.TYPE_BJTU: return { JwBjtuParser($0) }
        case JwProtocol.TYPE_URP_NEW: return { JwNewUrpParser($0) }
        case JwProtocol.TYPE_ZF_NEW: return { JwNewZfParser($0) }
        case JwProtocol.TYPE_ZF: return { JwOldZfParser($0, oldType: 0) }
        case JwProtocol.TYPE_ZF_1: return { JwOldZfParser($0, oldType: 1) }
        case JwProtocol.TYPE_URP: return { JwUrpParser($0) }
        case JwProtocol.TYPE_QZ: return { JwQzParser($0) }
        case JwProtocol.TYPE_QZ_CRAZY: return { JwQzCrazyParser($0) }
        case JwProtocol.TYPE_QZ_BR: return { JwQzBrParser($0) }
        case JwProtocol.TYPE_QZ_WITH_NODE: return { JwQzWithNodeParser($0) }
        case JwProtocol.TYPE_QZ_OLD: return { JwOldQzParser($0) }
        case JwProtocol.TYPE_QZ_APP: return { JwQzAppParser($0) }
        case JwProtocol.TYPE_QZ_IEAS: return { JwQzIeasParser($0) }
        case JwProtocol.TYPE_UCAS: return { JwUcasParser($0) }
        case JwProtocol.TYPE_CF: return { JwChengFangParser($0) }
        case JwProtocol.TYPE_PKU: return { JwPekingParser($0) }
        case JwProtocol.TYPE_BNUZ: return { JwBnuzParser($0) }
        case JwProtocol.TYPE_HNUST: return { JwHnustParser($0) }
        case JwProtocol.TYPE_HNIU: return { JwHniuParser($0) }
        case JwProtocol.TYPE_KINGO_NEW: return { JwKingoParser($0) }
        case JwProtocol.TYPE_KINGO_ZX: return { JwKingoZxParser($0) }
        case JwProtocol.TYPE_JZ: return { JwJzParser($0) }
        case JwProtocol.TYPE_SOUTH_SOFT: return { JwSouthSoftParser($0) }
        case JwProtocol.TYPE_CHAOXING_LEGACY: return { JwChaoxingLegacyParser($0) }
        case JwProtocol.TYPE_SHUWEI: return { JwShuweiParser($0) }
        case JwProtocol.TYPE_SUDA_POST: return { JwSudaParser($0) }
        case JwProtocol.TYPE_CUMTB: return { JwCumtbParser($0) }
        case JwProtocol.TYPE_XJU_POST: return { JwXjuParser($0) }
        case JwProtocol.TYPE_NEW_URP_SUPER: return { JwNewUrpSuperParser($0) }
        case JwProtocol.TYPE_THU: return { JwThuparser($0) }
        case JwProtocol.TYPE_NWPU_POST: return { JwNwpuPostParser($0) }
        case JwProtocol.TYPE_UMOOC: return { JwUmoocParser($0) }
        case JwProtocol.TYPE_YL: return { JwYlParser($0) }
        case JwProtocol.TYPE_ECUPL: return { JwEcuplParser($0) }
        case JwProtocol.TYPE_ECUPL_SCRIPT: return { JwEcuplScriptParser($0) }
        case JwProtocol.TYPE_ECUPL_SUPER: return { JwEcuplSuperParser($0) }
        case JwProtocol.TYPE_SCAU: return { JwScauParser($0) }
        case JwProtocol.TYPE_KUST: return { JwKustParser($0) }
        case JwProtocol.TYPE_NUIT: return { JwNuitParser($0) }
        case JwProtocol.TYPE_YETHAN: return { JwYethanParser($0) }
        case JwProtocol.TYPE_CF_NEW: return { JwCfNewParser($0) }
        default: return nil
        }
    }

    /// 静态候选（兜底用）：返回全部 parser 工厂列表，按 TYPE_PRIORITY 升序
    static func allCandidates(_ html: String) -> [(String?, JwParser)] {
        var out: [(String?, JwParser)] = []
        for entry in TYPE_PRIORITY {
            guard let f = factoryFor(entry.0) else { continue }
            out.append((entry.0, f(html)))
        }
        return out
    }

    /// 显式分发：type 已知时按工厂表单派。
    /// 未在表内的 type → 抛 JwParseError(等价 Kotlin IllegalArgumentException 语义,消息同形)。
    static func parserFor(_ type: String, _ html: String, school: JwSchoolInfo? = nil) throws -> JwParser {
        if let hhu = hhuParser(type, html, school) { return hhu }
        guard let f = factoryFor(type) else {
            throw JwParseError(message: "协议 \(type) 暂不支持")
        }
        return f(html)
    }

    /// ← JwParserRegistry.kt hhuParser: 河海大学五大节网格与强智/URP 页面结构相似,
    /// 仅靠协议 type 容易误配到通用 parser；用 school 身份判定做特判，优先级高于工厂表。
    private static func hhuParser(_ declaredType: String?, _ html: String, _ school: JwSchoolInfo?) -> JwHhuTimetableParser? {
        if let declaredType, declaredType != JwProtocol.TYPE_URP, declaredType != JwProtocol.TYPE_QZ { return nil }
        guard school?.isHhuUndergraduateSource == true else { return nil }
        let parser = JwHhuTimetableParser(html)
        return parser.matches() ? parser : nil
    }

    /// ← JwParserRegistry.kt isHhuTimetable: 判断一份 frame HTML 是否会走河海特判 parser,
    /// 供 WebView 抓取层区分"登录态误判"判据而不重复 school/type 判定逻辑。
    static func isHhuTimetable(_ type: String?, _ html: String, _ school: JwSchoolInfo?) -> Bool {
        hhuParser(type, html, school) != nil
    }

    /// schools.json type 能否被 Registry 路由(SchoolsJsonConsistencyTest 用)
    static func isRoutable(_ type: String) -> Bool {
        factoryFor(type) != nil
    }

    /// ← 原版本 JwParserRegistry.supports(type): 该 type 是否有已注册的 parser。
    /// 与 isRoutable 同义但接受可空 type(nil = 未声明协议 → 不支持),
    /// 供 JwSchoolInfo.canImport 的「未验证条目」判定使用。
    static func supports(_ type: String?) -> Bool {
        guard let type, !type.isEmpty else { return false }
        return factoryFor(type) != nil
    }

    private struct Row {
        let type: String?
        let attempt: ParserAttemptSnapshot
        let result: [JwCourse]
    }

    /// 兜底：type 为空时跑全部候选，按 confidence 裁决。
    /// 返回 (best, attempts) — best 是 [JwCourse]，attempts 给 T9 诊断用。
    ///
    /// 性能注意：所有 parser 都会被实例化并 generateCourseList 一次（含 0 课情形）。
    /// 单测应控制 fixture 大小（< 50KB）以保持测试快速。
    static func selectBest(_ html: String, declaredType: String? = nil) -> ([JwCourse], [ParserAttemptSnapshot]) {
        return selectBest(html, declaredType: declaredType, school: nil)
    }

    /// ← JwParserRegistry.kt selectBest(html, declaredType, school): school 非空且命中
    /// hhuParser 特判时，直接用河海解析器结果，不进入通用候选裁决（避免被其它 QZ/URP 变体抢位）。
    static func selectBest(_ html: String, declaredType: String?, school: JwSchoolInfo?) -> ([JwCourse], [ParserAttemptSnapshot]) {
        if let hhu = hhuParser(declaredType, html, school) {
            let courses = (try? hhu.generateCourseList()) ?? []
            let attempt = ParserAttemptSnapshot(
                parserName: "JwHhuTimetableParser",
                type: declaredType ?? JwProtocol.TYPE_URP,
                courseCount: courses.count,
                confidence: hhu.confidenceValue,
                matchedFeatures: hhu.matchedFeatureList,
                exception: nil)
            return (courses, [attempt])
        }
        var attempts: [ParserAttemptSnapshot] = []
        var candidates = allCandidates(html)
        if let declaredType, !candidates.contains(where: { $0.0 == declaredType }), let factory = factoryFor(declaredType) { candidates.append((declaredType, factory(html))) }

        var results: [Row] = []
        for (type, parser) in candidates {
            let conf = parser.protocolConfidence
            let matched = parser.protocolMatchedFeatures
            let count: Int
            let result: [JwCourse]
            let exMsg: String?
            do {
                let r = try parser.generateCourseList()
                count = r.count
                result = r
                exMsg = nil
            } catch let e as JwParseError {
                // 缺表等已分类异常: 保留首个 attempt 的语义标记 (NO_TABLE_CONTAINER_MARKER 等)
                count = 0
                result = []
                exMsg = e.attempts.first?.exception ?? JwParseError.NO_TABLE_CONTAINER_MARKER
            } catch {
                count = 0
                result = []
                exMsg = "\(Swift.type(of: error)): \(error.localizedDescription.prefix(60))"
            }
            let attempt = ParserAttemptSnapshot(
                parserName: nameForDiag(parser),
                type: type,
                courseCount: count,
                confidence: conf,
                matchedFeatures: matched,
                exception: exMsg)
            attempts.append(attempt)
            results.append(Row(type: type, attempt: attempt, result: result))
        }

        // 裁决规则（按优先级降序）：
        //   1. declaredType 已知且该 parser 解析出 >0 课 → 强制使用（用户选校信号 > 通用 confidence）
        //      declaredType 对应 parser 0 课 → 回退通用规则，不让"选错协议"变成永远 0 课死路
        //   2. 有 confidence >= 80 且 >0 课的候选 → 取 confidence 最高
        //   3. 其余 → courseCount 最大；并列时 confidence 高者先，再并列按 TYPE_PRIORITY 升序
        //   4. 全 0 课 → 空列表 + 全部 attempts
        let bestResult: [JwCourse]
        if let declaredType = declaredType, !declaredType.trimmingCharacters(in: .whitespaces).isEmpty {
            let declaredResult = results.first { $0.type == declaredType }?.result ?? []
            bestResult = declaredResult.isEmpty ? generalAdjudication(results) : declaredResult
        } else {
            bestResult = generalAdjudication(results)
        }

        return (bestResult, attempts)
    }

    /// 通用裁决（declaredType 为空，或 declaredType 对应 parser 0 课时的回退分支）
    private static func generalAdjudication(_ results: [Row]) -> [JwCourse] {
        let highConf = results.filter { $0.attempt.confidence >= 80 && !$0.result.isEmpty }
        if let best = highConf.max(by: { $0.attempt.confidence < $1.attempt.confidence }) {
            return best.result
        }
        let priorityOf: (String?) -> Int = { t in TYPE_PRIORITY.first { $0.0 == t }?.1 ?? 999 }
        let nonEmpty = results.filter { !$0.result.isEmpty }
        if nonEmpty.isEmpty { return [] }
        return nonEmpty.max { a, b in
            if a.result.count != b.result.count { return a.result.count < b.result.count }
            if a.attempt.confidence != b.attempt.confidence { return a.attempt.confidence < b.attempt.confidence }
            return priorityOf(a.type) > priorityOf(b.type)
        }?.result ?? []
    }

    /// T8 辅助：把 JwParser 名字格式化（含 JwOldZfParser.type=0/1、HNUST 的 oldQzType 等）
    static func nameForDiag(_ parser: JwParser) -> String {
        let cls = String(describing: Swift.type(of: parser))
        if let zf = parser as? JwOldZfParser { return "\(cls)(type=\(zf.oldType))" }
        if let hn = parser as? JwHnustParser { return "\(cls)(oldQzType=\(hn.oldQzType))" }
        return cls
    }
}
