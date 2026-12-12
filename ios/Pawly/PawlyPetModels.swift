import Foundation

struct PawlyPet: Identifiable, Hashable {
    var id: String
    var name: String
    var breed: String
    var age: String
    var description: String
    var photoURL: String
    var species: String
    var ownerUID: String? = nil
    var isShared: Bool = false
}
struct PawlyPassportEntry: Identifiable {
    var id: String
    var type: String
    var title: String
    var detail: String
    var date: String
    var product: String = ""
    var dose: String = ""
    var frequency: String = ""
    var clinic: String = ""
    var nextDoseDate: String = ""
    var status: String = "REALIZADO"
    var reminderEnabled: Bool = false
    var reminderTime: String = "09:00"
    var createdAtOrder: Int = 0
}
struct PawlyCareTask: Identifiable {
    var id: String
    var title: String
    var responsible: String
    var frequency: String
    var completed: Bool
    var dose: String = ""
    var time: String = ""
    var completedOn: String = ""
    var action: String = "Otro"
    var daysOfWeek: [Int]? = nil
    var startDay: String = ""

    func isDue(on date: Date, calendar: Calendar) -> Bool {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let anchor = formatter.date(from: startDay)
        let day = calendar.startOfDay(for: date)
        if let anchor, day < anchor { return false }
        switch frequency {
        case "Diaria", "Diario": return true
        case "Semanal":
            guard let daysOfWeek, !daysOfWeek.isEmpty else { return calendar.isDateInToday(day) }
            return daysOfWeek.contains((calendar.component(.weekday, from: day) + 5) % 7 + 1)
        case "Puntual": return formatter
            .string(from: day) ==
            (completed ? completedOn : startDay.isEmpty ? formatter.string(from: Date()) : startDay)
        case "Mensual", "Cada 3 meses", "Cada 6 meses", "Anual":
            guard let base = anchor ?? formatter.date(from: completedOn) else { return calendar.isDateInToday(day) }
            let interval = frequency == "Anual" ? 12 : frequency == "Cada 6 meses" ? 6 : frequency == "Cada 3 meses" ?
                3 : 1
            guard let first = calendar.dateInterval(of: .month, for: base)?.start, let last = calendar.dateInterval(
                      of: .month,
                      for: day
                  )?.start,
                  let months = calendar.dateComponents([.month], from: first, to: last).month, months >= 0,
                  months % interval == 0,
                  let occurrence = calendar.date(byAdding: .month, value: months, to: base) else { return false }
            return calendar.isDate(occurrence, inSameDayAs: day)
        default: return calendar.isDateInToday(day)
        }
    }
}
struct PawlyDiaryEntry: Identifiable {
    var id: String
    var text: String
    var title: String
    var category: String
    var photos: [String]
    var date: Date?
    var position: Int
    var updatedAt: Date?
    var mediaOrder: [Int] = []
    var videoURLs: [String] = []
}
struct PawlyCareLogEntry: Identifiable {
    var id: String
    var taskTitle: String
    var action: String
    var actorUID: String
    var actorName: String
    var occurredAt: Date?
    var note: String
    var distanceKm: Double?
    var mapURL: String
    var description: String
    var walker: String
    var photoURLs: [String]
    var videoURL = ""
}
struct PawlyPetInvitation: Identifiable {
    var id: String
    var sharedPetID: String
    var petName: String
    var ownerName: String
    var ownerUID: String
    var role: String
}

enum PawlyStoreError: LocalizedError {
    case notSignedIn, invalidPetName, invalidEntry, invalidTask, invalidDiary, diaryLimit, verifyEmail, noSharedAccess,
         invalidUsername, invalidInvitee, alreadyMember, invitationPending, petNotFound, tooManyLegacyCareRecords,
         sharedPetCannotDelete
    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Inicia sesión para continuar."
        case .invalidPetName: return "El nombre de la mascota es obligatorio y no puede superar 40 caracteres."
        case .invalidEntry: return "Revisa los datos del registro sanitario."
        case .invalidTask: return "Revisa los datos de la rutina."
        case .invalidDiary: return "El recuerdo debe tener entre 1 y 12 000 caracteres."
        case .diaryLimit: return "Has alcanzado el límite de 500 recuerdos."
        case .verifyEmail: return "Verifica tu correo electrónico para activar la sincronización del diario."
        case .noSharedAccess: return "No tienes acceso a este perfil compartido."
        case .petNotFound: return "No se ha encontrado el perfil de mascota que intentas editar."
        case .tooManyLegacyCareRecords: return "Hay demasiados registros antiguos para migrarlos en una sola operación. Se han conservado sin cambios; contacta con soporte."
        case .sharedPetCannotDelete: return "Esta mascota ya está compartida. Retira primero el acceso de las demás personas antes de eliminar el perfil."
        case .invalidUsername: return "Escribe un nombre de usuario válido (3–24 caracteres)."
        case .invalidInvitee: return "No se ha encontrado ese usuario o no puedes invitarte a ti mismo."
        case .alreadyMember: return "Esta persona ya tiene acceso al perfil."
        case .invitationPending: return "Ya hay una invitación pendiente para esta persona."
        }
    }
}
