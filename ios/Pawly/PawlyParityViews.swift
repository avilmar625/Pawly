import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlyMoreHubView: View {
 @EnvironmentObject private var session:PawlySession
 private var preferenceScope:String { Auth.auth().currentUser?.uid ?? "guest" }
 private func sectionKey(_ name:String)->String { "pawly.more.\(preferenceScope).\(name)" }

 var body:some View {
  NavigationStack {
   List {
     HStack(spacing:12) {
      PawlyAvatarPlaceholder().frame(width:50,height:50)
      VStack(alignment:.leading,spacing:3) {
       Text("Tu espacio Pawly").font(.headline).foregroundStyle(PawlyColors.ink)
       Text(session.user?.displayName ?? session.user?.email ?? "Tu compañero y todos vuestros recursos")
        .font(.caption).foregroundStyle(.secondary)
      }
     }
     .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
    Section {
     PawlyPersistentDisclosureGroup(
      title:"Tu día a día", subtitle:"Diario, agenda, eventos y recursos", icon:"pawprint.fill",
      indent:12, storageKey:sectionKey("daily"), defaultExpanded:true
     ) {
      NavigationLink { PawlyLearningHubView() } label:{Label("Aprender y descubrir",systemImage:"graduationcap.fill")}
      NavigationLink { PawlyEventsView() } label:{Label("Eventos y quedadas",systemImage:"calendar.badge.plus")}
      NavigationLink { PawlyExpensesView() } label:{Label("Gastos de mi mascota",systemImage:"receipt")}
      NavigationLink { PawlyProfessionalDirectoryView() } label:{Label("Profesionales",systemImage:"stethoscope")}
      NavigationLink { PawlyMarketView() } label:{Label("Pawly Market",systemImage:"bag.fill")}
     }.padding(.vertical,3).id(sectionKey("daily"))
    }
    Section {
     PawlyPersistentDisclosureGroup(
      title:"Personas y mascotas", subtitle:"Perfiles, compartición y privacidad", icon:"person.2.fill",
      indent:12, storageKey:sectionKey("people"), headerIdentifier:"more.people", defaultExpanded:false
     ) {
      NavigationLink { PawlyProfileEditorView() } label:{Label("Mi perfil público",systemImage:"person.crop.circle")}
      if let id = session.user?.uid {
       NavigationLink { PawlyProfileShareView(profileID: id) } label: { Label("Compartir perfil", systemImage: "square.and.arrow.up") }
      }
      NavigationLink { PetSharingSheet() } label:{Label("Compartir mascotas",systemImage:"person.2.badge.plus")}
      NavigationLink { AccountView() } label:{Label("Cuenta y privacidad",systemImage:"person.badge.key.fill")}
      NavigationLink { PawlyBlockedUsersView() } label:{Label("Usuarios bloqueados",systemImage:"hand.raised")}
      NavigationLink { PawlyBackupView() } label:{Label("Copias de seguridad",systemImage:"externaldrive")}
      NavigationLink { PawlyLostPetView() } label: {
       Label("He perdido mi mascota",systemImage:"pawprint.fill").font(.headline).foregroundStyle(.orange)
      }.accessibilityIdentifier("more.lostPet")
     }.padding(.vertical,3).id(sectionKey("people"))
    }
    Section {
     PawlyPersistentDisclosureGroup(
      title:"Aplicación", subtitle:"Apariencia, información y administración", icon:"slider.horizontal.3",
      indent:12, storageKey:sectionKey("app"), defaultExpanded:false
     ) {
      NavigationLink { PawlySettingsView() } label:{Label("Ajustes y apariencia",systemImage:"slider.horizontal.3")}
      NavigationLink { PawlyAboutView() } label:{Label("Acerca de Pawly",systemImage:"pawprint")}
      NavigationLink { PawlyModerationView() } label:{Label("Centro de moderación",systemImage:"shield.lefthalf.filled")}
     }.padding(.vertical,3).id(sectionKey("app"))
    }
    Section {
     Button(role:.destructive){try? session.signOut()} label:{Label("Cerrar sesión",systemImage:"rectangle.portrait.and.arrow.right")}
    }
   }
   .listStyle(.plain)
   .navigationTitle("Más")
   .navigationBarTitleDisplayMode(.inline)
  }
 }
}

struct PawlySettingsView:View {
 @Environment(\.dynamicTypeSize) private var typeSize
 @ScaledMetric(relativeTo: .body) private var swatchSize: CGFloat = 38
 @AppStorage("pawly.darkMode") private var darkMode=false
 @AppStorage("pawly.accent") private var accent="forest"
 @AppStorage("pawly.language") private var language="es"
 @AppStorage("pawly.notificationsEnabled") private var notificationsEnabled=true
 @StateObject private var reminders=PawlyReminderStore.shared
 @State private var message:String?
 private let accents = [("forest","Bosque"),("ocean","Océano"),("berry","Baya"),("sunset","Atardecer")]
 var body:some View {
  Form {
   Section("Diseño") {
    Toggle("Modo oscuro",isOn:$darkMode).accessibilityIdentifier("settings.darkMode")
    VStack(alignment:.leading,spacing:12) {
     Text("Color principal")
     let columns = Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 2 : 4)
     LazyVGrid(columns: columns, spacing: 14) {
      ForEach(accents.indices,id:\.self) { index in
       let item = accents[index]
       Button { accent = item.0 } label: {
        VStack {
         Circle().fill(PawlyColors.accentFill(item.0))
          .frame(width: min(swatchSize, 54), height: min(swatchSize, 54))
          .overlay { if accent == item.0 { Image(systemName: "checkmark").font(.body.bold()).foregroundStyle(.white) } }
          .overlay(Circle().stroke(accent == item.0 ? Color.primary : .clear, lineWidth: 2).padding(-3))
         if typeSize.isAccessibilitySize {
          Text(LocalizedStringKey(item.1)).font(.caption).multilineTextAlignment(.center)
         }
        }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
       }.buttonStyle(.plain)
        .accessibilityLabel(LocalizedStringKey(item.1))
        .accessibilityAddTraits(accent == item.0 ? .isSelected : [])
        .accessibilityIdentifier("settings.accent." + (typeSize.isAccessibilitySize ? "large." : "") + item.0)
      }
     }
    }.padding(.vertical,5)
   }
   Section("Idioma") {
    Picker("Idioma preferido", selection: $language) {
     ForEach(PawlyLanguage.allCases) { option in Text(verbatim: option.nativeName).tag(option.rawValue) }
    }.accessibilityIdentifier("settings.language")
   }
   Section("Avisos") {
    Toggle("Notificaciones de Pawly",isOn:$notificationsEnabled).onChange(of:notificationsEnabled){enabled in Task{
     if enabled {
      message=await reminders.requestPermission()
     } else {
      reminders.cancelAllNotifications()
      PawlyAppDelegate.disableRemoteNotifications()
      message="Notificaciones de Pawly desactivadas en este dispositivo."
     }
    }}
    NavigationLink{PawlyRemindersView()}label:{Label("Gestionar recordatorios",systemImage:"bell.badge")}
    Button("Activar avisos"){
     if notificationsEnabled { Task { message=await reminders.requestPermission() } }
     else { notificationsEnabled=true }
    }
    if let message{Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary)}
   }
   Section("Privacidad"){PawlyLegalLinks(); Text("La apariencia se guarda en este dispositivo. Los avisos locales dependen del permiso de notificaciones de iOS.").font(.caption).foregroundStyle(.secondary)}
  }.navigationTitle(Text(verbatim: PawlyLanguage.text("Ajustes", language: language)))
   .environment(\.colorScheme, darkMode ? .dark : .light)
   .preferredColorScheme(darkMode ? .dark : .light)
 }
}

struct PawlyProfileEditorView:View {
 @EnvironmentObject private var session:PawlySession
 @State private var displayName=""
 @State private var bio=""
 @State private var isPublic=true
 @State private var photoURL=""
 @State private var accountType="personal"
 @State private var professionalCategory="Veterinario"
 @State private var professionalLocation=""
 @State private var professionalDescription=""
 @State private var professionalContact=""
 @State private var professionalContactPublic=false
 @State private var imageItem:PhotosPickerItem?
 @State private var followers=0
 @State private var following=0
 @State private var busy=false
 @State private var message:String?
 @State private var hasError=false
 private let professionalCategories=["Veterinario","Urgencias veterinarias","Adiestramiento","Peluquería canina","Guardería para mascotas","Fisioterapia","Nutrición animal","Tienda de mascotas","Protección animal","Otro"]

 var body:some View {
  Form {
   Section("Tu identidad") {
    HStack(spacing:14) {
     if let url=URL(string:photoURL),!photoURL.isEmpty{AsyncImage(url:url) { image in image.resizable().scaledToFill() } placeholder: { PawlyAvatarPlaceholder() }.frame(width:76,height:76).clipShape(Circle()).pawlyPhoto(url)}
     else{PawlyAvatarPlaceholder().frame(width:76,height:76)}
     VStack(alignment:.leading,spacing:6){Text(displayName.isEmpty ? "Tu nombre":displayName).font(.headline);Text(session.user?.email ?? "").font(.caption).foregroundStyle(.secondary)
      PhotosPicker(selection:$imageItem,matching:.images){Label("Elegir foto",systemImage:"photo")}.font(.caption)
      PawlyCameraButton { data in
       Task { await uploadProfilePhoto(data) }
      }.font(.caption)
     }
    }
    TextField("Nombre visible",text:$displayName)
    TextField("Biografía",text:$bio,axis:.vertical).lineLimit(3...6)
    Toggle("Perfil público",isOn:$isPublic)
   }
   Section("Tipo de cuenta") {
    Picker("Cuenta",selection:$accountType) {
     Text("Personal").tag("personal")
     Text("Profesional").tag("professional")
    }.pickerStyle(.segmented)
    if accountType == "professional" {
     Picker("Actividad profesional",selection:$professionalCategory) {
      ForEach(professionalCategories,id:\.self) { Text(LocalizedStringKey($0)) }
     }
     TextField("Ciudad o zona",text:$professionalLocation)
     TextField("Descripción de tus servicios",text:$professionalDescription,axis:.vertical).lineLimit(3...6)
     TextField("Teléfono, correo o web de contacto",text:$professionalContact)
      .textInputAutocapitalization(.never).autocorrectionDisabled()
     Toggle("Mostrar contacto en mi perfil público",isOn:$professionalContactPublic)
     Text("El contacto se guarda en privado. Solo se muestra cuando el perfil es público y activas esta opción.")
      .font(.caption).foregroundStyle(.secondary)
    }
   }
   Section("Comunidad") {
    NavigationLink { PawlyRelationshipList(relation: .followers) } label: { LabeledContent("Seguidores",value:"\(followers)") }
    NavigationLink { PawlyRelationshipList(relation: .following) } label: { LabeledContent("Siguiendo",value:"\(following)") }
    Text("El nombre de usuario es tu identificador y no se cambia desde esta pantalla.")
     .font(.caption).foregroundStyle(.secondary)
   }
   if let message { Section { Text(LocalizedStringKey(message)).foregroundStyle(hasError ? .red:PawlyColors.primary) } }
   Section {
    Button { Task { await save() } } label: {
     HStack { Spacer(); if busy { ProgressView() }; Text(busy ? "Guardando…":"Guardar perfil"); Spacer() }
    }
    .disabled(busy || displayName.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ||
      (accountType == "professional" && professionalCategory.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
   }
  }
  .navigationTitle("Mi perfil")
  .task { await load() }
  .onChange(of:imageItem) { item in
   guard let item else { return }
   Task {
    do {
     guard let data=try await item.loadTransferable(type:Data.self),let uid=session.user?.uid else{return}
     await uploadProfilePhoto(data,uid:uid)
    } catch { message=PawlyServiceMessage.key(for: error);hasError=true }
   }
  }
 }

 @MainActor private func uploadProfilePhoto(_ data:Data,uid:String? = nil) async {
  guard let uid=uid ?? session.user?.uid else{return}
  busy=true;defer{busy=false}
  do {
   photoURL=try await PawlyCloudinaryUploader().uploadImage(data,folder:"profile-photos",ownerUID:uid)
   message="Fotografía subida. Guarda el perfil para aplicar el cambio.";hasError=false
  } catch { message=PawlyServiceMessage.key(for: error);hasError=true }
 }
 @MainActor private func load() async {
  guard let uid=session.user?.uid else{return}
  do {
   let userRef=Firestore.firestore().collection("users").document(uid)
   let doc=try await userRef.getDocument()
   let d=doc.data() ?? [:]
   displayName=d["displayName"] as? String ?? session.user?.displayName ?? ""
   bio=d["bio"] as? String ?? ""
   isPublic=d["isPublic"] as? Bool ?? true
   photoURL=d["photoUrl"] as? String ?? ""
   followers=d["followersCount"] as? Int ?? 0
   following=d["followingCount"] as? Int ?? 0
   async let followerTotal = userRef.collection("followers").count.getAggregation(source: .server)
   async let followingTotal = userRef.collection("following").count.getAggregation(source: .server)
   if let total = try? await followerTotal { followers = total.count.intValue }
   if let total = try? await followingTotal { following = total.count.intValue }
   accountType=d["accountType"] as? String ?? "personal"
   professionalCategory=d["professionalCategory"] as? String ?? "Veterinario"
   professionalLocation=d["professionalLocation"] as? String ?? ""
   professionalDescription=d["professionalDescription"] as? String ?? ""
   professionalContactPublic=d["professionalContactPublic"] as? Bool ?? false
   let privateDoc=try await userRef.collection("privateData").document("professionalContact").getDocument()
   professionalContact=privateDoc.get("value") as? String ?? ""
  } catch { message=PawlyServiceMessage.key(for: error);hasError=true }
 }

 @MainActor private func save() async {
  guard let user=session.user else{return}
  busy=true;defer{busy=false}
  do {
   let name=displayName.trimmingCharacters(in:.whitespacesAndNewlines)
   let professional=accountType == "professional"
   let category=professional ? String(professionalCategory.trimmingCharacters(in:.whitespacesAndNewlines).prefix(60)) : ""
   let location=professional ? String(professionalLocation.trimmingCharacters(in:.whitespacesAndNewlines).prefix(100)) : ""
   let description=professional ? String(professionalDescription.trimmingCharacters(in:.whitespacesAndNewlines).prefix(500)) : ""
   let privateContact=professional ? String(professionalContact.trimmingCharacters(in:.whitespacesAndNewlines).prefix(120)) : ""
   let showContact=professional && professionalContactPublic && isPublic && !privateContact.isEmpty
   let userRef=Firestore.firestore().collection("users").document(user.uid)
   try await userRef.updateData([
    "displayName":name,
    "bio":String(bio.prefix(500)),
    "isPublic":isPublic,
    "photoUrl":photoURL,
    "accountType":accountType,
    "professionalCategory":category,
    "professionalLocation":location,
    "professionalDescription":description,
    "professionalContactPublic":showContact,
    "professionalPublicContact":""
   ])
   let contactRef=userRef.collection("privateData").document("professionalContact")
   if privateContact.isEmpty {
    try? await contactRef.delete()
   } else {
    try await contactRef.setData(["value":privateContact])
   }
   let change=user.createProfileChangeRequest()
   change.displayName=name
   try await change.commitChanges()
   message=professional ? "Perfil profesional actualizado." : "Perfil actualizado."
   hasError=false
  } catch { message=PawlyServiceMessage.key(for: error);hasError=true }
 }
}

struct PawlyAvatarPlaceholder:View{
 var body:some View{Image(systemName:"person.fill").font(.system(size:30)).foregroundStyle(PawlyColors.primary).frame(maxWidth:.infinity,maxHeight:.infinity).background(PawlyColors.mint,in:Circle())}
}
struct PawlyAboutView:View{
 var body:some View{List{
  Section{HStack{Spacer();PawlyLogo();Spacer()}.padding(.vertical,18)}
  Section("Pawly"){LabeledContent("Versión",value:Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")}
  Section("Uso responsable"){Text("Pawly organiza información y recordatorios, pero no sustituye el diagnóstico ni las pautas de un profesional veterinario.");Text("Los avisos comunitarios de animales perdidos o encontrados no garantizan respuesta inmediata.")}
 }.navigationTitle("Acerca de Pawly")}
}

struct PawlyExploreView:View{
 @Environment(\.dynamicTypeSize) private var typeSize
 private let pages = ["Ideas","Cerca","Guardados","Colecciones"]
 @State private var page=0
 @State private var savedIdeas:Set<String>=[]
 @StateObject private var collections=PawlyExploreCollectionsStore()
 @State private var nearMe=false
 @State private var query=""
 @State private var area=""
 @State private var ideaSearch: UUID?
 @State private var category="Veterinarios"
 @Environment(\.locale) private var locale
 @State private var trailRequest:UUID?
 @State private var trails:[PawlyTrail]=[]
 @State private var trailError:String?
 @State private var trailLoading=false
 @State private var results:[PawlyPlaceResult]=[]
 @StateObject private var savedStore = PawlySavedPlacesStore()
 @State private var region=MKCoordinateRegion(center:CLLocationCoordinate2D(latitude:40.4168,longitude:-3.7038),span:MKCoordinateSpan(latitudeDelta:0.12,longitudeDelta:0.12))
 @StateObject private var mapSearch = PawlyPlaceSearch()
 private var isSearching: Bool { mapSearch.searching }
 @State private var error:String?
 @StateObject private var locationProvider=PawlyLocationProvider()
 private let categories=["Veterinarios","Urgencias veterinarias","Parques caninos","Protectoras","Playas para perros","Restaurantes pet-friendly","Alojamientos pet-friendly","Rutas y senderos","Tiendas de animales"]
 var body:some View{
  NavigationStack{
   VStack(spacing:0){
    HStack(spacing:4) {
     if typeSize.isAccessibilitySize {
      ScrollView(.horizontal,showsIndicators:true) {
       HStack(spacing:8) {
        ForEach(pages.indices,id:\.self) { index in
         Button { page=index } label:{
          Text(LocalizedStringKey(pages[index]))
           .font(.caption.weight(page==index ? .semibold:.regular))
           .fixedSize().padding(.horizontal,10)
           .frame(minHeight:44)
           .foregroundStyle(page==index ? PawlyColors.primary:PawlyColors.ink)
           .background(page==index ? PawlyColors.mint:Color.clear,in:RoundedRectangle(cornerRadius:12))
           .contentShape(Rectangle())
         }
         .buttonStyle(.plain)
         .accessibilityAddTraits(page==index ? .isSelected:[])
         .accessibilityIdentifier("explore.section."+String(index))
        }
       }.padding(.vertical,6)
      }
      .fixedSize(horizontal:false,vertical:true)
      .accessibilityIdentifier("explore.sections.large")
     } else {
      ForEach(pages.indices,id:\.self){index in
       Button { page=index } label:{
        Text(LocalizedStringKey(pages[index])).font(.caption.weight(page==index ? .semibold:.regular))
         .frame(maxWidth:.infinity,minHeight:44)
         .foregroundStyle(page==index ? PawlyColors.primary:PawlyColors.ink)
         .background(page==index ? PawlyColors.mint:Color.clear,in:RoundedRectangle(cornerRadius:12))
       }.buttonStyle(.plain).accessibilityAddTraits(page==index ? .isSelected : [])
      }
     }
     NavigationLink { PawlyExploreMap(saved: savedStore.places, nearby: results, region: region) } label: {
      Label("Mapa de Pawly",systemImage:"map").labelStyle(.iconOnly).frame(minWidth:44,minHeight:44)
     }.accessibilityIdentifier("explore.map")
    }.padding(.horizontal,4).background(PawlyColors.surface).zIndex(1)
    switch page {
    case 0:
     PawlyExploreIdeasView(saved:$savedIdeas,collections:collections,onSearch:{category=$0;query="";page=1;ideaSearch=UUID()})
    case 2:
     PawlyExploreSavedView(savedIdeas:$savedIdeas,savedPlaces:savedStore,onSearch:{category=$0;query="";page=1;ideaSearch=UUID()})
    case 3:
     PawlyExploreCollectionsView(store:collections)
    default:
    List {
    VStack(alignment:.leading,spacing:9){
     Picker("Categoría",selection:$category){ForEach(categories,id:\.self){Text(LocalizedStringKey($0))}}.pickerStyle(.menu)
     TextField("Ciudad o zona (ej. Málaga)",text:$area).accessibilityIdentifier("explore.area").textFieldStyle(.roundedBorder).onChange(of:area){_ in nearMe=false}
     Button{nearMe=true;locationProvider.request()}label:{Label("Usar mi ubicación actual",systemImage:"location.fill").font(.caption.weight(.semibold))}
     TextField("Búsqueda concreta (opcional)",text:$query).textFieldStyle(.roundedBorder)
     Button{Task{await search()}}label:{HStack{Spacer();if isSearching{ProgressView().tint(.white)};Label("Buscar lugares",systemImage:"magnifyingglass");Spacer()}}.buttonStyle(.borderedProminent).tint(PawlyColors.accentFill).disabled(isSearching)
    }.padding()
    if !results.isEmpty{Map(coordinateRegion:$region,annotationItems:results){p in MapMarker(coordinate:p.coordinate,tint:.green)}.frame(height:205)}
    if let error{Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.red).padding(.horizontal)}
    if let message=savedStore.message { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary) }
    if let locationMessage=locationProvider.message{Text(LocalizedStringKey(locationMessage)).font(.caption).foregroundStyle(.secondary).padding(.horizontal)}
     if category=="Rutas y senderos" {
      Section("Waymarked Trails · OpenStreetMap") {
       if trailLoading { ProgressView() }
       if let trailError { Text(LocalizedStringKey(trailError)).font(.caption) }
       ForEach(trails) { trail in
        if let url=URL(string:"https://www.openstreetmap.org/relation/\(trail.id)") {
         Link(destination:url) { Label(trail.name ?? trail.ref ?? "",systemImage:"figure.hiking") }
        }
       }
       Link("© OpenStreetMap contributors · ODbL",destination:URL(string:"https://www.openstreetmap.org/copyright")!)
      }
     }
     Section("Resultados de Apple Maps") { ForEach(results){p in VStack(alignment:.leading,spacing:6){
     HStack{VStack(alignment:.leading,spacing:3){Text(p.name).font(.headline);Text(p.subtitle).font(.caption).foregroundStyle(.secondary)}
      Spacer();Button{savedStore.toggle(PawlySavedPlace(id:p.id,name:p.name,subtitle:p.subtitle,latitude:p.coordinate.latitude,longitude:p.coordinate.longitude,phone:p.phone))}label:{Image(systemName:savedStore.places.contains(where:{$0.id==p.id}) ? "bookmark.fill":"bookmark").foregroundStyle(PawlyColors.primary)}.buttonStyle(.plain).accessibilityLabel(savedStore.places.contains(where:{$0.id==p.id}) ? Text("Quitar de guardados") : Text("Guardar")).accessibilityValue(Text(verbatim:p.name)).disabled(savedStore.busy)}
     HStack{if let phone=p.phone,!phone.isEmpty,let tel=URL(string:"tel:\(phone.filter{$0.isNumber || $0=="+"})"){Link("Llamar",destination:tel)}
      Spacer();Button("Cómo llegar"){p.mapItem.openInMaps(launchOptions:[MKLaunchOptionsDirectionsModeKey:MKLaunchOptionsDirectionsModeDriving])}
     }.font(.caption.weight(.semibold))
    }.padding(.vertical,4)} }
    if results.isEmpty && trails.isEmpty && !trailLoading && !isSearching{VStack(spacing:8){Image(systemName:"map").font(.largeTitle).foregroundStyle(PawlyColors.primary);Text("Explora cerca de ti").font(.headline);Text("Elige una categoría y una zona para encontrar servicios y lugares pet-friendly.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)}.padding(25).frame(maxWidth:.infinity)}
    }
    }
   }.background(PawlyColors.canvas).navigationTitle("Explorar").toolbar(.hidden,for:.navigationBar)
    .task {
     savedIdeas=Set(UserDefaults.standard.stringArray(forKey:ideaKey) ?? [])
     await savedStore.load();await collections.load()
    }
    .onDisappear { mapSearch.cancel(); locationProvider.cancel() }
    .onChange(of: [category, query, area]) { _ in mapSearch.cancel(); results = []; trails=[]; trailRequest=nil;trailLoading=false;trailError=nil; error = nil }
    .onChange(of: page) { _ in mapSearch.cancel() }
    .task(id: ideaSearch) { if ideaSearch != nil && page == 1 { await search() } }
    .onChange(of:savedIdeas){value in UserDefaults.standard.set(Array(value),forKey:ideaKey)}
    .onReceive(locationProvider.$location){value in
     if nearMe,let value {
      region=MKCoordinateRegion(center:value.coordinate,latitudinalMeters:20000,longitudinalMeters:20000)
      Task {await search()}
     }
    }
  }
 }
 private var ideaKey:String { "pawly.ideas.\(Auth.auth().currentUser?.uid ?? "guest")" }
 @MainActor private func search()async{
  error=nil
  let term=query.trimmingCharacters(in:.whitespacesAndNewlines),place=area.trimmingCharacters(in:.whitespacesAndNewlines)
  let request=MKLocalSearch.Request()
  request.naturalLanguageQuery=[term.isEmpty ? category:term,nearMe ? "":place].filter{!$0.isEmpty}.joined(separator:" ")
  if nearMe {
   guard let coordinate = locationProvider.location?.coordinate else {error="Esperando ubicación. Comprueba el permiso de iOS.";return}
   request.region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 20000, longitudinalMeters: 20000)
  }
  let token=UUID();trailRequest=token
  let includeTrails=category=="Rutas y senderos" && term.isEmpty
  if includeTrails {
   request.naturalLanguageQuery=["senderismo",nearMe ? "" : place].filter{!$0.isEmpty}.joined(separator:" ")
   trailLoading=true;trailError=nil
  }
  async let external:Void = loadTrails(enabled:includeTrails,place:place,token:token)
  defer { if trailRequest==token {trailLoading=false} }
  do{let found = try await mapSearch.results(for: request)
   results=found.prefix(35).map{item in let address=[item.placemark.thoroughfare,item.placemark.locality].compactMap{$0}.joined(separator:", ")
    return PawlyPlaceResult(id:"\(item.placemark.coordinate.latitude):\(item.placemark.coordinate.longitude)",name:item.name ?? "Lugar",subtitle:address,coordinate:item.placemark.coordinate,phone:item.phoneNumber,mapItem:item)}
   if let first=results.first{region=MKCoordinateRegion(center:first.coordinate,span:MKCoordinateSpan(latitudeDelta:0.07,longitudeDelta:0.07))}
   if results.isEmpty && !includeTrails{error="No se han encontrado resultados. Prueba con otra zona o término."}
  } catch is CancellationError { return } catch { self.error="search.error.unavailable" }
  await external
 }
 @MainActor private func loadTrails(enabled:Bool,place:String,token:UUID) async {
  guard enabled else { return }
  do {
   let point:CLLocationCoordinate2D
   if nearMe,let fix=locationProvider.location { point=fix.coordinate }
   else if !place.isEmpty {
    guard let location=try await CLGeocoder().geocodeAddressString(place).first?.location else { throw CLError(.geocodeFoundNoResult) }
    point=location.coordinate
   } else { return }
   guard trailRequest==token,!Task.isCancelled else {return}
   let rows=try await PawlyTrailDirectory.shared.routes(near:point,language:locale.identifier)
   guard trailRequest==token,!Task.isCancelled else {return}
   trails=rows
   if rows.isEmpty { trailError="No hay rutas señalizadas en esta zona." }
  } catch { if trailRequest==token && !Task.isCancelled { trailError="No se pudieron cargar las rutas." } }

 }
}
struct PawlySavedPlacesView:View{
 @StateObject private var store = PawlySavedPlacesStore()
 var body:some View{
  List{
   if store.places.isEmpty{Text("Guarda lugares desde Explorar para tenerlos a mano.").foregroundStyle(.secondary)}
   ForEach(store.places){p in VStack(alignment:.leading,spacing:6){
    Text(p.name).font(.headline);Text(p.subtitle).font(.caption).foregroundStyle(.secondary)
    HStack{Button("Cómo llegar"){let item=MKMapItem(placemark:MKPlacemark(coordinate:CLLocationCoordinate2D(latitude:p.latitude,longitude:p.longitude)));item.name=p.name;item.openInMaps(launchOptions:[MKLaunchOptionsDirectionsModeKey:MKLaunchOptionsDirectionsModeDriving])};Spacer();if let phone=p.phone,!phone.isEmpty,let url=URL(string:"tel:\(phone.filter{$0.isNumber || $0=="+"})"){Link("Llamar",destination:url)}}
   }.padding(.vertical,4).swipeActions{Button(role:.destructive){store.remove(p)}label:{Label("Eliminar",systemImage:"trash")}}}
  }.navigationTitle("Lugares favoritos").task { await store.load() }
 }
}
struct PawlyPlaceResult:Identifiable{let id:String;let name:String;let subtitle:String;let coordinate:CLLocationCoordinate2D;let phone:String?;let mapItem:MKMapItem}

struct PawlyLearningHubView:View{
 @Environment(\.locale) private var locale
 @State private var refresh = 0
 @State private var articles:[PawlyNewsArticle]=[]
 @State private var loading=false
 @State private var error:String?
 @State private var topic="Actualidad"
 @State private var searchText=""
 @AppStorage("pawly.learning.guidesExpanded") private var guidesExpanded=false
 private var matchingGuides:[Int] {
  guides.indices.filter { searchText.isEmpty || [guides[$0].0,guides[$0].1,guides[$0].3].map { PawlyLanguage.text($0, language: locale.identifier) }.joined(separator:" ").localizedCaseInsensitiveContains(searchText) }
 }
 private var matchingArticles:[PawlyNewsArticle] {
  articles.filter { searchText.isEmpty || $0.title.localizedCaseInsensitiveContains(searchText) || $0.source.localizedCaseInsensitiveContains(searchText) }
 }
 private let topics=["Actualidad","Adopción","Comportamiento","Salud","Perros","Gatos"]
 private let guides:[(String,String,String,String)]=[
  ("Adopción responsable","Antes y después de la llegada","heart.fill","Prepara un espacio tranquilo, acuerda responsabilidades, respeta los tiempos de adaptación y concierta una revisión veterinaria. Evita exigir contacto o paseos largos durante los primeros días."),
  ("Comunicación animal","Señales y lenguaje corporal","eye.fill","Observa postura, mirada, orejas, cola y distancia. Bostezos, lamidos de hocico o apartar la cabeza pueden indicar incomodidad. Permite que el animal se aleje y no fuerces interacciones."),
  ("Paseos seguros","Explorar con calma","figure.walk","Usa equipo bien ajustado, identificación y correa segura en zonas no valladas. Aumenta progresivamente duración y dificultad. En calor, prioriza horarios frescos, sombra y agua."),
  ("Salud preventiva","Rutinas que ayudan","cross.case.fill","Registra vacunas, desparasitación, medicación, peso y revisiones. Las pautas deben confirmarse con tu veterinario según especie, edad, entorno y antecedentes."),
  ("Convivencia con niños","Interacciones respetuosas","figure.2.and.child.holdinghands","Supervisa siempre. Enseña a no molestar mientras come, duerme o se refugia. Crea zonas de descanso seguras y deja que el animal inicie el contacto.")
 ]
 var body:some View{
  NavigationStack{ScrollView{VStack(alignment:.leading,spacing:17){
   HStack {
    TextField("Buscar guías o noticias",text:$searchText).textFieldStyle(.roundedBorder)
    Menu {
     ForEach(topics,id:\.self) { t in Button { topic=t } label:{ if topic==t { Label(LocalizedStringKey(t),systemImage:"checkmark") } else { Text(LocalizedStringKey(t)) } } }
    } label:{ Label(LocalizedStringKey(topic),systemImage:"line.3.horizontal.decrease.circle") }.buttonStyle(.bordered)
   }
   DisclosureGroup(isExpanded:$guidesExpanded) {
   ForEach(matchingGuides,id:\.self){index in
    let g=guides[index]
    NavigationLink{PawlyGuideDetailView(title:g.0,subtitle:g.1,icon:g.2,content:g.3)}label:{
    HStack(spacing:12){Image(systemName:g.2).font(.title2).foregroundStyle(PawlyColors.primary).frame(width:45,height:45).background(PawlyColors.mint,in:RoundedRectangle(cornerRadius:14))
     VStack(alignment:.leading,spacing:3){Text(LocalizedStringKey(g.0)).font(.headline).foregroundStyle(.primary);Text(LocalizedStringKey(g.1)).font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
    }.padding(12).background(PawlyColors.canvas,in:RoundedRectangle(cornerRadius:16))
   }.buttonStyle(.plain)}
   if matchingGuides.isEmpty { Text("No hay guías que coincidan.").font(.caption).foregroundStyle(.secondary) }
   } label: { Text("Guías de Pawly").font(.title3.bold()).foregroundStyle(PawlyColors.ink) }
   .padding(13).background(PawlyColors.surface,in:RoundedRectangle(cornerRadius:16))
   HStack{Text(locale.identifier == "ca" || locale.identifier == "eu" ? "Noticias en español" : "Noticias").font(.title3.bold());Spacer();Button("Actualizar"){refresh += 1}.font(.caption.weight(.semibold))}
   if loading{ProgressView().frame(maxWidth:.infinity)}
   if let error{Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.secondary)}
   ForEach(matchingArticles){a in Link(destination:a.url){VStack(alignment:.leading,spacing:5){Text(a.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary);Text(a.source).font(.caption).foregroundStyle(.secondary)}.padding(13).frame(maxWidth:.infinity,alignment:.leading).background(PawlyColors.surface,in:RoundedRectangle(cornerRadius:14))}}
  }.padding(18)}.background(PawlyColors.canvas).navigationTitle("Aprender").task(id: [topic, locale.identifier, String(refresh)]) { await loadNews() }}
 }
 @MainActor private func loadNews()async{
  let edition: (language: String, country: String, query: String)
  switch locale.identifier {
  case "en": edition = ("en", "US", "pets")
  case "fr": edition = ("fr", "FR", "animaux de compagnie")
  case "de": edition = ("de", "DE", "Haustiere")
  case "pt": edition = ("pt", "PT", "animais de estimação")
  default: edition = ("es", "ES", "mascotas")
  }
  var url = URLComponents(string: "https://news.google.com/rss/search")
  let term = topic == "Actualidad" ? edition.query : edition.query + " " + PawlyLanguage.text(topic, language: edition.language)
  url?.queryItems = [URLQueryItem(name: "q", value: term), URLQueryItem(name: "hl", value: edition.language),
                     URLQueryItem(name: "gl", value: edition.country), URLQueryItem(name: "ceid", value: edition.country + ":" + edition.language)]
  guard let endpoint = url?.url else { return }
  loading = true; error = nil
  defer { if !Task.isCancelled { loading = false } }
  do {
   let (data, response) = try await URLSession.shared.data(from: endpoint)
   guard !Task.isCancelled else { return }
   guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
   articles = PawlyRSSParser.parse(data)
   if articles.isEmpty { error = "No hay noticias disponibles ahora." }
  } catch { if !Task.isCancelled { articles = []; self.error = "No se han podido cargar las noticias. Comprueba la conexión." } }
 }
}
struct PawlyGuideDetailView:View{
 let title:String;let subtitle:String;let icon:String;let content:String
 var body:some View{ScrollView{VStack(alignment:.leading,spacing:16){Image(systemName:icon).font(.system(size:38)).foregroundStyle(PawlyColors.primary).frame(width:76,height:76).background(PawlyColors.mint,in:RoundedRectangle(cornerRadius:22));Text(LocalizedStringKey(subtitle)).font(.title3.bold());Text(LocalizedStringKey(content)).font(.body).lineSpacing(5);Text("Información general. Adapta las recomendaciones a tu animal y consulta a profesionales cuando sea necesario.").font(.caption).foregroundStyle(.secondary).padding(14).background(PawlyColors.canvas,in:RoundedRectangle(cornerRadius:14))}.padding(22)}.navigationTitle(LocalizedStringKey(title)).navigationBarTitleDisplayMode(.inline)}
}

private struct PawlyMarketCategory: Identifiable {
 let id: String; let detail: String; let query: String; let icon: String
}

struct PawlyMarketView: View {
 @State private var info = false
 @State private var search = ""
 @State private var category = "Todo"
 @State private var message: String?
 private let categories = [
  PawlyMarketCategory(id:"Pienso y alimentación",detail:"Nutrición diaria y dietas especiales",query:"pienso para perros",icon:"takeoutbag.and.cup.and.straw.fill"),
  PawlyMarketCategory(id:"Comida húmeda",detail:"Texturas y formatos para cada etapa",query:"comida húmeda perros",icon:"fork.knife"),
  PawlyMarketCategory(id:"Snacks y premios",detail:"Premios para entrenar y disfrutar",query:"snacks naturales perros",icon:"heart.fill"),
  PawlyMarketCategory(id:"Juguetes y enriquecimiento",detail:"Olfato, masticación y juego",query:"juguetes enriquecimiento perros",icon:"tennisball.fill"),
  PawlyMarketCategory(id:"Paseo y viaje",detail:"Arneses, correas y accesorios",query:"arneses correas perros",icon:"figure.walk"),
  PawlyMarketCategory(id:"Higiene y cuidado",detail:"Champús, cepillos y limpieza",query:"higiene perros",icon:"drop.fill"),
  PawlyMarketCategory(id:"Camas y descanso",detail:"Camas, mantas y transportines",query:"camas perros",icon:"bed.double.fill")
 ]
 private var visible: [PawlyMarketCategory] { categories.filter { (category == "Todo" || $0.id == category) && (search.isEmpty || $0.id.localizedCaseInsensitiveContains(search) || $0.detail.localizedCaseInsensitiveContains(search)) } }
 var body: some View {
  NavigationStack {
   ScrollView {
    VStack(alignment:.leading,spacing:16) {
     HStack {
      TextField("¿Qué estás buscando?",text:$search).textFieldStyle(.roundedBorder).submitLabel(.search)
       .onSubmit { if !search.trimmingCharacters(in:.whitespaces).isEmpty { openSearch(search) } }
      Menu {
       Picker("Categoría", selection:$category) { ForEach(["Todo"]+categories.map(\.id),id:\.self){Text(LocalizedStringKey($0)).tag($0)} }
      } label: { Image(systemName: category == "Todo" ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
       .accessibilityLabel("Filtrar").accessibilityValue(Text(LocalizedStringKey(category)))
      Button { openSearch(search) } label: { Image(systemName:"magnifyingglass") }.accessibilityLabel("Buscar")
       .disabled(search.trimmingCharacters(in:.whitespaces).isEmpty)
     }
     ForEach(visible) { item in
      Button { openSearch(search.isEmpty ? item.query:search) } label: {
       HStack(spacing:12){Image(systemName:item.icon).font(.title3).foregroundStyle(PawlyColors.primary).frame(width:43,height:43).background(PawlyColors.mint,in:RoundedRectangle(cornerRadius:13));VStack(alignment:.leading,spacing:3){Text(item.id).font(.headline).foregroundStyle(.primary);Text(item.detail).font(.caption).foregroundStyle(.secondary)};Spacer();Image(systemName:"arrow.up.right").foregroundStyle(PawlyColors.primary)}.padding(13).background(PawlyColors.surface,in:RoundedRectangle(cornerRadius:16))
      }.buttonStyle(.plain)
     }
     Text("Compara ingredientes, necesidades veterinarias y precio antes de comprar.").font(.caption).foregroundStyle(.secondary)
     if let message { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary) }
    }.padding(18)
   }.background(PawlyColors.canvas).navigationTitle("Pawly Market").navigationBarTitleDisplayMode(.inline)
    .toolbar { Button { info = true } label: { Image(systemName:"info.circle") }.accessibilityLabel("Información") }
    .alert("Pawly Market", isPresented:$info) { Button("Cerrar") {} } message: { Text("Encuentra productos en tiendas externas. Pawly no procesa pagos ni pedidos.") }
  }
 }
 private func openSearch(_ term:String) {
  var parts=URLComponents(string:"https://www.google.com/search")!;parts.queryItems=[URLQueryItem(name:"tbm",value:"shop"),URLQueryItem(name:"q",value:term)]
  guard let url=parts.url else { message="No se pudo preparar la búsqueda.";return }
  UIApplication.shared.open(url)
 }
}

struct PawlyProfessionalProfile: Identifiable {
 let id: String
 let displayName: String
 let category: String
 let location: String
 let description: String
 let contact: String
 var contactURL: URL? {
  let value = contact.trimmingCharacters(in:.whitespacesAndNewlines)
  guard !value.isEmpty else { return nil }
  if value.contains("@"), let url = URL(string:"mailto:\(value)") { return url }
  if value.range(of:"^[+0-9() .-]+$",options:.regularExpression) != nil {
   let digits = value.filter { $0.isNumber || $0 == "+" }
   return URL(string:"tel:\(digits)")
  }
  if let url = URL(string:value), ["https","http"].contains(url.scheme?.lowercased() ?? "") { return url }
  return nil
 }
}

struct PawlyProfessionalDirectoryView: View {
 @Environment(\.locale) private var locale
 @StateObject private var locationProvider=PawlyLocationProvider()
 @State private var nearMe=false
 @State private var category="Veterinario"
 @State private var query=""
 @State private var area=""
 @State private var results:[MKMapItem]=[]
 @State private var pawlyProfessionals:[PawlyProfessionalProfile]=[]
 @StateObject private var mapSearch = PawlyPlaceSearch()
 private var busy: Bool { mapSearch.searching }
 @State private var directoryRequest=UUID()
 @State private var loadingPawly=false
 @State private var message:String?
 private let categories=["Veterinario","Urgencias veterinarias","Adiestramiento","Peluquería canina","Guardería para mascotas","Fisioterapia","Nutrición animal","Tiendas de mascotas"]
 var body:some View {
  NavigationStack {
   VStack(spacing:0) {
    Form {
     PawlyDirectoryMap(pins:results.enumerated().map { index,item in
      PawlyDirectoryPin(id:String(index),name:item.name ?? "Profesional",coordinate:item.placemark.coordinate)
     }) { id in if let n=Int(id), results.indices.contains(n) { results[n].openInMaps() } }
     Section("Encuentra profesionales cerca") {
      Picker("Servicio",selection:$category){ForEach(categories,id:\.self){Text(LocalizedStringKey($0))}}
      TextField("Ciudad o zona",text:$area).onChange(of:area){_ in nearMe=false}
      TextField("Nombre o servicio concreto",text:$query)
      Button { nearMe=true;locationProvider.request() } label:{Label("Buscar cerca de mi ubicación",systemImage:"location.circle")}
       .buttonStyle(.borderless).disabled(busy)
    if let locationMessage=locationProvider.message { Text(LocalizedStringKey(locationMessage)).font(.caption).foregroundStyle(.secondary) }
      Button { Task { await search() } } label:{HStack{Spacer();if busy{ProgressView()};Label("Buscar en Mapas",systemImage:"magnifyingglass");Spacer()}}.disabled(busy)
     }
     if let message { Section { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary) } }
     Section("Profesionales de Pawly") {
      if loadingPawly { ProgressView("Buscando profesionales de Pawly…") }
      else if pawlyProfessionals.isEmpty { Text("Todavía no hay perfiles profesionales públicos de esta categoría.").font(.caption).foregroundStyle(.secondary) }
      ForEach(pawlyProfessionals) { professional in
       VStack(alignment:.leading,spacing:5) {
        NavigationLink { PawlyPublicProfile(userID:professional.id) } label:{Text(professional.displayName).font(.headline)}
        Text([PawlyLanguage.text(professional.category, language: locale.identifier), professional.location].filter { !$0.isEmpty }.joined(separator:" · "))
         .font(.caption).foregroundStyle(.secondary)
        if !professional.description.isEmpty { Text(professional.description).font(.subheadline) }
        if !professional.contact.isEmpty {
         Link(destination: professional.contactURL ?? URL(string:"https://pawly.app")!) {
          Label(professional.contact,systemImage:"paperplane")
         }.font(.caption.weight(.semibold))
        }
       }.padding(.vertical,4)
      }
     }
     Section("Resultados de Apple Maps") {
      if results.isEmpty && !busy { Text("Busca un servicio para ver opciones de Apple Maps.").font(.caption).foregroundStyle(.secondary) }
      ForEach(Array(results.enumerated()),id:\.offset) { _,item in
       Button { item.openInMaps() } label:{VStack(alignment:.leading,spacing:4){Text(item.name ?? "Profesional").font(.headline).foregroundStyle(.primary);Text(item.placemark.title ?? item.placemark.locality ?? "Dirección no disponible").font(.caption).foregroundStyle(.secondary);Label("Abrir en Mapas",systemImage:"arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(PawlyColors.primary)}}.padding(.vertical,4)
      }
     }
    }
   }.navigationTitle("Profesionales").navigationBarTitleDisplayMode(.inline).task { nearMe=true;locationProvider.request();await loadPawlyProfessionals() }
    .onDisappear { mapSearch.cancel(); locationProvider.cancel() }
    .onChange(of: [category, query, area]) { _ in mapSearch.cancel(); results = []; message = nil }
    .onChange(of:category){_ in Task { await loadPawlyProfessionals() }}
    .onReceive(locationProvider.$location){value in if nearMe && value != nil { Task { await search() } } }
  }
 }
 @MainActor private func loadPawlyProfessionals() async {
  guard Auth.auth().currentUser != nil else { return }
  let token = UUID()
  directoryRequest = token
  let wanted = category.lowercased()
  loadingPawly = true
  defer { if directoryRequest == token { loadingPawly = false } }
  do {
   let snapshot = try await Firestore.firestore().collection("users")
    .whereField("isPublic",isEqualTo:true).whereField("accountType",isEqualTo:"professional").limit(to:100).getDocuments()
   var profiles: [PawlyProfessionalProfile] = snapshot.documents.compactMap { document in
    let data = document.data()
    guard data["accountType"] as? String == "professional" else { return nil }
    let category = data["professionalCategory"] as? String ?? ""
    let location = data["professionalLocation"] as? String ?? ""
    let description = data["professionalDescription"] as? String ?? ""
    let displayName = data["displayName"] as? String ?? data["username"] as? String ?? "Profesional"
    let publicContact = data["professionalPublicContact"] as? String ?? ""
    return PawlyProfessionalProfile(
     id: document.documentID, displayName: displayName, category: category,
     location: location, description: description, contact: publicContact
    )
   }
   .filter { wanted.isEmpty || $0.category.localizedCaseInsensitiveContains(wanted) || wanted.contains($0.category.lowercased()) }
   .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
   let professionalIDs = profiles.indices.filter { profiles[$0].contact.isEmpty }
   for index in professionalIDs {
    let profile = snapshot.documents.first(where: { $0.documentID == profiles[index].id })
    guard profile?.get("professionalContactPublic") as? Bool == true else { continue }
    let privateDoc = try await Firestore.firestore().collection("users").document(profiles[index].id)
     .collection("privateData").document("professionalContact").getDocument()
    let contact = privateDoc.get("value") as? String ?? ""
    if !contact.isEmpty {
     profiles[index] = PawlyProfessionalProfile(
      id: profiles[index].id,
      displayName: profiles[index].displayName,
      category: profiles[index].category,
      location: profiles[index].location,
      description: profiles[index].description,
      contact: contact
     )
    }
   }
   guard directoryRequest == token, !Task.isCancelled else { return }
   pawlyProfessionals = profiles
  } catch {
   guard directoryRequest == token, !Task.isCancelled else { return }
   message = "No se pudieron cargar los perfiles de Pawly: \(PawlyServiceMessage.key(for: error))"
  }
 }

 @MainActor private func search() async {
  message=nil
  let term=query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? category:query
  let request=MKLocalSearch.Request()
  request.naturalLanguageQuery=nearMe ? term : [term,area].filter{!$0.isEmpty}.joined(separator:" ")
  if nearMe {
   guard let coordinate=locationProvider.location?.coordinate else { message="Esperando la ubicación. Comprueba el permiso de iOS.";return }
   request.region=MKCoordinateRegion(center:coordinate,latitudinalMeters:20000,longitudinalMeters:20000)
  }
  do { results=try await mapSearch.results(for: request); if results.isEmpty{message="No se encontraron resultados. Prueba otra zona o servicio."} }
  catch is CancellationError { return }
  catch { message="search.error.unavailable" }
 }
}

struct PawlyLostPetView: View {
 @EnvironmentObject private var session:PawlySession
 @EnvironmentObject private var pets:PawlyPetStore
 @StateObject private var community=PawlyCommunityStore()
 @StateObject private var locationProvider=PawlyLocationProvider()
 @State private var name=""
 @State private var breed=""
 @State private var area=""
 @State private var lastSeen=""
 @State private var contact=""
 @State private var details=""
 @StateObject private var attachment = PawlyAttachmentDraft(maximumDuration: 60)
 @State private var published = false
 @State private var busy=false
 @State private var choosingArea = false
 @State private var locatedAddress = ""
 @State private var savingSubscription=false
 @State private var status:String?
 @State private var error:String?
 @State private var receiveNearbyAlerts=false
 @State private var alertRadius=10
 @State private var subscriptionLocation:CLLocationCoordinate2D?
 @State private var lostLocation:CLLocationCoordinate2D?
 @State private var confirmedZone: PawlyLostPetSubscription?
 @State private var town = ""
 @State private var subscriptionError: String?
 @State private var subscriptionSaved=false
 @State private var posterImage: UIImage?
 @State private var posterURL:URL?
 @State private var showingPosterActions=false
 @State private var generatingPoster=false
 @State private var includeContact=false
 @Environment(\.locale) private var posterLocale
 @Environment(\.dismiss) private var dismiss
 private var posterPreferenceKey:String { "pawly.lostPet.\(session.user?.uid ?? "guest").alertsExpanded" }

 var body:some View {
  NavigationStack {
   Form {
    Section("Datos del aviso") {
     if let pet=pets.selectedPet {
      Button(pet.name){name=pet.name;breed=pet.breed;details=pet.description}.foregroundStyle(PawlyColors.primary)
     }
     TextField("Nombre de la mascota",text:$name)
     TextField("Especie o raza (opcional)",text:$breed)
     TextField("Zona donde se perdió",text:$area)
     TextField("Cuándo se vio por última vez",text:$lastSeen)
     TextField("Teléfono o contacto (opcional)",text:$contact).keyboardType(.phonePad)
     if !contact.isEmpty { Toggle("Compartir el contacto en el cartel y el aviso", isOn: $includeContact) }
     TextField("Rasgos y otra información útil",text:$details,axis:.vertical).lineLimit(3...7)
     PawlyAttachmentPicker(draft: attachment)
     if posterURL != nil {
      if let posterImage { Image(uiImage: posterImage).resizable().scaledToFit().frame(maxHeight: 260).accessibilityLabel("Cartel de mascota perdida").pawlyPhoto(posterURL) }
      Button { showingPosterActions=true } label: {
       Label("Compartir cartel JPG",systemImage:"square.and.arrow.up")
      }
      Button("Volver a crear el cartel") { Task { await generatePoster() } }
       .disabled(generatingPoster)
     } else {
      Button {
       Task { await generatePoster() }
      } label: {
       HStack {
        if generatingPoster { ProgressView() }
        Label("Crear cartel para compartir",systemImage:"photo.badge.arrow.down")
       }
      }
      .disabled(generatingPoster || name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ||
                attachment.loading)
     }
    }
    Section("Ubicación aproximada del aviso") {
     Text("La zona del aviso se localiza a partir de la dirección o barrio que escribas. Pawly redondea la posición a una celda de aproximadamente 1 km antes de guardarla.")
      .font(.caption).foregroundStyle(.secondary)
     Button { choosingArea = true } label: {
      Label(lostLocation == nil ? "Localizar la zona del aviso" : "Cambiar ubicación en el mapa", systemImage: "mappin.and.ellipse")
     }.accessibilityIdentifier("lost.selectArea")
      .accessibilityValue(Text(verbatim: lostLocation.map { PawlyMapPoint.label($0, approximate: true) } ?? ""))
     if let lostLocation {
      PawlyLostAreaMap(coordinate: lostLocation, name: area).id(PawlyMapPoint.label(lostLocation, approximate: true))
     }
    }
    Section {
     PawlyPersistentDisclosureGroup(
      title:"Alertas de mascotas perdidas cerca de ti",
      subtitle:receiveNearbyAlerts ? "Activadas · radio de \(alertRadius) km":"Desactivadas",
      icon:"bell.badge",
      storageKey:posterPreferenceKey,
      defaultExpanded:false
     ) {
      Toggle("Quiero recibir avisos de mi zona",isOn:$receiveNearbyAlerts)
       .onChange(of:receiveNearbyAlerts){enabled in
        subscriptionSaved=false
        if !enabled { locationProvider.cancel() }
       }
      Picker("Radio de recepción",selection:$alertRadius) {
       ForEach([5,10,20,30,50,100],id:\.self){Text("\($0) km").tag($0)}
      }.onChange(of:alertRadius){_ in subscriptionSaved=false}
      Text("Solo se enviarán alertas si otra persona también ha activado esta función y el aviso está dentro del radio. Tu posición exacta no se comparte.")
       .font(.caption).foregroundStyle(.secondary)
      Button { subscriptionError=nil; locationProvider.request() } label: {
       HStack {
        if locationProvider.pending || savingSubscription { ProgressView() }
        Label("Actualizar mi ubicación aproximada", systemImage:"location.circle")
       }
      }.disabled(!receiveNearbyAlerts || locationProvider.pending || savingSubscription)
      if let message = subscriptionError ?? locationProvider.message { Text(LocalizedStringKey(message)).font(.caption) }
      if let zone = confirmedZone {
       let coordinate = CLLocationCoordinate2D(latitude: zone.latitude, longitude: zone.longitude)
       LabeledContent("Zona guardada", value: town.isEmpty ? PawlyMapPoint.label(coordinate, approximate: true) : town)
       if let date = zone.updatedAt { LabeledContent("Última actualización", value: date.formatted(date:.abbreviated,time:.shortened)) }
      }
      Button {
       Task { await saveSubscription() }
      } label: {
       HStack {
        if savingSubscription { ProgressView() }
        Text(subscriptionSaved ? "Preferencias guardadas":"Guardar preferencias de alertas")
       }
      }.disabled(savingSubscription || (receiveNearbyAlerts && subscriptionLocation == nil))
     }
     .id(posterPreferenceKey)
    }
    Section {
     Button {
      Task { await publish() }
     } label: {
      HStack { Spacer();if busy{ProgressView()};Text(busy ? "Publicando aviso…":"Publicar aviso en Comunidad");Spacer() }
     }
     .disabled(published || attachment.loading || attachment.error != nil || busy || name.trimmingCharacters(in:.whitespaces).isEmpty ||
               area.trimmingCharacters(in:.whitespaces).isEmpty ||
               details.trimmingCharacters(in:.whitespaces).isEmpty)
    }
    if let status { Section { Text(LocalizedStringKey(status)).font(.caption).foregroundStyle(PawlyColors.primary) } }
    if let error { Section { Text(LocalizedStringKey(error)).font(.caption).foregroundStyle(.red) } }
    Section {
     Text("El aviso queda publicado en Comunidad. Las notificaciones por proximidad requieren que el servicio Cloudflare esté desplegado y que las personas cercanas hayan dado su consentimiento.")
      .font(.caption).foregroundStyle(.secondary)
    }
   }
   .disabled(busy || generatingPoster)
   .buttonStyle(.borderless)
   .navigationTitle("Mascota perdida")
   .navigationBarTitleDisplayMode(.inline)
   .toolbar {
    ToolbarItem(placement:.topBarTrailing) {
     Button("Cerrar") { dismiss() }
    }
   }
   .sheet(isPresented: $showingPosterActions) { if let posterImage { PawlyPosterShareSheet(image: posterImage) } }
   .onReceive(attachment.$thumbnail) { _ in posterURL = nil }
   .onChange(of:name){_ in posterURL=nil}
   .onChange(of:breed){_ in posterURL=nil}
   .sheet(isPresented: $choosingArea) {
    PawlyMapPointPicker(query: area, point: lostLocation, title: "Ubicación aproximada del aviso", approximate: true) { label, point in
     locatedAddress = label; area = label; lostLocation = point; error = nil
    }
   }
   .onChange(of:area){ value in posterURL=nil; if value != locatedAddress { lostLocation=nil } }
   .onChange(of:lastSeen){_ in posterURL=nil}
   .onChange(of:details){_ in posterURL=nil}
   .onChange(of:contact){_ in posterURL=nil;includeContact=false}
   .onChange(of:includeContact){_ in posterURL=nil}
   .onReceive(locationProvider.$location){location in
    if receiveNearbyAlerts, let location { subscriptionLocation=PawlyMapPoint.approximate(location.coordinate);subscriptionSaved=false; Task { await saveSubscription() } }
   }
   .task { await loadSubscription() }
   .task(id: confirmedZone.map { "\($0.latitude),\($0.longitude)" }) {
    town=""
    guard let zone=confirmedZone else { return }
    let mark=try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude:zone.latitude,longitude:zone.longitude)).first
    if !Task.isCancelled { town=mark?.locality ?? mark?.subAdministrativeArea ?? "" }
   }
   .onDisappear { locationProvider.cancel() }
  }
 }

 @MainActor private func generatePoster() async {
  guard !generatingPoster, !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return }
  generatingPoster=true
  defer { generatingPoster=false }
  do {
   var image = await attachment.posterPhoto()
   if image == nil, let pet = pets.selectedPet, name == pet.name,
      let url = URL(string: pet.photoURL), url.scheme == "https",
      let (bytes, response) = try? await URLSession.shared.data(from: url),
      (response as? HTTPURLResponse)?.statusCode == 200 { image = UIImage(data: bytes) }
   let poster=PawlyLostPetPoster(
    name:name,
    breed:breed,
    area:area,
    lastSeen:lastSeen,
    description:details,
    contact:includeContact ? contact : "",
    photo:image
   )
   let renderer=ImageRenderer(content:poster.environment(\.locale, posterLocale))
   renderer.scale=3
   guard let rendered=renderer.uiImage,let data=rendered.jpegData(compressionQuality:0.92) else {
    throw NSError(domain:"PawlyPoster",code:1,userInfo:[NSLocalizedDescriptionKey:"No se pudo generar la imagen del cartel."])
   }
   let directory=FileManager.default.temporaryDirectory.appendingPathComponent("PawlyShared",isDirectory:true)
   try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
   let safeName=name.replacingOccurrences(of:"[^A-Za-z0-9_-]",with:"_",options:.regularExpression)
   let url=directory.appendingPathComponent("pawly-se-busca-\(safeName.isEmpty ? "mascota":safeName)-\(UUID().uuidString).jpg")
   try data.write(to:url,options:.atomic)
   posterImage=rendered
   posterURL=url
   error=nil
   status="Cartel creado en este dispositivo. Puedes compartir el JPG."
  } catch {
   self.error=PawlyServiceMessage.key(for: error)
  }
 }

 @MainActor private func loadSubscription() async {
  do {
   if let saved=try await community.loadLostPetSubscription() {
    confirmedZone=saved
    receiveNearbyAlerts=saved.enabled
    alertRadius=saved.radiusKm
    subscriptionLocation=CLLocationCoordinate2D(latitude:saved.latitude,longitude:saved.longitude)
    subscriptionSaved=true
   }
  } catch let loadError { subscriptionError=PawlyServiceMessage.key(for:loadError) }
 }

 @MainActor private func saveSubscription() async {
  guard !savingSubscription else { return }; subscriptionError=nil
  savingSubscription=true
  defer { savingSubscription=false }
  do {
   if receiveNearbyAlerts {
    guard let coordinate = subscriptionLocation else {
     error = "Permite el acceso a la ubicación para guardar las alertas."
     return
    }
    try await community.saveLostPetSubscription(enabled: true, radiusKm: alertRadius, latitude: coordinate.latitude, longitude: coordinate.longitude)
    confirmedZone = try await community.loadLostPetSubscription()
   } else {
    try await community.disableLostPetSubscription()
    subscriptionLocation = nil; confirmedZone=nil
    locationProvider.cancel()
   }
   subscriptionSaved=true
   error=nil
   status="Preferencias de alertas guardadas."
  } catch let saveError { subscriptionError=PawlyServiceMessage.key(for:saveError) }
 }

 @MainActor private func publish() async {
  guard let uid=session.user?.uid else {
   error="Inicia sesión para publicar el aviso."
   return
  }
  busy=true
  defer { busy=false }
  status=nil
  error=nil
  do {
   let media = try await attachment.upload(owner: uid, forPost: true)
   let message="MASCOTA PERDIDA · \(name)\nZona: \(area)\nÚltima vez vista: \(lastSeen.isEmpty ? "No indicada":lastSeen)\nContacto: \(!includeContact || contact.isEmpty ? "No indicado":contact)\n\n\(details)"
   let postID=try await community.publish(text:message,petName:name,category:"LOST",imageURL:media.image,videoURL:media.video,lostArea:lostLocation)
   published = true
   guard let lostLocation else {
    status="La publicación se ha creado, pero no se han enviado alertas por proximidad porque falta localizar la zona del aviso."
    return
   }
   do {
    let delivered=try await community.publishLostPetAlert(postID:postID,dogName:name,coordinate:lostLocation)
    status=delivered > 0
      ? "Aviso publicado. Se han entregado \(delivered) notificaciones push a dispositivos cercanos."
      : "Aviso publicado y zona registrada. No había dispositivos cercanos habilitados para recibir alertas."
   } catch {
    status="Aviso publicado. No se pudo confirmar el envío de alertas cercanas."
   }
  } catch let publishError { self.error=PawlyServiceMessage.key(for: publishError) }
 }
}

struct PawlyNewsArticle:Identifiable{let id:String;let title:String;let url:URL;let source:String}
final class PawlyRSSParser:NSObject,XMLParserDelegate{
 private var articles:[PawlyNewsArticle]=[];private var current:[String:String]=[:];private var buffer=""
 static func parse(_ data:Data)->[PawlyNewsArticle]{let parser=XMLParser(data:data),delegate=PawlyRSSParser();parser.delegate=delegate;parser.parse();return delegate.articles}
 func parser(_ parser:XMLParser,didStartElement elementName:String,namespaceURI:String?,qualifiedName qName:String?,attributes attributeDict:[String:String]=[:]){if elementName=="item"{current=[:]};buffer=""}
 func parser(_ parser:XMLParser,foundCharacters string:String){buffer+=string}
 func parser(_ parser:XMLParser,didEndElement elementName:String,namespaceURI:String?,qualifiedName qName:String?){
  if ["title","link","source"].contains(elementName){current[elementName]=(current[elementName] ?? "")+buffer}
  if elementName=="item",let title=current["title"],let link=current["link"],let url=URL(string:link){articles.append(PawlyNewsArticle(id:link,title:title,url:url,source:current["source"] ?? "Google News"))}
  buffer=""
 }
}
