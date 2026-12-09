import Foundation
import SwiftData

@Model
final class HealthMember {
    var id: UUID = UUID()
    var name: String = ""
    var relation: String = "本人"
    var gender: String = ""
    var birthYear: Int? = nil
    var bloodType: String = ""
    var allergies: String = ""
    var chronicConditions: String = ""
    var medicalCardNumber: String = ""
    var createdAt: Date = Date()
    @Relationship(deleteRule: .nullify, inverse: \HealthEpisode.member)
    var episodes: [HealthEpisode]? = []

    var episodeList: [HealthEpisode] { episodes ?? [] }

    init(
        name: String,
        relation: String = "本人",
        gender: String = "",
        birthYear: Int? = nil,
        bloodType: String = "",
        allergies: String = "",
        chronicConditions: String = "",
        medicalCardNumber: String = ""
    ) {
        self.name = name
        self.relation = relation
        self.gender = gender
        self.birthYear = birthYear
        self.bloodType = bloodType
        self.allergies = allergies
        self.chronicConditions = chronicConditions
        self.medicalCardNumber = medicalCardNumber
    }

    var ageText: String? {
        guard let birthYear, birthYear > 1900 else { return nil }
        let currentYear = Calendar.current.component(.year, from: Date())
        return "\(max(0, currentYear - birthYear))岁"
    }
}

enum HealthEpisodeCategory: String, Codable, CaseIterable, Identifiable {
    case acute = "急性/单次"
    case chronic = "慢性病"
    case checkup = "体检/疫苗"
    case other = "其他"

    var id: String { rawValue }
}

@Model
final class HealthEpisode {
    var id: UUID = UUID()
    var name: String = ""
    var categoryRaw: String = HealthEpisodeCategory.acute.rawValue
    var notes: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var archived: Bool = false
    var member: HealthMember?
    @Relationship(deleteRule: .cascade, inverse: \HealthDocument.episode)
    var documents: [HealthDocument]? = []

    var documentList: [HealthDocument] { documents ?? [] }

    init(name: String, member: HealthMember? = nil, category: HealthEpisodeCategory = .acute, notes: String = "") {
        self.name = name
        self.member = member
        self.categoryRaw = category.rawValue
        self.notes = notes
    }

    var category: HealthEpisodeCategory {
        get { HealthEpisodeCategory(rawValue: categoryRaw) ?? .acute }
        set { categoryRaw = newValue.rawValue }
    }

    var latestVisitDate: Date {
        documentList.map(\.date).max() ?? updatedAt
    }
}

enum HealthDocumentKind: String, Codable, CaseIterable, Identifiable {
    case record = "病历"
    case prescription = "药方"
    case labReport = "化验单"
    case examReport = "检查报告"
    case invoice = "费用发票"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .record: return "doc.text"
        case .prescription: return "pills"
        case .labReport: return "testtube.2"
        case .examReport: return "waveform.path.ecg"
        case .invoice: return "yensign.circle"
        }
    }

    var defaultTitle: String {
        switch self {
        case .record: return "门诊病历"
        case .prescription: return "门诊药方"
        case .labReport: return "检验化验单"
        case .examReport: return "检查报告"
        case .invoice: return "医疗收费发票"
        }
    }

    static func infer(from text: String) -> HealthDocumentKind {
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized.contains("化验") || normalized.contains("检验") || normalized.contains("血常规") || normalized.contains("生化") {
            return .labReport
        }
        if normalized.contains("检查报告") || normalized.contains("影像报告") || normalized.contains("超声报告") || normalized.contains("CT") || normalized.contains("B超") || normalized.contains("核磁") || normalized.contains("心电图") {
            return .examReport
        }
        if normalized.contains("发票") || normalized.contains("收费票据") || normalized.contains("结算单") || normalized.contains("费用清单") {
            return .invoice
        }
        // 明确写着病历/出院记录的，即使正文包含用药处理，也归为病历
        if normalized.contains("门诊病历") || normalized.contains("住院病历") || normalized.contains("急诊病历") || normalized.contains("出院记录") || normalized.contains("病历") {
            return .record
        }
        if normalized.contains("处方") || normalized.contains("药方") || normalized.contains("底方") || normalized.contains("取药") {
            return .prescription
        }
        return .record
    }
}

struct MedicationEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var dose = ""
    var instructions = ""
    var frequency = 0
    var days = 0
    var confirmed = false
    var startDate = Date()
    /// Minutes after local midnight, explicitly confirmed by the user.
    var times: [Int] = []
    var reminderEnabled = false
    /// Optional notification coverage limit, separate from the physician's full course.
    var reminderThrough: Date? = nil

    var courseEnd: Date {
        Calendar.current.date(byAdding: .day, value: max(0, days - 1), to: Calendar.current.startOfDay(for: startDate)) ?? startDate
    }

    var isComplete: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !dose.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (1...6).contains(frequency) && (1...365).contains(days) && confirmed
    }
    var summary: String {
        let components = [dose.isEmpty ? nil : "每次 \(dose)", frequency > 0 ? "每日 \(frequency) 次" : nil]
        return components.compactMap { $0 }.joined(separator: " · ")
    }
}

@Model
final class HealthDocument {
    var id: UUID = UUID()
    var title: String = ""
    var kindRaw: String = HealthDocumentKind.record.rawValue
    var date: Date = Date()
    var createdAt: Date = Date()
    var institution: String = ""
    var department: String = ""
    var doctorName: String = ""
    var diagnosis: String = ""
    var advice: String = ""
    var notes: String = ""
    var extractedText: String = ""
    var historical: Bool = false
    var recognizedByAI: Bool = false
    @Attribute(.externalStorage) var images: [Data] = []
    var medicationData: Data = Data()
    var episode: HealthEpisode?

    var kind: HealthDocumentKind {
        get { HealthDocumentKind(rawValue: kindRaw) ?? .record }
        set { kindRaw = newValue.rawValue }
    }
    var medications: [MedicationEntry] {
        get { (try? JSONDecoder().decode([MedicationEntry].self, from: medicationData)) ?? [] }
        set { medicationData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
    init(title: String, kind: HealthDocumentKind, episode: HealthEpisode? = nil) {
        self.title = title
        self.kindRaw = kind.rawValue
        self.episode = episode
    }
}
