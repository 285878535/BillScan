import Foundation
import SwiftData

@Model
class Category: Identifiable {
    var id: UUID
    var name: String
    var iconName: String
    var createdAt: Date

    init(id: UUID = UUID(), name: String, iconName: String = "folder", createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.createdAt = createdAt
    }
}

@Model
class Member: Identifiable {
    var id: UUID
    var name: String
    var relation: String = "本人"
    var gender: String = ""
    var birthYear: Int? = nil
    var bloodType: String = ""
    var allergies: String = ""
    var chronicConditions: String = ""
    var medicalCardNumber: String = ""
    var createdAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        relation: String = "本人",
        gender: String = "",
        birthYear: Int? = nil,
        bloodType: String = "",
        allergies: String = "",
        chronicConditions: String = "",
        medicalCardNumber: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.relation = relation
        self.gender = gender
        self.birthYear = birthYear
        self.bloodType = bloodType
        self.allergies = allergies
        self.chronicConditions = chronicConditions
        self.medicalCardNumber = medicalCardNumber
        self.createdAt = createdAt
    }

    var ageText: String? {
        guard let birthYear, birthYear > 1900 else { return nil }
        let currentYear = Calendar.current.component(.year, from: Date())
        let age = max(0, currentYear - birthYear)
        return "\(age)岁"
    }
}

enum MedicalCaseStatus: String, CaseIterable, Codable, Identifiable {
    case active = "治疗中"
    case followUp = "长期随访"
    case recovered = "已痊愈"

    var id: String { rawValue }
}

enum MedicalCaseCategory: String, CaseIterable, Codable, Identifiable {
    case acute = "急性/单次"
    case chronic = "慢性病"
    case checkup = "体检/疫苗"
    case other = "其他"

    var id: String { rawValue }
}

enum MedicalVisitType: String, CaseIterable, Codable, Identifiable {
    case outpatient = "门诊"
    case followUp = "复诊"
    case emergency = "急诊"
    case inpatient = "住院"
    case online = "线上问诊"
    case checkup = "体检"

    var id: String { rawValue }
}

enum MedicalDocType: String, CaseIterable, Codable, Identifiable {
    case medicalRecord = "门诊病历"
    case prescription = "处方药方"
    case labReport = "检验化验单"
    case examReport = "检查报告"
    case invoice = "收费发票"
    case other = "其他单据"

    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .medicalRecord: return "doc.text.fill"
        case .prescription: return "pills.fill"
        case .labReport: return "testtube.2"
        case .examReport: return "waveform.path.ecg"
        case .invoice: return "yensign.circle.fill"
        case .other: return "doc.fill"
        }
    }

    static func infer(from raw: String) -> MedicalDocType {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("处方") || text.contains("药方") || text.contains("用药") {
            return .prescription
        }
        if text.contains("病历") || text.contains("诊断证明") || text.contains("出院") {
            return .medicalRecord
        }
        if text.contains("检验") || text.contains("化验") || text.contains("血常规") || text.contains("生化") {
            return .labReport
        }
        if text.contains("检查") || text.contains("CT") || text.contains("B超") || text.contains("超声") || text.contains("核磁") || text.contains("心电") || text.contains("影像") {
            return .examReport
        }
        if text.contains("发票") || text.contains("收费") || text.contains("费用") || text.contains("结算") {
            return .invoice
        }
        return .other
    }
}

struct PrescriptionItem: Identifiable, Codable, Equatable, Hashable {
    var id: UUID = UUID()
    var name: String
    var dosage: String = ""
    var duration: String = ""
    var notes: String = ""
}

@Model
class MedicalCase: Identifiable {
    var id: UUID
    var memberID: UUID?
    var title: String
    var categoryRaw: String = MedicalCaseCategory.acute.rawValue
    var statusRaw: String = MedicalCaseStatus.active.rawValue
    var notes: String = ""
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        memberID: UUID? = nil,
        title: String,
        category: MedicalCaseCategory = .acute,
        status: MedicalCaseStatus = .active,
        notes: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.memberID = memberID
        self.title = title
        self.categoryRaw = category.rawValue
        self.statusRaw = status.rawValue
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var status: MedicalCaseStatus {
        get { MedicalCaseStatus(rawValue: statusRaw) ?? .active }
        set { statusRaw = newValue.rawValue }
    }

    var category: MedicalCaseCategory {
        get { MedicalCaseCategory(rawValue: categoryRaw) ?? .acute }
        set { categoryRaw = newValue.rawValue }
    }
}

@Model
class MedicalVisit: Identifiable {
    var id: UUID
    var caseID: UUID?
    var memberID: UUID?
    var visitDate: Date
    var hospital: String
    var department: String
    var doctorName: String
    var visitTypeRaw: String = MedicalVisitType.outpatient.rawValue
    var diagnosis: String
    var advice: String
    var prescriptionsData: Data?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        caseID: UUID? = nil,
        memberID: UUID? = nil,
        visitDate: Date = Date(),
        hospital: String = "",
        department: String = "",
        doctorName: String = "",
        visitType: MedicalVisitType = .outpatient,
        diagnosis: String = "",
        advice: String = "",
        prescriptions: [PrescriptionItem] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.caseID = caseID
        self.memberID = memberID
        self.visitDate = visitDate
        self.hospital = hospital
        self.department = department
        self.doctorName = doctorName
        self.visitTypeRaw = visitType.rawValue
        self.diagnosis = diagnosis
        self.advice = advice
        self.prescriptionsData = try? JSONEncoder().encode(prescriptions)
        self.createdAt = createdAt
    }

    var visitType: MedicalVisitType {
        get { MedicalVisitType(rawValue: visitTypeRaw) ?? .outpatient }
        set { visitTypeRaw = newValue.rawValue }
    }

    var prescriptions: [PrescriptionItem] {
        get {
            guard let prescriptionsData,
                  let decoded = try? JSONDecoder().decode([PrescriptionItem].self, from: prescriptionsData) else {
                return []
            }
            return decoded
        }
        set {
            prescriptionsData = try? JSONEncoder().encode(newValue)
        }
    }
}

@Model
class Receipt: Identifiable {
    var id: UUID
    var type: ReceiptType
    var memberID: UUID?
    var caseID: UUID? = nil
    var visitID: UUID? = nil
    var medicalDocTypeRaw: String? = nil
    var patientName: String?
    var amount: Double?
    var date: Date
    var merchantName: String?
    var category: String
    var extractedText: String
    var additionalFields: [String: String]?
    var imageData: Data
    var createdAt: Date

    init(
        id: UUID = UUID(),
        type: ReceiptType,
        memberID: UUID? = nil,
        caseID: UUID? = nil,
        visitID: UUID? = nil,
        medicalDocType: MedicalDocType? = nil,
        patientName: String? = nil,
        amount: Double? = nil,
        date: Date = Date(),
        merchantName: String? = nil,
        category: String,
        extractedText: String,
        additionalFields: [String: String]? = [:],
        imageData: Data,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.type = type
        self.memberID = memberID
        self.caseID = caseID
        self.visitID = visitID
        self.medicalDocTypeRaw = medicalDocType?.rawValue
        self.patientName = patientName
        self.amount = amount
        self.date = date
        self.merchantName = merchantName
        self.category = category
        self.extractedText = extractedText
        self.additionalFields = additionalFields
        self.imageData = imageData
        self.createdAt = createdAt
    }

    var medicalDocType: MedicalDocType {
        get {
            if let raw = medicalDocTypeRaw, let matched = MedicalDocType(rawValue: raw) {
                return matched
            }
            if let field = additionalFields?["单据类型"], !field.isEmpty {
                return MedicalDocType.infer(from: field)
            }
            return .labReport
        }
        set {
            medicalDocTypeRaw = newValue.rawValue
        }
    }
}

extension Receipt {
    /// 列表和详情的展示标题：优先用能区分单据的具体信息，而不是笼统的类型名。
    var displayTitle: String {
        let fields = additionalFields ?? [:]
        switch type {
        case .medical:
            let name = patientName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let detail = (fields["临床诊断"] ?? fields["科室"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, !detail.isEmpty {
                return "\(name) · \(detail)"
            }
            if !detail.isEmpty {
                return detail
            }
            if !name.isEmpty {
                return name
            }
            return merchantName ?? type.rawValue
        case .shopping, .food, .transport, .other:
            if let merchant = merchantName?.trimmingCharacters(in: .whitespacesAndNewlines), !merchant.isEmpty {
                return merchant
            }
            return type.rawValue
        }
    }

    /// 列表的副标题：医疗显示医院，其他显示票据类型（标题已被商家名占用）；与标题重复时返回空。
    var displaySubtitle: String {
        let subtitle: String
        if type == .medical, let hospital = merchantName?.trimmingCharacters(in: .whitespacesAndNewlines), !hospital.isEmpty {
            subtitle = hospital
        } else {
            subtitle = type.rawValue
        }
        return subtitle == displayTitle ? "" : subtitle
    }
}

enum ReceiptType: String, Codable, CaseIterable {
    case medical = "医疗检验单"
    case shopping = "购物小票"
    case food = "餐饮发票"
    case transport = "交通票据"
    case other = "其他票据"
}
