package com.pawly.app

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import android.net.Uri
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import com.google.android.libraries.identity.googleid.GetGoogleIdOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import coil3.compose.AsyncImage
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@OptIn(ExperimentalLayoutApi::class)
@Composable
internal fun CreatePostDialog(repo: FirebaseCommunityRepository, onDismiss: () -> Unit, onDone: () -> Unit) {
    val scope = rememberCoroutineScope()
    var text by remember { mutableStateOf("") }
    var dog by remember { mutableStateOf("") }
    var category by remember { mutableStateOf("STORY") }
    var mediaUri by remember { mutableStateOf<Uri?>(null) }
    var mediaIsVideo by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val imagePicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) {
        mediaUri = it
        mediaIsVideo = false
    }
    val cameraCapture = rememberPawlyCameraCapture(
        onImageSelected = { mediaUri = it; mediaIsVideo = false },
        onError = { error = it }
    )
    val videoPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) {
        mediaUri = it
        mediaIsVideo = true
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(if (category == "LOST") "Aviso de mascota perdida" else if (category == "FOUND") "Aviso de mascota encontrada" else if (category == "ADOPTION") "Publicar adopción" else if (category == "FOSTER") "Buscar casa de acogida" else "Compartir en Pawly") },
        text = {
            Column(Modifier.heightIn(max = 480.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                val publicationTypes = listOf(
                    "STORY" to tr("Historia"),
                    "ADOPTION" to tr("Adopción"),
                    "LOST" to tr("Perdido"),
                    "FOUND" to tr("Encontrado"),
                    "FOSTER" to tr("Acogida")
                )
                PawlyDropdownSelector(
                    title = tr("Tipo de publicación"),
                    selectedLabel = publicationTypes.firstOrNull { it.first == category }?.second ?: tr("Historia"),
                    options = publicationTypes,
                    selectedValue = category,
                    onSelected = { category = it },
                    leadingIcon = Icons.Default.Tune
                )
                OutlinedTextField(text, { text = it }, label = { Text(when (category) { "LOST" -> "Zona aproximada, fecha, señas y cómo localizarte"; "FOUND" -> "Lugar y fecha, aspecto y estado de la mascota"; "ADOPTION" -> "Especie, edad, tamaño, carácter, zona y requisitos"; "FOSTER" -> "Duración, zona, necesidades y apoyo ofrecido"; else -> "¿Qué queréis contar?" }) }, modifier = Modifier.fillMaxWidth(), minLines = 3)
                OutlinedTextField(dog, { dog = it }, label = { Text(tr("Nombre de la mascota (opcional)")) }, modifier = Modifier.fillMaxWidth())
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    PawlyPhotoSourceButton(
                        onGallery = { imagePicker.launch("image/*") },
                        onCamera = { cameraCapture() },
                        label = if (mediaUri != null && !mediaIsVideo) "Cambiar foto" else "Foto",
                        modifier = Modifier.weight(1f)
                    )
                    OutlinedButton(onClick = { videoPicker.launch("video/*") }, modifier = Modifier.weight(1f)) {
                        Icon(Icons.Default.Videocam, null); Text(tr("Vídeo"))
                    }
                }
                if (mediaUri != null && !mediaIsVideo) {
                    AsyncImage(
                        model = mediaUri,
                        contentDescription = tr("Vista previa de la fotografía de la publicación"),
                        modifier = Modifier.fillMaxWidth().heightIn(min = 140.dp, max = 220.dp).clip(RoundedCornerShape(14.dp)),
                        contentScale = androidx.compose.ui.layout.ContentScale.Crop
                    )
                }
                if (mediaUri != null) {
                    Surface(color = MaterialTheme.colorScheme.surfaceVariant, shape = RoundedCornerShape(12.dp), modifier = Modifier.fillMaxWidth()) {
                        Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically) {
                            Icon(if (mediaIsVideo) Icons.Default.Videocam else Icons.Default.Image, null, tint = MaterialTheme.colorScheme.primary)
                            Text(if (mediaIsVideo) "Vídeo seleccionado · máximo 40 MB" else "Fotografía seleccionada · se optimizará al subirla", modifier = Modifier.weight(1f), style = MaterialTheme.typography.bodySmall)
                            TextButton(onClick = { mediaUri = null }) { Text(tr("Quitar")) }
                        }
                    }
                }
                if (category != "STORY") Text(tr("Por seguridad, indica solo una zona aproximada. No publiques direcciones particulares, teléfonos ni datos personales; coordina los detalles por mensaje privado."), color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodySmall)
                if (error != null) Text(error!!, color = MaterialTheme.colorScheme.error)
            }
        },
        confirmButton = {
            TextButton(enabled = !busy && (text.isNotBlank() || mediaUri != null), onClick = {
                busy = true
                scope.launch {
                    try {
                        val image = mediaUri?.takeIf { !mediaIsVideo }?.let { repo.uploadImage(it, "post-photos") }.orEmpty()
                        val video = mediaUri?.takeIf { mediaIsVideo }?.let { repo.uploadVideo(it, "post-videos") }.orEmpty()
                        repo.publishPost(text, image, video, dog, category)
                        onDone()
                    } catch (e: Exception) { error = e.localizedMessage ?: "No se pudo publicar." }
                    finally { busy = false }
                }
            }) { Text(if (busy) "Subiendo y publicando…" else "Publicar") }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(tr("Cancelar")) } }
    )
}

@Composable
internal fun CommentsDialog(repo: FirebaseCommunityRepository, post: PawlyPost, onDismiss: () -> Unit, onOpenUser: (String) -> Unit = {}) {
    var comments by remember(post.id) { mutableStateOf(emptyList<PawlyComment>()) }
    var draft by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    DisposableEffect(post.id) {
        val listener = repo.listenComments(post.id, { comments = it }, { error = it })
        onDispose { listener.remove() }
    }
    AlertDialog(onDismissRequest = onDismiss, title = { Text(tr("Comentarios")) }, text = {
        Column(Modifier.heightIn(max = 420.dp)) {
            LazyColumn(Modifier.weight(1f, fill = false), verticalArrangement = Arrangement.spacedBy(7.dp)) {
                items(comments, key = { it.id }) { comment ->
                    Surface(
                        color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = .55f),
                        shape = RoundedCornerShape(15.dp),
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        Column(Modifier.fillMaxWidth().padding(11.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(
                                comment.authorName,
                                color = MaterialTheme.colorScheme.primary,
                                fontWeight = FontWeight.Bold,
                                style = MaterialTheme.typography.labelMedium,
                                modifier = Modifier.clickable { if (comment.authorId.isNotBlank()) onOpenUser(comment.authorId) }
                            )
                            Text(comment.text, color = MaterialTheme.colorScheme.onSurface, style = MaterialTheme.typography.bodyMedium)
                            if (comment.createdAt > 0L) Text(
                                java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.SHORT, java.text.DateFormat.SHORT).format(java.util.Date(comment.createdAt)),
                                color = MaterialTheme.colorScheme.outline,
                                style = MaterialTheme.typography.labelSmall
                            )
                        }
                    }
                }
            }
            if (error != null) Text(error!!, color = MaterialTheme.colorScheme.error)
            OutlinedTextField(draft, { draft = it }, label = { Text(tr("Escribe un comentario")) }, modifier = Modifier.fillMaxWidth())
            Button(onClick = { scope.launch { runCatching { repo.addComment(post.id, draft); draft = "" }.onFailure { error = it.localizedMessage } } }, enabled = draft.isNotBlank(), modifier = Modifier.align(Alignment.End)) { Text(tr("Enviar")) }
        }
    }, confirmButton = { TextButton(onClick = onDismiss) { Text(tr("Cerrar")) } })
}


private fun conversationTimeLabel(timestamp: Long): String {
    if (timestamp <= 0L) return ""
    val now = java.util.Calendar.getInstance()
    val target = java.util.Calendar.getInstance().apply { timeInMillis = timestamp }
    val sameDay = now.get(java.util.Calendar.YEAR) == target.get(java.util.Calendar.YEAR) &&
        now.get(java.util.Calendar.DAY_OF_YEAR) == target.get(java.util.Calendar.DAY_OF_YEAR)
    if (sameDay) return java.text.SimpleDateFormat("HH:mm", java.util.Locale.getDefault()).format(java.util.Date(timestamp))
    val yesterday = java.util.Calendar.getInstance().apply {
        timeInMillis = now.timeInMillis
        add(java.util.Calendar.DAY_OF_YEAR, -1)
    }
    val isYesterday = yesterday.get(java.util.Calendar.YEAR) == target.get(java.util.Calendar.YEAR) &&
        yesterday.get(java.util.Calendar.DAY_OF_YEAR) == target.get(java.util.Calendar.DAY_OF_YEAR)
    return if (isYesterday) "Ayer" else
        java.text.SimpleDateFormat("dd/MM/yy", java.util.Locale.getDefault()).format(java.util.Date(timestamp))
}


@Composable
internal fun ConversationsScreen(
    conversations: List<PawlyConversation>,
    unreadCounts: Map<String, Int>,
    error: String?,
    onOpen: (PawlyConversation) -> Unit,
    onOpenProfile: (String) -> Unit = {}
) {
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(7.dp)
    ) {
        if (conversations.isEmpty()) item {
            EmptyCommunityCard("Tu bandeja está vacía", "Cuando escribas a otra persona, la conversación aparecerá aquí.")
        }
        if (error != null) item { Text(error, color = MaterialTheme.colorScheme.error) }
        items(conversations, key = { it.id }) { conversation ->
            val unread = unreadCounts[conversation.id] ?: 0
            Surface(
                onClick = { onOpen(conversation) },
                color = if (unread > 0) MaterialTheme.colorScheme.primaryContainer.copy(alpha = .22f) else MaterialTheme.colorScheme.surface,
                shape = RoundedCornerShape(17.dp),
                border = androidx.compose.foundation.BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant)
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(Modifier.clickable { onOpenProfile(conversation.otherUserId) }) {
                        Avatar(conversation.otherUserPhoto, conversation.otherUserName, 52)
                    }
                    Spacer(Modifier.width(11.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                conversation.otherUserName,
                                color = MaterialTheme.colorScheme.onSurface,
                                fontWeight = if (unread > 0) FontWeight.ExtraBold else FontWeight.SemiBold,
                                maxLines = 1,
                                modifier = Modifier.weight(1f)
                            )
                            if (conversation.updatedAt > 0L) {
                                Text(
                                    conversationTimeLabel(conversation.updatedAt),
                                    color = if (unread > 0) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline,
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = if (unread > 0) FontWeight.SemiBold else FontWeight.Normal
                                )
                            }
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                conversation.lastMessage.ifBlank { "Empezad a hablar" },
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                fontWeight = if (unread > 0) FontWeight.Bold else FontWeight.Normal,
                                maxLines = 1,
                                style = MaterialTheme.typography.bodyMedium,
                                modifier = Modifier.weight(1f)
                            )
                            if (unread > 0) {
                                Spacer(Modifier.width(8.dp))
                                Surface(color = Color(0xFFC83D4B), shape = CircleShape) {
                                    Text(
                                        unread.coerceAtMost(99).toString(),
                                        modifier = Modifier.padding(horizontal = 7.dp, vertical = 3.dp),
                                        color = Color.White,
                                        style = MaterialTheme.typography.labelSmall,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}


@Composable
internal fun ChatScreen(
    repo: FirebaseCommunityRepository,
    conversation: PawlyConversation,
    onBack: () -> Unit,
    onOpenProfile: (String) -> Unit = {},
    onReadMessages: () -> Unit = {}
) {
    val uid = repo.currentUid.orEmpty()
    var messages by remember(conversation.id) { mutableStateOf(emptyList<PawlyMessage>()) }
    var draft by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<String?>(null) }
    var attachment by remember { mutableStateOf<Uri?>(null) }
    var attachmentIsVideo by remember { mutableStateOf(false) }
    var sending by remember { mutableStateOf(false) }
    var showImageSourceMenu by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val messageListState = rememberLazyListState()
    val imagePicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) {
        attachment = it
        attachmentIsVideo = false
    }
    val cameraCapture = rememberPawlyCameraCapture(
        onImageSelected = { attachment = it; attachmentIsVideo = false },
        onError = { error = it }
    )
    val videoPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) {
        attachment = it
        attachmentIsVideo = true
    }
    DisposableEffect(conversation.id) {
        val listener = repo.listenMessages(conversation.id, {
            messages = it
            scope.launch {
                runCatching { repo.markConversationRead(conversation.id) }
                    .onSuccess { onReadMessages() }
            }
        }, { error = it })
        onDispose { listener.remove() }
    }
    LaunchedEffect(messages.size) {
        if (messages.isNotEmpty()) messageListState.animateScrollToItem(messages.lastIndex)
    }
    Column(Modifier.fillMaxSize().padding(horizontal = 14.dp, vertical = 6.dp)) {
        Surface(color = MaterialTheme.colorScheme.surface, shape = RoundedCornerShape(22.dp), tonalElevation = 2.dp) {
            Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
                IconButton(onClick = onBack) { Icon(Icons.Default.ArrowBack, "Volver") }
                Row(
                    Modifier.weight(1f).clip(RoundedCornerShape(14.dp)).clickable { onOpenProfile(conversation.otherUserId) }
                        .padding(horizontal = 5.dp, vertical = 7.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Avatar(conversation.otherUserPhoto, conversation.otherUserName, 36)
                    Spacer(Modifier.width(10.dp))
                    Text(conversation.otherUserName.ifBlank { "Conversación" }, style = MaterialTheme.typography.titleMedium)
                }
            }
        }
        LazyColumn(state = messageListState, modifier = Modifier.weight(1f).fillMaxWidth(), contentPadding = PaddingValues(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
            items(messages, key = { it.id }) { item ->
                Row(Modifier.fillMaxWidth(), horizontalArrangement = if (item.senderId == uid) Arrangement.End else Arrangement.Start) {
                    Column(horizontalAlignment = if (item.senderId == uid) Alignment.End else Alignment.Start) {
                        Surface(color = if (item.senderId == uid) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceVariant, shape = RoundedCornerShape(topStart = 18.dp, topEnd = 18.dp, bottomEnd = if (item.senderId == uid) 5.dp else 18.dp, bottomStart = if (item.senderId == uid) 18.dp else 5.dp), shadowElevation = 1.dp) {
                            Column(Modifier.widthIn(max = 300.dp).padding(horizontal = 13.dp, vertical = 11.dp), verticalArrangement = Arrangement.spacedBy(7.dp)) {
                                if (item.fileKind.isNotBlank()) PrivateChatMedia(repo, conversation.id, item)
                                if (item.imageUrl.isNotBlank()) PawlyRemoteImage(item.imageUrl, "Fotografía enviada", Modifier.fillMaxWidth().heightIn(max = 220.dp).clip(RoundedCornerShape(10.dp)))
                                if (item.videoUrl.isNotBlank()) PawlyVideoPlayer(item.videoUrl, Modifier.fillMaxWidth().height(190.dp).clip(RoundedCornerShape(10.dp)))
                                val point = Uri.parse(item.text.substringAfterLast('\n'))
                                if (point.scheme == "https" && point.host == "maps.apple.com" && point.getQueryParameter("ll") != null) {
                                    val handler = androidx.compose.ui.platform.LocalUriHandler.current
                                    TextButton(onClick = { handler.openUri(point.toString()) }) { Text(point.getQueryParameter("q").orEmpty().ifBlank { tr("Ver mapa") }) }
                                }
                                val caption = if (point.scheme == "https" && point.host == "maps.apple.com") item.text.substringBeforeLast('\n', "") else item.text
                                if (caption.isNotBlank() && !(item.fileKind.isNotBlank() && caption == "📎")) Text(caption, color = if (item.senderId == uid) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
                            }
                        }
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                            if (item.createdAt > 0L) Text(
                                java.text.SimpleDateFormat("HH:mm", java.util.Locale.getDefault()).format(java.util.Date(item.createdAt)),
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.outline
                            )
                            if (item.senderId == uid) {
                                val isRead = item.readBy.any { it != uid }
                                Text(
                                    if (isRead) "✓✓" else "✓",
                                    style = MaterialTheme.typography.labelSmall,
                                    fontWeight = FontWeight.Bold,
                                    color = if (isRead) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.outline
                                )
                            }
                        }
                    }
                }
            }
        }
        if (error != null) Text(error!!, color = MaterialTheme.colorScheme.error)
        attachment?.let {
            Surface(modifier = Modifier.fillMaxWidth(), color = MaterialTheme.colorScheme.surfaceVariant, shape = RoundedCornerShape(16.dp)) {
                Row(Modifier.fillMaxWidth().padding(9.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(11.dp)) {
                    if (attachmentIsVideo) {
                        Icon(Icons.Default.Videocam, null, modifier = Modifier.size(56.dp), tint = MaterialTheme.colorScheme.primary)
                    } else {
                        AsyncImage(
                            model = attachment,
                            contentDescription = tr("Vista previa de la fotografía adjunta"),
                            modifier = Modifier.size(56.dp).clip(RoundedCornerShape(10.dp)),
                            contentScale = androidx.compose.ui.layout.ContentScale.Crop
                        )
                    }
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(if (attachmentIsVideo) "Vídeo listo" else "Fotografía lista", fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurface)
                        Text(if (attachmentIsVideo) "Máximo 40 MB" else "Se optimizará antes de enviarla", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    TextButton(onClick = { attachment = null }) { Text(tr("Quitar")) }
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box {
                IconButton(onClick = { showImageSourceMenu = true }, enabled = !sending) { Icon(Icons.Default.AddAPhoto, tr("Adjuntar fotografía"), tint = MaterialTheme.colorScheme.primary) }
                DropdownMenu(expanded = showImageSourceMenu, onDismissRequest = { showImageSourceMenu = false }) {
                    DropdownMenuItem(text = { Text(tr("Galería")) }, onClick = { showImageSourceMenu = false; imagePicker.launch("image/*") })
                    DropdownMenuItem(text = { Text(tr("Cámara")) }, onClick = { showImageSourceMenu = false; cameraCapture() })
                }
            }
            IconButton(onClick = { videoPicker.launch("video/*") }, enabled = !sending) { Icon(Icons.Default.Videocam, "Adjuntar vídeo", tint = MaterialTheme.colorScheme.primary) }
            OutlinedTextField(draft, { draft = it.take(2000) }, modifier = Modifier.weight(1f), shape = RoundedCornerShape(22.dp), placeholder = { Text(tr("Escribe un mensaje…")) }, maxLines = 3)
            IconButton(onClick = {
                val messageText = draft
                val selected = attachment
                val selectedIsVideo = attachmentIsVideo
                sending = true
                scope.launch {
                    var clearedDraft = false
                    var clearedAttachment = false
                    runCatching {
                        val imageUrl = selected?.takeIf { !selectedIsVideo }?.let { repo.uploadImage(it, "message-photos") }.orEmpty()
                        val videoUrl = selected?.takeIf { selectedIsVideo }?.let { repo.uploadVideo(it, "message-videos") }.orEmpty()
                        // Clear the composer just before the single Firestore batch. Its local
                        // snapshot appears immediately, so text messages feel responsive.
                        if (draft == messageText) {
                            draft = ""
                            clearedDraft = true
                        }
                        if (selected != null && attachment == selected) {
                            attachment = null
                            clearedAttachment = true
                        }
                        repo.sendMessage(conversation.id, messageText, imageUrl, videoUrl)
                        error = null
                    }.onFailure { failure ->
                        if (clearedDraft && draft.isBlank()) draft = messageText
                        if (clearedAttachment && attachment == null) {
                            attachment = selected
                            attachmentIsVideo = selectedIsVideo
                        }
                        Log.e("PawlyCommunity", "Send message failed", failure)
                        error = failure.toPawlyMessage("No se pudo enviar el mensaje.")
                    }
                    sending = false
                }
            }, enabled = !sending && (draft.isNotBlank() || attachment != null)) {
                if (sending) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                else Icon(Icons.Default.Send, "Enviar", tint = MaterialTheme.colorScheme.primary)
            }
        }
        Spacer(Modifier.height(8.dp))
    }
}

@Composable
private fun PrivateChatMedia(repo: FirebaseCommunityRepository, chat: String, item: PawlyMessage) {
    val context = LocalContext.current
    var requested by remember(item.id) { mutableStateOf(item.fileKind == "jpg" || item.fileKind == "m4a") }
    var file by remember(item.id) { mutableStateOf<java.io.File?>(null) }
    var failed by remember(item.id) { mutableStateOf(false) }
    LaunchedEffect(chat, item.id, requested) {
        if (requested) {
            try {
                val loaded = repo.fetchPrivateMedia(chat, item, context.cacheDir)
                try { file = loaded; kotlinx.coroutines.awaitCancellation() }
                finally { file = null; loaded.delete() }
            } catch (cancel: kotlinx.coroutines.CancellationException) { throw cancel }
            catch (_: Exception) { requested = false; failed = true }
        }
    }
    val local = file
    if (local != null) {
        if (item.fileKind == "jpg") AsyncImage(model=local, contentDescription=tr("Fotografía"), modifier=Modifier.fillMaxWidth().heightIn(max=220.dp))
        else PawlyVideoPlayer(Uri.fromFile(local).toString(), Modifier.fillMaxWidth().height(if (item.fileKind == "m4a") 90.dp else 190.dp))
    } else if (requested) CircularProgressIndicator()
    else TextButton(onClick={ failed=false; requested=true }) { Text(tr(if (failed) "Reintentar" else "Reproducir vídeo")) }
}
