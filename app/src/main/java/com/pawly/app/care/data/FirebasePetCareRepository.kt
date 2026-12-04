package com.pawly.app.care.data

import com.google.firebase.firestore.SetOptions
import android.content.Context
import android.net.Uri
import com.google.firebase.auth.FirebaseAuth
import com.google.firebase.firestore.FieldValue
import com.google.firebase.firestore.FirebaseFirestore
import com.pawly.app.CloudinaryImageUploader
import com.pawly.app.care.model.CareTask
import com.pawly.app.care.domain.PetCareRepository
import com.pawly.app.care.model.PassportEntry
import com.pawly.app.care.model.CareLogEntry
import kotlinx.coroutines.tasks.await

/**
 * Cloud persistence for pet-care records.
 *
 * By default records stay private under users/{uid}. When sharedPetOwnerUid is
 * supplied, records live below sharedPets/{ownerUid}_{petId}; Firestore rules
 * then enforce the accepted member's owner/editor/reader role.
 */
class FirebasePetCareRepository(
    private val auth: FirebaseAuth = FirebaseAuth.getInstance(),
    private val db: FirebaseFirestore = FirebaseFirestore.getInstance(),
    private val sharedPetOwnerUid: String? = null
) : PetCareRepository {
    private fun uid(): String = auth.currentUser?.uid
        ?: error("Inicia sesión para sincronizar los datos de salud.")

    private fun sharedId(petId: String): String {
        val owner = requireNotNull(sharedPetOwnerUid)
        require(owner.isNotBlank() && petId.isNotBlank() && petId.length <= 100)
        return "${owner}_${petId}"
    }

    /** Creates the shared space for its owner or verifies that the current user is a member. */
    override suspend fun ensureSharedPet(petId: String, petName: String) {
        val owner = sharedPetOwnerUid
        if (owner == null) {
            // A previous Android build accidentally stored the owner's own records
            // in the shared-pet namespace. Copy them once to the private namespace.
            migrateLegacySharedRecords(petId)
            return
        }
        val id = sharedId(petId)
        if (uid() == owner) {
            SharedPetRepository(auth, db).ensureOwnedPet(petId, petName)
            migrateLegacyPrivateRecords(petId)
        } else {
            check(db.collection("sharedPets").document(id)
                .collection("members").document(uid()).get().await().exists()) {
                "No tienes acceso a este perfil compartido."
            }
        }
    }

    /**
     * Recover records written by the earlier implementation to the shared path
     * for the owner's own pet. Existing private records always take precedence.
     */
    private suspend fun migrateLegacySharedRecords(petId: String) {
        val currentUid = uid()
        val legacyRef = db.collection("sharedPets").document("${currentUid}_${petId}")
        val legacyPet = runCatching { legacyRef.get().await() }.getOrNull() ?: return
        if (!legacyPet.exists() || legacyPet.getString("ownerUid") != currentUid) return
        val member = runCatching {
            legacyRef.collection("members").document(currentUid).get().await()
        }.getOrNull() ?: return
        if (!member.exists()) return

        val privatePassport = passport(petId)
        if (privatePassport.limit(1).get().await().isEmpty) {
            val legacy = legacyRef.collection("passport").get().await()
            if (!legacy.isEmpty) {
                val batch = db.batch()
                legacy.documents.forEach { document ->
                    batch.set(privatePassport.document(document.id), document.data ?: emptyMap<String, Any>())
                }
                batch.commit().await()
            }
        }

        val privateTasks = tasks(petId)
        if (privateTasks.limit(1).get().await().isEmpty) {
            val legacy = legacyRef.collection("tasks").get().await()
            if (!legacy.isEmpty) {
                val batch = db.batch()
                legacy.documents.forEach { document ->
                    batch.set(privateTasks.document(document.id), document.data ?: emptyMap<String, Any>())
                }
                batch.commit().await()
            }
        }
    }

    /**
     * One-time, non-destructive migration from the previous owner-private paths.
     * Existing shared records always win; legacy documents are left untouched.
     */
    private suspend fun migrateLegacyPrivateRecords(petId: String) {
        val legacyRoot = db.collection("users").document(uid())
            .collection("petCare").document(petId)

        val sharedPassport = passport(petId)
        if (sharedPassport.limit(1).get().await().isEmpty) {
            val legacy = legacyRoot.collection("passport").get().await()
            if (!legacy.isEmpty) {
                val batch = db.batch()
                legacy.documents.forEach { document ->
                    batch.set(sharedPassport.document(document.id), document.data ?: emptyMap<String, Any>())
                }
                batch.commit().await()
            }
        }

        val sharedTasks = tasks(petId)
        if (sharedTasks.limit(1).get().await().isEmpty) {
            val legacy = legacyRoot.collection("tasks").get().await()
            if (!legacy.isEmpty) {
                val batch = db.batch()
                legacy.documents.forEach { document ->
                    batch.set(sharedTasks.document(document.id), document.data ?: emptyMap<String, Any>())
                }
                batch.commit().await()
            }
        }
    }

    override suspend fun canEditSharedPet(petId: String): Boolean {
        if (sharedPetOwnerUid == null) return true
        val member = db.collection("sharedPets").document(sharedId(petId))
            .collection("members").document(uid()).get().await()
        return member.getString("role") in setOf("owner", "editor")
    }

    private fun passport(petId: String) =
        if (sharedPetOwnerUid == null) {
            db.collection("users").document(uid()).collection("petCare").document(petId).collection("passport")
        } else {
            db.collection("sharedPets").document(sharedId(petId)).collection("passport")
        }

    private fun tasks(petId: String) =
        if (sharedPetOwnerUid == null) {
            db.collection("users").document(uid()).collection("petCare").document(petId).collection("tasks")
        } else {
            db.collection("sharedPets").document(sharedId(petId)).collection("tasks")
        }

    private fun careLogs(petId: String) =
        if (sharedPetOwnerUid == null) {
            db.collection("users").document(uid()).collection("petCare").document(petId).collection("careLogs")
        } else {
            db.collection("sharedPets").document(sharedId(petId)).collection("careLogs")
        }

    private fun passportData(entry: PassportEntry) = mapOf(
        "id" to entry.id, "type" to entry.type.trim().take(40),
        "title" to entry.title.trim(), "detail" to entry.detail.trim(), "date" to entry.date.trim(),
        "product" to entry.product.trim().take(120), "dose" to entry.dose.trim().take(120),
        "frequency" to entry.frequency.trim().take(120), "clinic" to entry.clinic.trim().take(120),
        "nextDoseDate" to entry.nextDoseDate.trim().take(10), "status" to entry.status,
        "reminderEnabled" to entry.reminderEnabled, "reminderTime" to entry.reminderTime.take(5)
    )

    private fun taskData(task: CareTask) = mapOf(
        "id" to task.id, "title" to task.title.trim(),
        "responsible" to task.responsible.trim(), "frequency" to task.frequency.trim(),
        "completed" to task.completed,
        "dose" to task.dose.trim().take(80),
        "time" to task.time.trim().take(5),
        "completedOn" to task.completedOn.trim().take(10),
        "action" to task.action,
        "daysOfWeek" to com.pawly.app.care.domain.CareTaskSchedule.normalizeDays(task.daysOfWeek)
    )

    override suspend fun savePassportEntry(petId: String, entry: PassportEntry) {
        require(petId.isNotBlank() && entry.id.isNotBlank())
        require(entry.title.isNotBlank() && entry.title.length <= 120)
        require(entry.detail.length <= 1200 && entry.date.length <= 40 && entry.type.length <= 40)
        require(entry.product.length <= 120 && entry.dose.length <= 120 && entry.frequency.length <= 120 && entry.clinic.length <= 120)
        require(entry.nextDoseDate.isBlank() || entry.nextDoseDate.matches(Regex("\\d{4}-\\d{2}-\\d{2}")))
        require(entry.status in com.pawly.app.care.model.PassportEntryStates.all)
        require(entry.reminderTime.matches(Regex("(?:[01]\\d|2[0-3]):[0-5]\\d")))
        val ref = passport(petId).document(entry.id)
        // Preserve the original creation order when an existing measurement is edited.
        val existingOrder = ref.get().await().getLong("createdAtOrder")
        val order = existingOrder ?: (System.currentTimeMillis() * 1_000_000L + (System.nanoTime() % 1_000_000L))
        ref.set(passportData(entry) + ("createdAtOrder" to order)).await()
    }

    override suspend fun savePassportEntries(petId: String, entries: List<PassportEntry>) {
        require(petId.isNotBlank() && entries.size <= 450)
        val batch = db.batch()
        val baseOrder = System.currentTimeMillis() * 1_000_000L
        entries.forEachIndexed { index, entry ->
            require(entry.id.isNotBlank() && entry.title.isNotBlank())
            require(entry.title.length <= 120 && entry.detail.length <= 1200)
            require(entry.date.length <= 40 && entry.type.length <= 40)
            require(entry.product.length <= 120 && entry.dose.length <= 120 && entry.frequency.length <= 120 && entry.clinic.length <= 120)
            require(entry.nextDoseDate.isBlank() || entry.nextDoseDate.matches(Regex("\\d{4}-\\d{2}-\\d{2}")))
            require(entry.status in com.pawly.app.care.model.PassportEntryStates.all)
            require(entry.reminderTime.matches(Regex("(?:[01]\\d|2[0-3]):[0-5]\\d")))
            batch.set(
                passport(petId).document(entry.id),
                passportData(entry) + ("createdAtOrder" to (baseOrder + index))
            )
        }
        if (entries.isNotEmpty()) batch.commit().await()
    }

    override suspend fun loadPassportEntries(petId: String): List<PassportEntry> =
        passport(petId).get().await().documents
            // A separate creation-order field is necessary because several
            // measurements can legitimately have the same calendar date.
            .sortedWith(
                compareBy<com.google.firebase.firestore.DocumentSnapshot> { it.getString("date").orEmpty() }
                    .thenBy { it.getLong("createdAtOrder") ?: 0L }
                    .thenBy { it.id }
            )
            .mapNotNull { doc ->
                val title = doc.getString("title") ?: return@mapNotNull null
                PassportEntry(
                    id = doc.id,
                    type = doc.getString("type").orEmpty(),
                    title = title,
                    detail = doc.getString("detail").orEmpty(),
                    date = doc.getString("date").orEmpty(),
                    product = doc.getString("product").orEmpty(),
                    dose = doc.getString("dose").orEmpty(),
                    frequency = doc.getString("frequency").orEmpty(),
                    clinic = doc.getString("clinic").orEmpty(),
                    nextDoseDate = doc.getString("nextDoseDate").orEmpty(),
                    status = doc.getString("status")?.takeIf { it in com.pawly.app.care.model.PassportEntryStates.all }
                        ?: com.pawly.app.care.model.PassportEntryStates.REALIZADO,
                    reminderEnabled = doc.getBoolean("reminderEnabled") ?: false,
                    reminderTime = doc.getString("reminderTime") ?: "09:00"
                )
            }

    /**
     * One-time, non-destructive migration for older passport records that were
     * saved before createdAtOrder existed. Prefer the device's persisted order
     * for same-day records; never rewrite records that already have an order.
     */
    suspend fun backfillPassportEntryOrder(petId: String, preferredLocalOrder: List<String>) {
        require(petId.isNotBlank())
        val documents = passport(petId).get().await().documents
        val missing = documents.filter { it.getLong("createdAtOrder") == null }
        if (missing.isEmpty()) return
        val localIndex = preferredLocalOrder.withIndex().associate { it.value to it.index }
        val orderedMissing = missing.sortedWith(
            compareBy<com.google.firebase.firestore.DocumentSnapshot> { it.getString("date").orEmpty() }
                .thenBy { localIndex[it.id] ?: Int.MAX_VALUE }
                .thenBy { it.id }
        )
        val batch = db.batch()
        // Legacy records predate the ordering field, so keep them before the
        // newer records that already have a positive creation-order value.
        orderedMissing.forEachIndexed { index, document ->
            batch.update(document.reference, "createdAtOrder", -1_000_000_000_000L + index)
        }
        batch.commit().await()
    }

    override suspend fun deletePassportEntry(petId: String, entryId: String) {
        require(petId.isNotBlank() && entryId.isNotBlank())
        passport(petId).document(entryId).delete().await()
    }

    override suspend fun saveCareTask(petId: String, task: CareTask) {
        require(petId.isNotBlank() && task.id.isNotBlank())
        require(task.title.isNotBlank() && task.title.length <= 120)
        require(task.responsible.length <= 80 && task.frequency.length <= 80)
        require(task.dose.length <= 80 && (task.time.isBlank() || task.time.matches(Regex("\\d{2}:\\d{2}"))))
        require(task.completedOn.length <= 10 && task.action in setOf("Paseo", "Comida", "Medicación", "Higiene", "Otro"))
        require(task.daysOfWeek.isEmpty() || task.frequency == "Semanal")
        require(task.daysOfWeek == com.pawly.app.care.domain.CareTaskSchedule.normalizeDays(task.daysOfWeek))
        tasks(petId).document(task.id).set(taskData(task), SetOptions.merge()).await()
    }

    override suspend fun saveCareTasks(petId: String, careTasks: List<CareTask>) {
        require(petId.isNotBlank() && careTasks.size <= 450)
        val batch = db.batch()
        careTasks.forEach { task ->
            require(task.id.isNotBlank() && task.title.isNotBlank())
            require(task.title.length <= 120 && task.responsible.length <= 80 && task.frequency.length <= 80)
            require(task.dose.length <= 80 && (task.time.isBlank() || task.time.matches(Regex("\\d{2}:\\d{2}"))))
            require(task.completedOn.length <= 10 && task.action in setOf("Paseo", "Comida", "Medicación", "Higiene", "Otro"))
            require(task.daysOfWeek.isEmpty() || task.frequency == "Semanal")
            require(task.daysOfWeek == com.pawly.app.care.domain.CareTaskSchedule.normalizeDays(task.daysOfWeek))
            batch.set(tasks(petId).document(task.id), taskData(task), SetOptions.merge())
        }
        if (careTasks.isNotEmpty()) batch.commit().await()
    }

    override suspend fun loadCareTasks(petId: String): List<CareTask> =
        tasks(petId).get().await().documents.mapNotNull { doc ->
            val title = doc.getString("title") ?: return@mapNotNull null
            CareTask(doc.id, title, doc.getString("responsible").orEmpty(),
                doc.getString("frequency").orEmpty(), doc.getBoolean("completed") ?: false,
                doc.getString("dose").orEmpty(), doc.getString("time").orEmpty(), doc.getString("completedOn").orEmpty(),
                doc.getString("action")?.takeIf { it in setOf("Paseo", "Comida", "Medicación", "Higiene", "Otro") } ?: "Otro",
                daysOfWeek = com.pawly.app.care.domain.CareTaskSchedule.normalizeDays(
                    (doc.get("daysOfWeek") as? List<*>)?.mapNotNull { (it as? Number)?.toInt() }.orEmpty()
                ))
        }

    suspend fun loadCareLogs(petId: String, limit: Long = 30): List<CareLogEntry> {
        require(petId.isNotBlank() && limit in 1..500)
        return careLogs(petId).orderBy("occurredAt", com.google.firebase.firestore.Query.Direction.DESCENDING)
            .limit(limit).get().await().documents.mapNotNull { doc ->
                val title = doc.getString("taskTitle") ?: return@mapNotNull null
                CareLogEntry(
                    id = doc.id, taskTitle = title, action = doc.getString("action").orEmpty(),
                    actorUid = doc.getString("actorUid").orEmpty(), actorName = doc.getString("actorName").orEmpty(),
                    occurredAt = doc.getTimestamp("occurredAt")?.toDate()?.time ?: 0L,
                    note = doc.getString("note").orEmpty(),
                    distanceKm = doc.getDouble("distanceKm"),
                    mapUrl = doc.getString("mapUrl").orEmpty(),
                    description = doc.getString("description").orEmpty(),
                    walker = doc.getString("walker").orEmpty(),
                    photoUrls = (doc.get("photoUrls") as? List<*>)?.filterIsInstance<String>().orEmpty()
                )
            }
    }

    suspend fun logCareAction(
        petId: String,
        taskTitle: String,
        action: String,
        note: String = "",
        distanceKm: Double? = null,
        mapUrl: String = "",
        description: String = "",
        walker: String = "",
        photoUrls: List<String> = emptyList()
    ): CareLogEntry {
        require(petId.isNotBlank() && taskTitle.isNotBlank() && taskTitle.length <= 120)
        require(action in setOf("Paseo", "Comida", "Medicación", "Higiene", "Otro"))
        require(note.length <= 500 && description.length <= 600 && walker.length <= 80)
        require(distanceKm == null || (distanceKm.isFinite() && distanceKm in 0.01..1000.0))
        require(mapUrl.length <= 2048 && (mapUrl.isBlank() || runCatching {
            val parsed = Uri.parse(mapUrl)
            parsed.scheme in setOf("https", "http") && !parsed.host.isNullOrBlank()
        }.getOrDefault(false)))
        require(photoUrls.size <= 4 && photoUrls.all { it.startsWith("https://") && it.length <= 2048 })
        val actorUid = uid()
        val actorName = auth.currentUser?.displayName?.takeIf { it.isNotBlank() }
            ?: auth.currentUser?.email?.substringBefore("@")?.take(60).orEmpty().ifBlank { "Cuidador" }
        val ref = careLogs(petId).document()
        ref.set(mapOf(
            "id" to ref.id, "taskTitle" to taskTitle.trim(), "action" to action,
            "actorUid" to actorUid, "actorName" to actorName,
            "occurredAt" to FieldValue.serverTimestamp(),
            "note" to note.trim(),
            "distanceKm" to distanceKm,
            "mapUrl" to mapUrl.trim(),
            "description" to description.trim(),
            "walker" to walker.trim(),
            "photoUrls" to photoUrls
        )).await()
        return CareLogEntry(
            ref.id, taskTitle.trim(), action, actorUid, actorName, System.currentTimeMillis(),
            note.trim(), distanceKm, mapUrl.trim(), description.trim(), walker.trim(), photoUrls
        )
    }

    /** Upload a walk photo to the pet owner's Cloudinary folder and index it for account cleanup. */
    suspend fun uploadCarePhoto(context: Context, uri: Uri): String {
        val ownerUid = uid()
        val asset = CloudinaryImageUploader(context).upload(uri, "pet-photos", ownerUid)
        db.collection("cloudinaryAssets").document(java.util.UUID.randomUUID().toString()).set(
            mapOf(
                "uid" to ownerUid,
                "publicId" to asset.publicId,
                "resourceType" to asset.resourceType,
                "createdAt" to FieldValue.serverTimestamp()
            )
        ).await()
        return asset.secureUrl
    }

    override suspend fun deleteCareTask(petId: String, taskId: String) {
        require(petId.isNotBlank() && taskId.isNotBlank())
        tasks(petId).document(taskId).delete().await()
    }
}
