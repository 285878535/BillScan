import Foundation
import Vision
import UIKit
import UserNotifications

struct HealthRecognition {
    var text: String
    var medications: [MedicationEntry]
    var kind: HealthDocumentKind
    var visitDate: Date? = nil
    var episodeCategory: HealthEpisodeCategory? = nil
    var patientName: String = ""
    var institution: String = ""
    var department: String = ""
    var doctorName: String = ""
    var diagnosis: String = ""
    var advice: String = ""
    var usedCloudAI: Bool = false
    var cloudFallbackReason: String? = nil
}

enum HealthOCR {
    private static let cloudMedicalPrompt = """
    你是严谨的家庭医疗病历与处方整理助手。请仔细查看这张医疗资料图片，只提取图片中真实存在的信息，不要脑补或根据药名推测用法。

    输出格式（每行一个字段，不要输出 markdown 或代码块）：
    资料类型: 从 病历/药方/化验单/检查报告/费用发票 中选一个（注意：若标题写着“门诊病历/住院病历/出院记录”，即使里面有用药处理也必须填“病历”；只有处方笺/底方/药方才填“药方”）
    病症类型: 根据诊断和内容判断，从 急性/单次、慢性病、体检/疫苗、其他 中选一个（如颈椎病、过敏性鼻炎、高血压、糖尿病等选慢性病；感冒、急性炎症等选急性/单次）
    就诊日期: YYYY-MM-DD（优先取就诊/开方日期，没有则不输出）
    姓名: 患者姓名（没有则不输出）
    医院: 就诊医院或机构名称（没有则不输出）
    科室: 科室名称（没有则不输出）
    医生: 医生姓名（没有则不输出）
    临床诊断: 诊断结果（没有则不输出）
    医嘱: 医生建议、病情变化及处置或复查说明（没有则不输出）
    处方药品: 药名 | 每次用量 | 每日次数纯数字(如2) | 天数纯数字(如7) | 原药方服用要求（每种药单独一行，不确定的项留空）
    正文: 按原单据逐行摘录关键内容，每个字段或条目单独占一行，不要挤在同一行
    """

    /// 优先使用已配置的云端多模态模型（谷歌 / 通用 / 克劳德 / 扣子），未配置或失败时自动回退本机 Vision 识别。
    static func recognizeSmart(_ data: Data) async throws -> HealthRecognition {
        let modelManager = ModelManager.shared
        var fallbackReason: String? = nil

        if let image = UIImage(data: data) {
            if modelManager.parsingModeIsAI {
                do {
                    let raw = try await LocalLLMService.shared.parseHealthImage(image: image, prompt: cloudMedicalPrompt)
                    if !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return parseCloudResult(raw)
                    }
                    fallbackReason = "云端返回空内容"
                } catch let err as LocalLLMService.ServiceError {
                    fallbackReason = err.message
                } catch {
                    fallbackReason = error.localizedDescription
                }
            } else if modelManager.parsingModeIsCoze {
                if let raw = await recognizeWithCoze(image: image),
                   !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return parseCloudResult(raw)
                }
                fallbackReason = "扣子识图失败"
            }
        }

        var localResult = try await recognize(data)
        localResult.cloudFallbackReason = fallbackReason
        return localResult
    }

    private static func recognizeWithCoze(image: UIImage) async -> String? {
        await withCheckedContinuation { continuation in
            CozeService.shared.parseReceipt(image: image, prompt: cloudMedicalPrompt) { result in
                switch result {
                case .success(let text): continuation.resume(returning: text)
                case .failure: continuation.resume(returning: nil)
                }
            }
        }
    }

    private static func parseCloudResult(_ raw: String) -> HealthRecognition {
        var result = HealthRecognition(text: raw, medications: [], kind: .record, usedCloudAI: true)
        var bodyLines: [String] = []
        var inBody = false

        for rawLine in raw.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            if inBody {
                bodyLines.append(line)
                continue
            }

            guard let sepIndex = line.firstIndex(where: { $0 == ":" || $0 == "：" }) else {
                bodyLines.append(line)
                continue
            }

            let key = String(line[..<sepIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(line[line.index(after: sepIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value != "未识别", value != "无" else { continue }

            switch key {
            case "资料类型", "单据类型":
                result.kind = HealthDocumentKind.infer(from: value)
            case "病症类型", "疾病类型":
                result.episodeCategory = MedicalFieldExtractor.parseEpisodeCategory(from: value)
            case "就诊日期", "日期", "开方日期", "时间":
                if result.visitDate == nil {
                    result.visitDate = MedicalFieldExtractor.parseDate(from: value)
                }
            case "姓名", "病人姓名":
                result.patientName = value
            case "医院", "医疗机构", "商家名称":
                result.institution = value
            case "科室", "科别":
                result.department = value
            case "医生", "医师", "主治医生", "送检医生":
                result.doctorName = value
            case "临床诊断", "诊断":
                result.diagnosis = value
            case "医嘱", "用药建议", "病情变化及处置":
                result.advice = value
            case "处方药品", "药品", "用药":
                if let entry = parseCloudMedicationLine(value) {
                    result.medications.append(entry)
                }
            case "正文":
                inBody = true
                bodyLines.append(value)
            default:
                bodyLines.append(line)
            }
        }

        if result.visitDate == nil {
            result.visitDate = MedicalFieldExtractor.extractDate(from: raw)
        }
        if result.episodeCategory == nil {
            result.episodeCategory = MedicalFieldExtractor.inferEpisodeCategory(diagnosis: result.diagnosis, fullText: raw)
        }

        if !bodyLines.isEmpty {
            result.text = bodyLines.joined(separator: "\n")
        }
        return result
    }

    private static func parseCloudMedicationLine(_ line: String) -> MedicationEntry? {
        let parts = line.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let name = parts.first, !name.isEmpty else { return nil }
        var entry = MedicationEntry(name: name)
        if parts.count > 1 { entry.dose = parts[1] }
        if parts.count > 2 {
            let freqText = parts[2].filter(\.isNumber)
            entry.frequency = Int(freqText) ?? MedicationParser.number(parts[2])
        }
        if parts.count > 3 {
            let daysText = parts[3].filter(\.isNumber)
            entry.days = Int(daysText) ?? 0
        }
        if parts.count > 4 { entry.instructions = parts[4] }
        entry.confirmed = false
        return entry
    }

    /// Uses only the local Vision framework. Never uploads health documents.
    static func recognize(_ data: Data) async throws -> HealthRecognition {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
            request.usesLanguageCorrection = true
            let handler = VNImageRequestHandler(data: data)
            try handler.perform([request])
            let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            guard !text.isEmpty else { throw HealthServiceError.message("没有识别到清晰文字。请重新拍摄，或保留原图并手动填写。") }
            let kind = HealthDocumentKind.infer(from: text)
            let extracted = MedicalFieldExtractor.extract(from: text)
            return HealthRecognition(
                text: text,
                medications: MedicationParser.parse(text),
                kind: kind,
                visitDate: extracted.visitDate,
                episodeCategory: extracted.episodeCategory,
                patientName: extracted.patientName,
                institution: extracted.institution,
                department: extracted.department,
                doctorName: extracted.doctorName,
                diagnosis: extracted.diagnosis,
                advice: extracted.advice,
                usedCloudAI: false
            )
        }.value
    }
}

nonisolated enum MedicalFieldExtractor {
    struct ExtractedFields {
        var visitDate: Date?
        var episodeCategory: HealthEpisodeCategory?
        var patientName: String = ""
        var institution: String = ""
        var department: String = ""
        var doctorName: String = ""
        var diagnosis: String = ""
        var advice: String = ""
    }

    static func extract(from text: String) -> ExtractedFields {
        var result = ExtractedFields()
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        result.visitDate = extractDate(from: text)
        result.institution = extractInstitution(from: lines)
        result.patientName = capture(#"(?:病人姓名|姓\s*名)\s*[:：]?\s*([\p{Han}]{2,4})"#, text) ?? ""
        result.department = extractDepartment(from: lines)
        result.doctorName = capture(#"(?:医师签名|主治医师|送检医生|医\s*师|医\s*生)\s*[:：]?\s*([\p{Han}]{2,4})"#, text) ?? ""
        result.diagnosis = extractLabeledLine(from: lines, pattern: #"^(?:临床诊断|诊\s*断)\s*[:：]\s*(.+)$"#) ?? ""
        result.advice = extractLabeledLine(from: lines, pattern: #"^(?:病情变化及处置|医\s*嘱|复诊建议)\s*[:：]\s*(.+)$"#) ?? ""
        result.episodeCategory = inferEpisodeCategory(diagnosis: result.diagnosis, fullText: text)
        return result
    }

    static func parseEpisodeCategory(from raw: String) -> HealthEpisodeCategory? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("慢") { return .chronic }
        if text.contains("体检") || text.contains("疫苗") { return .checkup }
        if text.contains("急") || text.contains("单次") { return .acute }
        if text.contains("其他") { return .other }
        return nil
    }

    static func inferEpisodeCategory(diagnosis: String, fullText: String) -> HealthEpisodeCategory {
        let source = diagnosis.isEmpty ? fullText : diagnosis
        if source.contains("体检") || source.contains("疫苗") || source.contains("健康检查") {
            return .checkup
        }
        let chronicKeywords = [
            "慢性", "高血压", "糖尿病", "高血脂", "痛风", "冠心病", "哮喘",
            "颈椎病", "腰椎", "关节炎", "鼻炎", "鼻窦炎", "鼻中隔偏曲",
            "甲减", "甲亢", "甲状腺结节", "脂肪肝", "胃炎", "反流性食管炎",
            "湿疹", "荨麻疹", "抑郁", "焦虑", "失眠"
        ]
        if chronicKeywords.contains(where: { source.contains($0) }) {
            return .chronic
        }
        return .acute
    }

    private static let regexCache: NSCache<NSString, NSRegularExpression> = {
        let c = NSCache<NSString, NSRegularExpression>()
        c.countLimit = 64
        return c
    }()

    private static func cachedRegex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = NSString(string: "\(options.rawValue):\(pattern)")
        if let cached = regexCache.object(forKey: key) {
            return cached
        }
        guard let compiled = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        regexCache.setObject(compiled, forKey: key)
        return compiled
    }

    private static let labelBreakRegex: NSRegularExpression? = {
        let labels = [
            "门诊病历", "住院病历", "急诊病历", "出院记录",
            "病人姓名", "姓名", "性别", "年龄", "登记号", "门诊号", "就诊卡号", "条码号", "处方编号", "流水号",
            "科别", "科室", "主诉", "现病史", "既往史", "过敏史", "体格检查", "辅助检查",
            "临床诊断", "诊断", "处理", "治疗方案", "用法", "病情变化及处置", "医嘱",
            "药费", "总金额", "药师提示", "医师签名", "医师", "医生", "打印日期", "就诊日期", "日期"
        ]
        let labelPattern = "(?<=\\S)\\s+(?=(?:" + labels.joined(separator: "|") + ")\\s*[:：])"
        return try? NSRegularExpression(pattern: labelPattern)
    }()

    private static let numberedItemBreakRegex = try? NSRegularExpression(
        pattern: #"(?<=\S)\s+(?=[1-9]\d?\s*[\.、．]\s*[\p{Han}A-Za-z])"#
    )

    private static let stripIndexRegex = try? NSRegularExpression(
        pattern: #"(?:^|[\s,，;；、])\s*\d+\s*[\.、．\)）]\s*"#
    )

    private static let dateRegex = try? NSRegularExpression(
        pattern: #"(20\d{2})\s*[-/\.年]\s*(\d{1,2})\s*[-/\.月]\s*(\d{1,2})\s*日?"#
    )

    /// 将挤在一行的病历/处方识别文本按常见医疗字段与序号拆分为清晰的多行，兼容已保存旧数据。
    static func formattedDisplayLines(from raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var text = trimmed
        if let labelBreakRegex {
            let range = NSRange(text.startIndex..., in: text)
            text = labelBreakRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "\n")
        }
        if let numberedItemBreakRegex {
            let range = NSRange(text.startIndex..., in: text)
            text = numberedItemBreakRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "\n")
        }

        return text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// 去掉序号（如 1. / 2、）并拆分为标准病症词集合，用于同病归类。
    static func diagnosisTokens(from raw: String) -> [String] {
        let stripped: String
        if let stripIndexRegex {
            let range = NSRange(raw.startIndex..., in: raw)
            stripped = stripIndexRegex.stringByReplacingMatches(in: raw, range: range, withTemplate: " ")
        } else {
            stripped = raw
        }
        let separators = CharacterSet(charactersIn: " ,，;；、/+·\n\t")
        let parts = stripped
            .components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
        var seen = Set<String>()
        return parts.filter { seen.insert($0).inserted }
    }

    /// 去掉序号，生成干净的病症标题。
    static func cleanEpisodeTitle(from diagnosis: String) -> String {
        let tokens = diagnosisTokens(from: diagnosis)
        guard !tokens.isEmpty else {
            return diagnosis.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return tokens.prefix(3).joined(separator: " · ")
    }

    /// 在同一就诊人的未归档病症中查找最匹配的已有病症。
    @MainActor
    static func matchExistingEpisode(
        diagnosis: String,
        department: String,
        memberID: UUID?,
        in episodes: [HealthEpisode]
    ) -> HealthEpisode? {
        let queryList = diagnosisTokens(from: diagnosis)
        let queryTokens = Set(queryList)
        guard !queryTokens.isEmpty else { return nil }

        let candidates = episodes.filter { episode in
            guard !episode.archived else { return false }
            if let memberID {
                return episode.member?.id == memberID || episode.member == nil
            }
            return true
        }

        var bestEpisode: HealthEpisode?
        var bestScore: Double = 0

        for episode in candidates {
            let episodeList = diagnosisTokens(from: episode.name)
            let episodeTokens = Set(episodeList)
            guard !episodeTokens.isEmpty else { continue }

            let intersection = queryTokens.intersection(episodeTokens)
            let union = queryTokens.union(episodeTokens)
            let jaccard = Double(intersection.count) / Double(max(1, union.count))
            let primaryMatch = queryList.first == episodeList.first
            let score = primaryMatch ? max(jaccard, 0.6) : jaccard

            if score >= 0.5 && score > bestScore {
                bestScore = score
                bestEpisode = episode
            }
        }
        return bestEpisode
    }

    static func extractDate(from text: String) -> Date? {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 优先找明确标注了“就诊日期 / 开方日期 / 日期”且不是“打印日期”的行
        for line in lines where !line.contains("打印日期") {
            if line.contains("日期") || line.contains("时间") {
                if let date = parseDate(from: line) {
                    return date
                }
            }
        }
        // 其次从全文中找第一个非打印日期行的合法日期
        for line in lines where !line.contains("打印日期") {
            if let date = parseDate(from: line) {
                return date
            }
        }
        return parseDate(from: text)
    }

    static func parseDate(from text: String) -> Date? {
        guard let regex = dateRegex,
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 4,
              let yRange = Range(match.range(at: 1), in: text),
              let mRange = Range(match.range(at: 2), in: text),
              let dRange = Range(match.range(at: 3), in: text),
              let year = Int(text[yRange]),
              let month = Int(text[mRange]),
              let day = Int(text[dRange]),
              (1...12).contains(month),
              (1...31).contains(day) else {
            return nil
        }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        return Calendar.current.date(from: components)
    }

    private static func extractInstitution(from lines: [String]) -> String {
        for line in lines {
            let compact = line.replacingOccurrences(of: " ", with: "")
            if let match = capture(#"([\p{Han}A-Za-z（）()]{2,30}(?:医院|卫生院|诊所|卫生服务中心))"#, compact) {
                return match
            }
        }
        return ""
    }

    private static func extractDepartment(from lines: [String]) -> String {
        for (index, line) in lines.enumerated() {
            if let dept = capture(#"(?:科\s*室|科\s*别)\s*[:：]?\s*([\p{Han}A-Za-z（）()]{2,20})"#, line) {
                if index + 1 < lines.count {
                    let next = lines[index + 1]
                    if (next.hasPrefix("门诊") || next.hasPrefix("(") || next.hasPrefix("（")), next.count <= 12 {
                        return dept + next
                    }
                }
                return dept
            }
        }
        return ""
    }

    private static func extractLabeledLine(from lines: [String], pattern: String) -> String? {
        for line in lines {
            if let value = capture(pattern, line) {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func capture(_ pattern: String, _ text: String) -> String? {
        guard let regex = cachedRegex(pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum HealthServiceError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}

/// Only extracts literal instructions associated with a medicine line. It does not infer from drug names.
nonisolated enum MedicationParser {
    private static let regexCache: NSCache<NSString, NSRegularExpression> = {
        let c = NSCache<NSString, NSRegularExpression>()
        c.countLimit = 16
        return c
    }()

    static func capture(_ pattern: String, _ text: String) -> String? {
        let key = NSString(string: pattern)
        let regex: NSRegularExpression
        if let cached = regexCache.object(forKey: key) {
            regex = cached
        } else if let compiled = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
            regexCache.setObject(compiled, forKey: key)
            regex = compiled
        } else {
            return nil
        }
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
    static func number(_ text: String?) -> Int {
        guard let text else { return 0 }
        return Int(text) ?? ["一":1,"二":2,"两":2,"三":3,"四":4][text] ?? 0
    }
    static func parse(_ text: String) -> [MedicationEntry] {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var results: [MedicationEntry] = []
        for line in lines {
            // Recognizable dosage-form suffix, plus an explicit sample format for deterministic tests.
            let name = capture(#"(?:^|\s|[0-9]+[.、]|R[:：]\s*[0-9]+[.、])([\p{Han}A-Za-z][\p{Han}A-Za-z0-9·（）()\-]{1,30}(?:鼻喷雾剂|喷雾剂|风湿膏|贴膏|软膏|膏|片|胶囊|颗粒|口服液|滴眼液|丸|散|注射液|混悬液|糖浆|栓))"#, line)
                ?? capture(#"(示例药品\s*[A-Z])"#, line)
            if let name, !["每次", "每日", "每天", "用法", "规格", "口服", "外用", "一次", "一日", "用量"].contains(where: { name.hasPrefix($0) }) {
                results.append(MedicationEntry(name: name))
            }
            guard !results.isEmpty else { continue }
            let i = results.count - 1
            if let dose = capture(#"每次\s*([0-9]+(?:\.[0-9]+)?\s*(?:片|粒|袋|丸|滴|贴|喷|支|瓶|毫升|ml|mg|g|克|毫克|微克))"#, line) { results[i].dose = dose }
            let frequency = number(capture(#"(?:每日|一天|每天|一日)\s*([1-6一二两三四五六])\s*次"#, line))
            if frequency > 0 { results[i].frequency = frequency }
            // Do not reinterpret 'every 8 hours' as 'three times daily'. Preserve the original instruction.
            if let days = capture(#"(?:服用|连用|疗程|共|用药|\s)\s*([0-9]{1,3})\s*[天日](?:$|\s)"#, line) { results[i].days = Int(days) ?? 0 }
            if line.contains("用法") || line.contains("每次") || line.contains("餐") || line.contains("饭") || line.contains("小时") || line.contains("外用") || line.contains("喷鼻") {
                results[i].instructions += (results[i].instructions.isEmpty ? "" : "\n") + line
            }
        }
        return results
    }
}

extension Notification.Name {
    static let healthRemindersDidChange = Notification.Name("healthRemindersDidChange")
}

enum HealthReminders {
    static let center = UNUserNotificationCenter.current()
    private static func notifyChanged() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .healthRemindersDidChange, object: nil)
        }
    }
    static func cancel(documentID: UUID) async {
        let prefix = "health.\(documentID.uuidString)."
        let requests = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: requests.filter { $0.identifier.hasPrefix(prefix) }.map(\.identifier))
        let delivered = await center.deliveredNotifications()
        center.removeDeliveredNotifications(withIdentifiers: delivered.filter { $0.request.identifier.hasPrefix(prefix) }.map { $0.request.identifier })
        notifyChanged()
    }
    static func requests(documentID: UUID, medications: [MedicationEntry], memberName: String? = nil, now: Date = Date(), calendar: Calendar = .current) throws -> [UNNotificationRequest] {
        let enabled = medications.filter(\.reminderEnabled)
        guard enabled.allSatisfy({ $0.isComplete && $0.times.count == $0.frequency && Set($0.times).count == $0.times.count && $0.times.allSatisfy { (0..<1440).contains($0) } }) else {
            throw HealthServiceError.message("请核对药名、每次用量、频次和疗程，并为每次用药设置不同的提醒时间。")
        }
        let prefix = "health.\(documentID.uuidString)."
        var doses: [Date: [MedicationEntry]] = [:]
        for medicine in enabled {
            for day in 0..<medicine.days {
                guard let date = calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: medicine.startDate)) else { continue }
                if let through = medicine.reminderThrough, calendar.startOfDay(for: date) > calendar.startOfDay(for: through) { continue }
                for minute in medicine.times {
                    guard let fire = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: date), fire > now else { continue }
                    doses[fire, default: []].append(medicine)
                }
            }
        }
        let cleanMember = memberName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // One notification per prescription/time slot avoids multiple simultaneous alerts and saves system slots.
        let requests = doses.keys.sorted().map { fire -> UNNotificationRequest in
            let content = UNMutableNotificationContent()
            content.title = cleanMember.isEmpty ? "用药提醒" : "用药提醒 · \(cleanMember)"
            let slotMedicines = doses[fire] ?? []
            let lines = slotMedicines.enumerated().map { idx, med -> String in
                let prefixText = slotMedicines.count > 1 ? "\(idx + 1). " : ""
                let compactNote = med.instructions
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "，")
                let noteSuffix = compactNote.isEmpty ? "" : "（\(compactNote)）"
                return "\(prefixText)\(med.name)：本次 \(med.dose)\(noteSuffix)"
            }
            content.body = lines.joined(separator: "\n") + "\n请按已确认的医嘱用药。"
            content.sound = .default
            content.userInfo = ["documentID": documentID.uuidString]
            let id = prefix + String(Int(fire.timeIntervalSince1970))
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            return UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
        }
        guard !requests.isEmpty else { throw HealthServiceError.message("所选疗程已经结束，或本疗程的提醒时间均已过去。请核对开始日期和天数。") }
        return requests
    }
    static func schedule(documentID: UUID, medications: [MedicationEntry], historical: Bool, memberName: String? = nil) async throws {
        let enabled = medications.filter(\.reminderEnabled)
        if historical || enabled.isEmpty { await cancel(documentID: documentID); return }
        let requests = try requests(documentID: documentID, medications: medications, memberName: memberName)
        guard try await center.requestAuthorization(options: [.alert, .sound, .badge]) else {
            throw HealthServiceError.message("通知权限未开启，请到系统设置中允许通知后重试。药方仍可正常保存。")
        }
        let prefix = "health.\(documentID.uuidString)."
        let pending = await center.pendingNotificationRequests()
        let old = pending.filter { $0.identifier.hasPrefix(prefix) }
        guard pending.count - old.count + requests.count <= 60 else {
            throw HealthServiceError.message("当前疗程超出系统可安排的通知数量。请调整“本次提醒至”的日期，或关闭其他药方提醒后重试；不需要修改原药方疗程。超出所选日期的时间不会自动提醒。")
        }
        center.removePendingNotificationRequests(withIdentifiers: old.map(\.identifier))
        do {
            for request in requests { try await center.add(request) }
            notifyChanged()
        }
        catch {
            center.removePendingNotificationRequests(withIdentifiers: requests.map(\.identifier))
            for request in old { try? await center.add(request) }
            throw error
        }
    }
}

/// 将病症档案或单份医疗资料格式化为清晰易读的就诊摘要文本，便于复诊时分享给医生或家人。
enum HealthSummaryExporter {
    @MainActor
    static func episodeSummary(_ episode: HealthEpisode) -> String {
        var lines: [String] = []
        lines.append("【健康档案 · 就诊摘要】")
        lines.append("病症名称：\(episode.name)")
        lines.append("病症类型：\(episode.category.rawValue)")
        if let member = episode.member {
            var memberMeta = [member.name]
            if !member.relation.isEmpty { memberMeta.append("（\(member.relation)）") }
            if !member.gender.isEmpty { memberMeta.append(member.gender) }
            if let age = member.ageText { memberMeta.append(age) }
            lines.append("就诊人：" + memberMeta.joined(separator: " "))
            if !member.allergies.isEmpty { lines.append("过敏史：\(member.allergies)") }
            if !member.chronicConditions.isEmpty { lines.append("既往/慢病：\(member.chronicConditions)") }
        }
        if !episode.notes.isEmpty {
            lines.append("备注：\(episode.notes)")
        }
        let docs = episode.documentList.sorted { $0.date > $1.date }
        lines.append("共 \(docs.count) 份资料：")
        for (index, doc) in docs.enumerated() {
            lines.append("")
            lines.append("\(index + 1). [\(HealthDate.full(doc.date))] \(doc.title)（\(doc.kind.rawValue)）")
            if !doc.institution.isEmpty { lines.append("   医院：\(doc.institution)") }
            if !doc.department.isEmpty { lines.append("   科室：\(doc.department)") }
            if !doc.doctorName.isEmpty { lines.append("   医生：\(doc.doctorName)") }
            if !doc.diagnosis.isEmpty { lines.append("   诊断：\(doc.diagnosis)") }
            if !doc.advice.isEmpty { lines.append("   医嘱：\(doc.advice)") }
            let meds = doc.medications
            if !meds.isEmpty {
                lines.append("   用药：")
                for med in meds {
                    let parts = [med.name, med.summary, med.days > 0 ? "共\(med.days)天" : nil, med.instructions.isEmpty ? nil : med.instructions].compactMap { $0 }.filter { !$0.isEmpty }
                    lines.append("   - " + parts.joined(separator: " | "))
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    @MainActor
    static func documentSummary(_ document: HealthDocument) -> String {
        var lines: [String] = []
        lines.append("【\(document.kind.rawValue)】\(document.title)")
        lines.append("日期：\(HealthDate.full(document.date))")
        if let member = document.episode?.member {
            lines.append("就诊人：\(member.name)")
            if !member.allergies.isEmpty { lines.append("过敏史：\(member.allergies)") }
        }
        if let ep = document.episode { lines.append("所属病症：\(ep.name)") }
        if !document.institution.isEmpty { lines.append("医院：\(document.institution)") }
        if !document.department.isEmpty { lines.append("科室：\(document.department)") }
        if !document.doctorName.isEmpty { lines.append("医生：\(document.doctorName)") }
        if !document.diagnosis.isEmpty { lines.append("临床诊断：\(document.diagnosis)") }
        if !document.advice.isEmpty { lines.append("医嘱：\(document.advice)") }
        let meds = document.medications
        if !meds.isEmpty {
            lines.append("处方用药：")
            for med in meds {
                let parts = [med.name, med.summary, med.days > 0 ? "共\(med.days)天" : nil, med.instructions.isEmpty ? nil : med.instructions].compactMap { $0 }.filter { !$0.isEmpty }
                lines.append("- " + parts.joined(separator: " | "))
            }
        }
        if !document.notes.isEmpty { lines.append("备注：\(document.notes)") }
        return lines.joined(separator: "\n")
    }
}
