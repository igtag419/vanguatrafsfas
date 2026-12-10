/* Portal Vanguardia - cliente inicial. La autorización real se aplica en Supabase (RLS + funciones SQL). */
(() => {
  const cfg = window.PORTAL_CONFIG || {};
  const $ = (s) => document.querySelector(s);
  const authView = $("#auth-view"), appView = $("#app-view"), publicRankingView = $("#public-ranking-view"), content = $("#content-area");
  let supabase = null, currentUser = null, profile = null, activePage = "home", publicRankingKind = "soldier", soundReady = false, presenceTimer=null, requestChannel=null, availabilityPollTimer=null;
  const nav = [
    ["home","Inicio","house"],["soldier-ranking","Rango general","trophy"],["officer-ranking","Oficiales de La Vanguardia","shield"],["own-rank","Rango propio","medal"],["request","Solicitar Formación Básica","graduation-cap"],["requests","Solicitudes","inbox"],["messages","Reportes privados","mail"],["management","Administración","settings"]
  ];
  const esc = (v="") => String(v).replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
  const ADMIN_ROLES = ["director","subdirector","unit_director","maintenance"];
  const STAFF_ROLES = ["officer","director","subdirector","unit_director"];
  const isDirector = () => ADMIN_ROLES.includes(profile?.role);
  // Director de unidad (incluye el rol legado "director"), Subdirector y Mantenimiento.
  const canDeleteProfiles = () => ["unit_director","director","subdirector","maintenance"].includes(profile?.role);
  const isOfficer = () => STAFF_ROLES.includes(profile?.role);
  const isStaff = () => isOfficer() || profile?.role === "maintenance";
  const say = (m, bad=false) => { const el=$("#auth-message"); if(el){el.textContent=m;el.style.color=bad?"#9c4434":"#466448";} };
  const db = () => supabase;
  function showAuth(){authView.classList.remove("hidden");appView.classList.add("hidden");publicRankingView.classList.add("hidden");$("#logout-btn").classList.add("hidden");}
  async function showApp(){
    authView.classList.add("hidden");publicRankingView.classList.add("hidden");appView.classList.remove("hidden");$("#logout-btn").classList.remove("hidden");
    $("#user-label").textContent=profile?.display_name||profile?.username||"miembro";
    $("#welcome-title").textContent=`Bienvenido, ${profile?.display_name||"miembro"}`;
    $("#welcome-subtitle").textContent="La Vanguardia · Dirección de Seguridad";
    $("#rank-chip").textContent=profile?.role==="maintenance"?"Mantenimiento":(profile?.rank_name||"Rango pendiente");
    buildNav(); await renderPage(activePage);
    subscribeProfileChanges();
    if(isOfficer()){subscribeRequests();await startPresence();}
    else{subscribeRecruitAcceptance();await showLatestRecruitAcceptance();}
  }
  function allowedPages(){
    if(!profile) return [];
    if(isStaff()) return ["home","soldier-ranking","officer-ranking","requests","messages","management"];
    if(!profile.training_completed) return ["officer-ranking","request"];
    return ["home","own-rank","soldier-ranking","officer-ranking","messages"];
  }
  function buildNav(){
    const pages=allowedPages(); $("#main-nav").innerHTML=nav.filter(n=>pages.includes(n[0])).map(n=>`<button class="nav-item ${activePage===n[0]?"active":""}" data-page="${n[0]}">${n[1]}</button>`).join("");
    $("#main-nav").querySelectorAll("[data-page]").forEach(b=>b.onclick=()=>{activePage=b.dataset.page;buildNav();renderPage(activePage)});
  }
  async function renderPage(page){
    if(page!=="request")stopAvailabilityPolling();
    if(!allowedPages().includes(page)){activePage=allowedPages()[0]||"home";return renderPage(activePage);}
    const views={
      home:homePage, "own-rank":ownRankPage, "soldier-ranking":()=>rankingPage("soldier"), "officer-ranking":()=>rankingPage("officer"),
      request:requestPage,requests:requestsPage,messages:messagesPage,management:managementPage
    };
    content.innerHTML='<div class="content-card"><p class="muted">Cargando…</p></div>';
    try{content.innerHTML=await views[page]();wirePage(page);}catch(e){content.innerHTML=`<div class="content-card"><h2>No se pudo cargar esta sección</h2><p>${esc(e.message)}</p></div>`;}
  }
  function initials(name=""){
    return String(name).trim().split(/\\s+/).slice(0,2).map(x=>x[0]||"").join("").toUpperCase()||"PV";
  }
  const AVATAR_BUCKET = "officer-avatars";
  function avatarPublicUrl(path){
    if(!path) return null;
    // Compatibilidad visual con imágenes antiguas; las nuevas se guardan como rutas del Storage.
    if(/^https:\/\//i.test(path)) return path;
    const {data}=db().storage.from(AVATAR_BUCKET).getPublicUrl(path);
    return data?.publicUrl||null;
  }
  function avatarMarkup(path,name,extraClass=""){
    const url=avatarPublicUrl(path);
    const fallback=`<span class="avatar-fallback" ${url?"hidden":""}>${esc(initials(name))}</span>`;
    return `<span class="officer-avatar ${extraClass}">${url?`<img src="${esc(url)}" alt="Imagen de ${esc(name)}" loading="lazy" onerror="this.hidden=true;this.nextElementSibling.hidden=false">`:""}${fallback}</span>`;
  }
  async function homePage(){
    const {data:msgs}=await db().from("private_messages").select("id").eq("recipient_id",currentUser.id).eq("read_at",null);
    const availability=isOfficer()?`<section class="availability-panel"><h3>Disponibilidad para solicitudes</h3><p id="availability-status" class="muted small">Estado actual: <strong>${profile.available?"Disponible":"No disponible"}</strong></p><button id="availability-button" class="button ${profile.available?"danger":"primary"}" type="button">${profile.available?"Desactivar disponibilidad":"Activar disponibilidad"}</button><p class="muted small">Tu presencia se renueva automáticamente mientras mantengas la conexión. Si cierras el navegador o pierdes la conexión, dejarás de aparecer al caducar la señal.</p></section>`:"";
    const photo=`<section class="availability-panel avatar-editor"><h3>Mi imagen de representación</h3><p class="muted small">Selecciona una imagen desde tu dispositivo. Se almacenará de forma segura en el almacenamiento del portal.</p><div class="avatar-editor-row">${avatarMarkup(profile.photo_url,profile.display_name,"avatar-large")}<div class="avatar-fields"><label for="photo-file">Subir imagen</label><input id="photo-file" type="file" accept="image/png,image/jpeg,image/webp,image/gif"><p class="muted small">Formatos: PNG, JPG, WEBP o GIF. Tamaño máximo: 5 MB.</p><p id="photo-error" class="message" aria-live="polite"></p><div class="row-actions"><button id="photo-save" class="button primary" type="button">Subir y guardar</button><button id="photo-remove" class="button secondary" type="button">Eliminar imagen</button></div></div></div><p id="photo-status" class="message" aria-live="polite"></p></section>`;
    return `<div class="content-card"><p class="eyebrow">PORTAL VANGUARDIA</p><h2>Panel de miembro</h2><div class="grid-two"><div class="stat">Tu rango<strong>${esc(profile.rank_name||"Pendiente")}</strong></div><div class="stat">Puntos<strong>${profile.points||0}</strong></div></div><p class="muted small">Tienes ${msgs?.length||0} reporte(s) privado(s) sin leer.</p>${photo}${availability}</div>`;
  }
  async function ownRankPage(){return `<div class="content-card"><h2>Rango propio</h2><div class="grid-two"><div class="stat">Rango actual<strong>${esc(profile.rank_name||"Pendiente")}</strong></div><div class="stat">Puntos acumulados<strong>${profile.points||0}</strong></div></div><p class="muted">Tu rango se actualiza automáticamente al cambiar tus puntos.</p></div>`;}
  async function rankingPage(kind){
    // La vista pública expone solo campos de clasificación y excluye maintenance en SQL.
    const roleFilter=kind==="officer"?STAFF_ROLES:["ranker","soldier"];
    const {data,error}=await db().from("public_rankings").select("display_name,rank_name,points,branch,role").in("role",roleFilter).order("points",{ascending:false}).order("display_name",{ascending:true});
    if(error) throw error;
    const rows=(data||[]).map((p,i)=>`<tr><td>${i+1}</td><td>${esc(p.display_name)}</td><td>${esc(p.rank_name||"Sin rango")}</td><td>${p.points||0}</td><td>${p.branch==="seguridad"?"Dirección de Seguridad":"Ejército de Tierra"}</td></tr>`).join("");
    return `<div class="content-card"><h2>${kind==="officer"?"Oficiales de La Vanguardia":"Rango general · Soldados"}</h2><div class="table-wrap"><table><thead><tr><th>#</th><th>Miembro</th><th>Rango</th><th>Puntos</th><th>Rama</th></tr></thead><tbody>${rows||'<tr><td colspan="5">Todavía no hay miembros clasificados.</td></tr>'}</tbody></table></div></div>`;
  }
  function showPublicRanking(){
    authView.classList.add("hidden");appView.classList.add("hidden");publicRankingView.classList.remove("hidden");$("#logout-btn").classList.add("hidden");$("#user-label").textContent="";
    loadPublicRanking(publicRankingKind);
  }
  async function loadPublicRanking(kind){
    publicRankingKind=kind;
    document.querySelectorAll("[data-public-ranking]").forEach(b=>b.classList.toggle("active",b.dataset.publicRanking===kind));
    const target=$("#public-ranking-content");target.innerHTML='<p class="muted">Cargando clasificación…</p>';
    try{target.innerHTML=await rankingPage(kind);}catch(e){target.innerHTML=`<p class="message">No se pudo cargar el ranking: ${esc(e.message)}. Comprueba que la migración de rankings públicos esté aplicada en Supabase.</p>`;}
  }
  async function getAvailableOfficers(){
    const {data,error}=await db().from("available_officers").select("display_name,photo_url");
    if(error) throw error;
    return data||[];
  }
  function availableOfficerCards(officers){
    if(!officers.length)return `<p class="empty" role="status">Actualmente no hay oficiales disponibles. Inténtalo de nuevo más tarde.</p>`;
    return `<div class="officer-card-grid">${officers.map(o=>`<article class="officer-card">${avatarMarkup(o.photo_url,o.display_name)}<div class="officer-card-info"><strong>${esc(o.display_name)}</strong><span class="pill">Disponible</span></div></article>`).join("")}</div>`;
  }
  async function requestPage(){
    const officers=await getAvailableOfficers();
    return `<div class="content-card"><h2>Solicitar Formación Básica</h2><p>Envía una solicitud. Los oficiales disponibles serán notificados.</p><form id="training-form" class="stack"><label>Nombre o identificación<input name="identity" required maxlength="80"></label><label>Usuario de Roblox<input name="roblox_username" required maxlength="60"></label><button class="button primary">Enviar solicitud</button></form><p id="request-result" class="message" aria-live="polite"></p><h3>Oficiales disponibles</h3><div id="available-officers-list">${availableOfficerCards(officers)}</div><p class="muted small">La lista se actualiza automáticamente.</p></div>`;
  }
  async function refreshAvailableOfficers(){
    const target=$("#available-officers-list");
    if(!target||activePage!=="request")return;
    try{target.innerHTML=availableOfficerCards(await getAvailableOfficers());}
    catch(e){target.innerHTML=`<p class="empty">No se pudo actualizar la lista: ${esc(e.message)}</p>`;}
  }
  function startAvailabilityPolling(){
    if(availabilityPollTimer)clearInterval(availabilityPollTimer);
    availabilityPollTimer=setInterval(refreshAvailableOfficers,8000);
  }
  function stopAvailabilityPolling(){
    if(availabilityPollTimer){clearInterval(availabilityPollTimer);availabilityPollTimer=null;}
  }
  async function requestsPage(){
    const {data,error}=await db().from("training_requests").select("id,identity,roblox_username,status,created_at,assigned_officer_id").order("created_at",{ascending:false});
    if(error) throw error;
    const rows=(data||[]).map(r=>`<tr><td>${esc(r.identity)}</td><td>${esc(r.roblox_username)}</td><td>${esc(r.status)}</td><td>${new Date(r.created_at).toLocaleString("es-ES")}</td><td><div class="row-actions">${r.status==="pending"&&isOfficer()?`<button class="button primary" data-accept="${r.id}">Aceptar</button>`:""}${r.status==="accepted"&&r.assigned_officer_id===currentUser.id?`<button class="button primary" data-finish="${r.id}">Marcar finalizado</button>`:""}</div></td></tr>`).join("");
    return `<div class="content-card"><h2>Solicitudes de formación</h2><p class="muted small">Al aceptar, la solicitud queda asignada a ti. Al finalizar, se conceden cinco puntos una sola vez.</p><div class="table-wrap"><table><thead><tr><th>Identidad</th><th>Roblox</th><th>Estado</th><th>Fecha</th><th>Acción</th></tr></thead><tbody>${rows||'<tr><td colspan="5">No hay solicitudes.</td></tr>'}</tbody></table></div></div>`;
  }
  async function messagesPage(){
    const {data,error}=await db().from("private_messages").select("id,sender_id,recipient_id,subject,body,created_at,read_at").or(`sender_id.eq.${currentUser.id},recipient_id.eq.${currentUser.id}`).order("created_at",{ascending:false});
    if(error) throw error;
    const people=await db().from("staff_directory").select("id,display_name");
    const opts=(people.data||[]).map(p=>`<option value="${p.id}">${esc(p.display_name)}</option>`).join("");
    const list=(data||[]).map(m=>`<article class="message-item ${!m.read_at&&m.recipient_id===currentUser.id?"unread":""}"><strong>${esc(m.subject)}</strong><p>${esc(m.body)}</p><small>${m.sender_id===currentUser.id?"Enviado":"Recibido"} · ${new Date(m.created_at).toLocaleString("es-ES")}</small>${!m.read_at&&m.recipient_id===currentUser.id?` <button class="button secondary" data-read="${m.id}">Marcar leído</button>`:""}</article>`).join("");
    return `<div class="content-card"><h2>Reportes privados</h2><form id="message-form" class="stack"><label>Enviar a un oficial<select name="recipient_id" required><option value="">Selecciona un destinatario</option>${opts}</select></label><label>Asunto<input name="subject" required maxlength="100"></label><label>Mensaje<textarea name="body" required maxlength="4000"></textarea></label><button class="button primary">Enviar mensaje</button></form><p id="message-result" class="message"></p><h3>Bandeja de entrada y enviados</h3>${list||'<p class="empty">No hay mensajes todavía.</p>'}</div>`;
  }
  async function managementPage(){
    if(!isStaff()) return "";
    const {data:members}=await db().from("profiles").select("id,username,display_name,role,rank_name,points,training_completed,available,rank_frozen").neq("role","maintenance").order("display_name");
    const rows=(members||[]).map(p=>`<tr><td>${esc(p.display_name)}</td><td>${esc(p.role)}</td><td>${esc(p.rank_name||"—")}</td><td>${p.points||0}</td><td>${STAFF_ROLES.includes(p.role)?(p.rank_frozen?'<span class="pill">Congelado</span>':'<span class="pill">Automático</span>'):'—'}</td><td>${p.training_completed?"Formado":"Pendiente"}</td><td><div class="row-actions">${isDirector()&&p.id!==currentUser.id?`<button class="button secondary" data-points="${p.id}" data-name="${esc(p.display_name)}">Modificar puntos</button>${!STAFF_ROLES.includes(p.role)?`<button class="button secondary" data-rank="${p.id}" data-name="${esc(p.display_name)}">Modificar rango</button>`:""}`:""}${isDirector()&&STAFF_ROLES.includes(p.role)?`<button class="button secondary" data-freeze="${p.id}" data-state="${p.rank_frozen}">${p.rank_frozen?"Descongelar":"Congelar rango"}</button>`:""}${canDeleteProfiles()&&p.id!==currentUser.id&&String(p.username||"").toLowerCase()!=="elpana46_t"?`<button class="button danger" data-delete-profile="${p.id}" data-name="${esc(p.display_name)}">Eliminar perfil</button>`:""}</div></td></tr>`).join("");
    const codePanel=isDirector()?`<section class="content-card"><h2>Códigos de acceso</h2><p class="muted small">Cambia cada código por separado. El anterior deja de funcionar inmediatamente; las cuentas ya creadas conservan su rol.</p>
      ${[["officer","Oficial"],["unit_director","Director de unidad"],["subdirector","Subdirector"]].map(([role,label])=>`<form class="stack signup-code-form" data-code-role="${role}" style="margin:14px 0;padding:12px;border:1px solid #cdb991"><strong>${label}</strong><label>Nuevo código<input name="new_code" type="password" minlength="4" maxlength="128" required autocomplete="new-password"></label><label>Repetir código<input name="confirm_code" type="password" minlength="4" maxlength="128" required autocomplete="new-password"></label><button class="button primary" type="submit">Actualizar código</button><p class="message" aria-live="polite"></p></form>`).join("")}
      <p class="muted small">Los códigos se guardan como hashes en Supabase y no se muestran en pantalla.</p></section>`:"";
    return `${codePanel}<div class="content-card"><h2>Gestión de miembros</h2><p class="muted small">Las operaciones quedan registradas en el historial administrativo.</p><div class="table-wrap"><table><thead><tr><th>Miembro</th><th>Rol</th><th>Rango</th><th>Puntos</th><th>Estado del rango</th><th>Formación</th><th>Acciones</th></tr></thead><tbody>${rows}</tbody></table></div><p class="muted small">La asignación de Director, Subdirector y Oficial se controla desde Supabase.</p></div>`;
  }
  async function wirePage(page){
    if(page==="home"){
      const fileInput=$("#photo-file"), preview=content.querySelector(".avatar-editor .officer-avatar"), error=$("#photo-error"), status=$("#photo-status");
      fileInput?.addEventListener("change",()=>{
        const file=fileInput.files?.[0];
        if(!file) return;
        if(!["image/png","image/jpeg","image/webp","image/gif"].includes(file.type)){error.textContent="Formato no válido. Selecciona PNG, JPG, WEBP o GIF.";fileInput.value="";return;}
        if(file.size>5*1024*1024){error.textContent="La imagen supera el límite de 5 MB.";fileInput.value="";return;}
        error.textContent="";
        const objectUrl=URL.createObjectURL(file);
        if(preview){
          preview.querySelector("img")?.remove();
          let fallback=preview.querySelector(".avatar-fallback");
          if(!fallback){fallback=document.createElement("span");fallback.className="avatar-fallback";fallback.textContent=initials(profile.display_name);preview.appendChild(fallback);}
          fallback.hidden=true;
          const img=document.createElement("img");img.src=objectUrl;img.alt="Vista previa de la imagen";
          img.onerror=()=>{img.remove();fallback.hidden=false;error.textContent="No se pudo mostrar la imagen seleccionada.";};
          preview.insertBefore(img,fallback);
        }
      });
      $("#photo-save")?.addEventListener("click",async()=>{
        const file=fileInput?.files?.[0];
        if(!file){error.textContent="Primero selecciona una imagen de tu dispositivo.";return;}
        if(!["image/png","image/jpeg","image/webp","image/gif"].includes(file.type)||file.size>5*1024*1024){error.textContent="El archivo no cumple los formatos o el límite de 5 MB.";return;}
        const button=$("#photo-save");button.disabled=true;status.textContent="Subiendo imagen…";
        try{
          const ext=({"image/png":"png","image/jpeg":"jpg","image/webp":"webp","image/gif":"gif"})[file.type];
          const path=`${currentUser.id}/avatar.${ext}`;
          const {error:uploadError}=await db().storage.from(AVATAR_BUCKET).upload(path,file,{upsert:true,contentType:file.type,cacheControl:"3600"});
          if(uploadError) throw uploadError;
          const previousPath=profile.photo_url;
          const {error:dbError}=await db().rpc("set_my_photo_path",{p_photo_path:path});
          if(dbError){await db().storage.from(AVATAR_BUCKET).remove([path]);throw dbError;}
          if(previousPath&&previousPath!==path&&!/^https:\/\//i.test(previousPath)){
            const {error:oldError}=await db().storage.from(AVATAR_BUCKET).remove([previousPath]);
            if(oldError) console.warn("No se pudo borrar el avatar anterior:",oldError.message);
          }
          profile.photo_url=path;status.textContent="Imagen subida y guardada correctamente.";
          const img=preview?.querySelector("img");if(img){img.src=avatarPublicUrl(path);}
        }catch(e){status.textContent="No se pudo guardar la imagen: "+e.message;}
        finally{button.disabled=false;}
      });
      $("#photo-remove")?.addEventListener("click",async()=>{
        const button=$("#photo-remove");button.disabled=true;status.textContent="Eliminando imagen…";
        try{
          const oldPath=profile.photo_url;
          const {error:dbError}=await db().rpc("set_my_photo_path",{p_photo_path:null});
          if(dbError) throw dbError;
          if(oldPath&&!/^https:\/\//i.test(oldPath)){
            const {error:storageError}=await db().storage.from(AVATAR_BUCKET).remove([oldPath]);
            if(storageError) console.warn("No se pudo borrar el archivo anterior:",storageError.message);
          }
          profile.photo_url=null;if(fileInput)fileInput.value="";error.textContent="";status.textContent="Imagen eliminada. Se mostrarán tus iniciales.";
          if(preview){preview.querySelector("img")?.remove();let fallback=preview.querySelector(".avatar-fallback");if(!fallback){fallback=document.createElement("span");fallback.className="avatar-fallback";fallback.textContent=initials(profile.display_name);preview.appendChild(fallback);}fallback.hidden=false;}
        }catch(e){status.textContent="No se pudo eliminar la imagen: "+e.message;}
        finally{button.disabled=false;}
      });
    }
    if(page==="home" && isOfficer()){
      const button=$("#availability-button");
      button?.addEventListener("click",async()=>{
        const next=!profile.available;
        const status=$("#availability-status");
        button.disabled=true;
        const {error}=await db().rpc("set_my_availability",{p_available:next});
        button.disabled=false;
        if(error){status.textContent="No se pudo cambiar la disponibilidad: "+error.message;return;}
        profile.available=next;
        status.innerHTML=`Estado actual: <strong>${next?"Disponible":"No disponible"}</strong>`;
        button.textContent=next?"Desactivar disponibilidad":"Activar disponibilidad";
        button.classList.toggle("danger",next);
        button.classList.toggle("primary",!next);
      });
    }
    if(page==="request"){
      startAvailabilityPolling();
      $("#training-form")?.addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await db().from("training_requests").insert({recruit_id:currentUser.id,identity:f.get("identity"),roblox_username:f.get("roblox_username")});$("#request-result").textContent=error?error.message:"Solicitud enviada. Espere pacientemente por favor, los oficiales están siendo notificados.";if(!error)e.target.reset();});
    }
    if(page==="requests"){
      content.querySelectorAll("[data-accept]").forEach(b=>b.onclick=async()=>{const {data,error}=await db().rpc("accept_training_request",{p_request_id:b.dataset.accept});if(error)alert(error.message);else alert("Solicitud asignada.");renderPage(page)});
      content.querySelectorAll("[data-finish]").forEach(b=>b.onclick=async()=>{const {error}=await db().rpc("complete_training_request",{p_request_id:b.dataset.finish});if(error)alert(error.message);else{await loadProfile();buildNav();renderPage("requests")}});
    }
    if(page==="messages"){
      $("#message-form")?.addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await db().from("private_messages").insert({sender_id:currentUser.id,recipient_id:f.get("recipient_id"),subject:f.get("subject"),body:f.get("body")});$("#message-result").textContent=error?error.message:"Mensaje enviado.";if(!error)renderPage(page)});
      content.querySelectorAll("[data-read]").forEach(b=>b.onclick=async()=>{await db().from("private_messages").update({read_at:new Date().toISOString()}).eq("id",b.dataset.read);renderPage(page)});
    }
    if(page==="management"){
      content.querySelectorAll("[data-delete-profile]").forEach(b=>b.onclick=async()=>{
        const name=b.dataset.name||"este miembro";
        if(!confirm(`Vas a eliminar la cuenta y el perfil de ${name}. Sus registros históricos se guardarán en el archivo administrativo. Esta acción no se puede deshacer desde el portal. ¿Continuar?`))return;
        b.disabled=true;b.textContent="Eliminando…";
        const {data,error}=await db().functions.invoke("delete-profile",{body:{targetUserId:b.dataset.deleteProfile}});
        if(error||data?.error){alert(error?.message||data?.error||"No se pudo eliminar el perfil.");b.disabled=false;b.textContent="Eliminar perfil";return;}
        alert(`El perfil de ${data?.data?.display_name||name} se ha eliminado. El historial se ha archivado.`);
        await renderPage("management");
      });
      content.querySelectorAll("[data-points]").forEach(b=>b.onclick=async()=>{const amount=Number(prompt(`Nuevo total de puntos para ${b.dataset.name}:`));if(!Number.isInteger(amount)||amount<0)return alert("Introduce un total entero no negativo.");const reason=prompt("Motivo del cambio:");if(!reason)return;const {error}=await db().rpc("admin_set_member_points",{p_member_id:b.dataset.points,p_new_points:amount,p_reason:reason});if(error)alert(error.message);else renderPage(page)});
      content.querySelectorAll("[data-officerpoints]").forEach(b=>b.onclick=async()=>{const amount=Number(prompt(`Variación de puntos para ${b.dataset.name}:`));if(!Number.isFinite(amount)||amount===0)return;const reason=prompt("Motivo de la modificación:");if(!reason)return;const note=prompt("Anotación privada para oficiales (opcional):")||null;const {error}=await db().rpc("adjust_officer_points",{p_member_id:b.dataset.officerpoints,p_delta:amount,p_reason:reason,p_note:note});if(error)alert(error.message);else renderPage(page)});
      content.querySelectorAll("[data-rank]").forEach(b=>b.onclick=async()=>{const rank=prompt(`Nuevo rango para ${b.dataset.name}:`);if(!rank||!rank.trim())return;const {error}=await db().rpc("admin_set_member_rank",{p_member_id:b.dataset.rank,p_rank_name:rank.trim()});if(error)alert(error.message);else renderPage(page)});
      content.querySelectorAll("[data-freeze]").forEach(b=>b.onclick=async()=>{const {error}=await db().rpc("set_officer_rank_frozen",{p_member_id:b.dataset.freeze,p_frozen:b.dataset.state!=="true"});if(error)alert(error.message);else renderPage(page)});
      content.querySelectorAll(".signup-code-form").forEach(form=>form.addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(form),a=String(f.get("new_code")||""),b=String(f.get("confirm_code")||""),result=form.querySelector(".message");if(a.length<4){result.textContent="El código debe tener al menos 4 caracteres.";return;}if(a!==b){result.textContent="Los códigos no coinciden.";return;}const {error}=await db().rpc("set_signup_code",{p_role:form.dataset.codeRole,p_new_code:a});result.textContent=error?error.message:"Código actualizado correctamente.";if(!error)form.reset();}));
    }
  }
  async function loadProfile(){const {data,error}=await db().from("profiles").select("*").eq("id",currentUser.id).single();if(error)throw error;profile=data;}
  async function isEffectivelyAvailable(){
    const {data,error}=await db().rpc("my_availability_effective");
    return !error&&data===true;
  }
  function subscribeProfileChanges(){
    if(window.__pvProfileChannel)return;
    window.__pvProfileChannel=db().channel("portal-profile-rank-updates")
      .on("postgres_changes",{event:"UPDATE",schema:"public",table:"profiles"},async(payload)=>{
        const changedId=payload.new?.id;
        if(changedId===currentUser?.id){
          try{await loadProfile();buildNav();if(activePage)renderPage(activePage);}catch(_){/* Mantener vista actual si falla una actualización puntual. */}
        }else if(activePage==="management"){
          renderPage("management");
        }
      }).subscribe();
  }
  function subscribeRequests(){
    if(requestChannel)return;
    requestChannel=db().channel("officer-training-alerts").on("postgres_changes",{event:"INSERT",schema:"public",table:"training_requests"},async(payload)=>{
      if(!isOfficer()||!(await isEffectivelyAvailable()))return;
      const audio=$("#alarm-audio");
      if(audio){try{audio.currentTime=0;await audio.play();}catch(_){/* El navegador puede bloquear audio hasta una interacción del usuario. */}}
      if("Notification" in window&&Notification.permission==="granted"){
        try{new Notification("Portal Vanguardia",{body:"Nueva solicitud de Formación Básica.",tag:"training-request-"+(payload.new?.id||Date.now())});}catch(_){}
      }
      alert("¡Nueva solicitud de Formación Básica! Un aspirante ha enviado una solicitud.");
      if(activePage==="requests")renderPage("requests");
    }).subscribe();
  }
  async function showAcceptanceNotice(requestId){
    if(!requestId||!currentUser||isOfficer())return;
    const {data,error}=await db().rpc("get_my_training_acceptance",{p_request_id:requestId});
    if(error){console.error("No se pudo cargar el detalle de la admisión:",error.message);return;}
    const details=Array.isArray(data)?data[0]:data;
    if(!details)return;
    const officerName=details.officer_name||"Oficial de La Vanguardia";
    const officerPhoto=details.officer_photo_url||null;
    const message="diríjase al canal de voz de enlistamiento en el discord de la vanguardia";
    let overlay=document.getElementById("pv-acceptance-overlay");
    if(!overlay){
      overlay=document.createElement("div");overlay.id="pv-acceptance-overlay";overlay.className="pv-acceptance-backdrop";overlay.setAttribute("role","dialog");overlay.setAttribute("aria-modal","true");overlay.setAttribute("aria-labelledby","pv-acceptance-title");
      document.body.appendChild(overlay);
    }
    overlay.innerHTML=`<section class="pv-acceptance-card"><button type="button" class="pv-acceptance-close" aria-label="Cerrar aviso">×</button><p class="pv-acceptance-eyebrow">FORMACIÓN BÁSICA</p><h2 id="pv-acceptance-title">¡HAS SIDO ADMITIDO!</h2><div class="pv-acceptance-officer">${avatarMarkup(officerPhoto,officerName,"pv-acceptance-avatar")}<div><span>Te ha admitido</span><strong>${esc(officerName)}</strong></div></div><p class="pv-acceptance-message">${esc(message)}</p><p class="pv-acceptance-foot">Lee las instrucciones y acude al canal indicado.</p></section>`;
    overlay.classList.add("visible");
    overlay.querySelector(".pv-acceptance-close")?.addEventListener("click",()=>overlay.classList.remove("visible"));
    if("Notification" in window&&Notification.permission==="granted"){
      try{new Notification("¡Has sido admitido en Formación Básica!",{body:`${officerName}: ${message}`,tag:"training-accepted-"+requestId});}catch(_){}
    }
  }
  async function showLatestRecruitAcceptance(){
    if(!currentUser||isOfficer()||profile?.training_completed)return;
    const {data,error}=await db().from("training_requests").select("id,accepted_at,assigned_officer_id").eq("recruit_id",currentUser.id).not("accepted_at","is",null).not("assigned_officer_id","is",null).order("accepted_at",{ascending:false}).limit(1);
    if(error){console.warn("No se pudo comprobar una admisión anterior:",error.message);return;}
    if(data?.[0])await showAcceptanceNotice(data[0].id);
  }
  function subscribeRecruitAcceptance(){
    if(!currentUser||isOfficer()||window.__pvRecruitAcceptanceChannel)return;
    window.__pvRecruitAcceptanceChannel=db().channel("recruit-acceptance-"+currentUser.id)
      .on("postgres_changes",{event:"UPDATE",schema:"public",table:"training_requests",filter:"recruit_id=eq."+currentUser.id},async(payload)=>{
        if(payload.new?.status!=="accepted"||payload.old?.status==="accepted")return;
        await showAcceptanceNotice(payload.new.id);
        if(activePage==="request")await renderPage("request");
      }).subscribe();
  }
  async function startPresence(){
    if(!isOfficer())return;
    if(profile?.available)await db().rpc("heartbeat_presence");
    if(presenceTimer)clearInterval(presenceTimer);
    presenceTimer=setInterval(async()=>{
      if(!currentUser||!profile?.available||!isOfficer())return;
      const {error}=await db().rpc("heartbeat_presence");
      if(error){profile.available=false;const status=$("#availability-status");if(status)status.innerHTML="Estado actual: <strong>No disponible</strong>";const button=$("#availability-button");if(button){button.textContent="Activar disponibilidad";button.classList.remove("danger");button.classList.add("primary");}}
    },20000);
    const leave=()=>{
      try{
        const token=localStorage.getItem("sb-"+new URL(cfg.SUPABASE_URL).hostname.split(".")[0]+"-auth-token");
        let access=null;try{access=JSON.parse(token||"{}").access_token}catch(_){}
        if(access)fetch(cfg.SUPABASE_URL+"/rest/v1/rpc/set_my_availability",{method:"POST",keepalive:true,headers:{"Content-Type":"application/json","apikey":cfg.SUPABASE_ANON_KEY,"Authorization":"Bearer "+access},body:JSON.stringify({p_available:false})});
      }catch(_){}
    };
    window.addEventListener("pagehide",leave,{once:true});
  }
  async function stopPresence(){if(presenceTimer){clearInterval(presenceTimer);presenceTimer=null;}if(currentUser&&isOfficer())await db().rpc("set_my_availability",{p_available:false});if(profile)profile.available=false;}
  function setupTabs(){
    const forms={"login":"#login-form","register":"#register-form","officers":"#officers-access"};
    document.querySelectorAll("[data-tab]").forEach(b=>b.onclick=()=>{
      document.querySelectorAll("[data-tab]").forEach(x=>x.classList.toggle("active",x===b));
      Object.entries(forms).forEach(([key,selector])=>$(selector).classList.toggle("hidden",b.dataset.tab!==key));
      say("");
    });
    $("#solo-ranking-btn")?.addEventListener("click",showPublicRanking);
    $("#back-to-login")?.addEventListener("click",showAuth);
    document.querySelectorAll("[data-public-ranking]").forEach(b=>b.addEventListener("click",()=>loadPublicRanking(b.dataset.publicRanking)));
    const officerForms={"login":"#officer-login-form","register":"#officer-register-form"};
    document.querySelectorAll("[data-officer-tab]").forEach(b=>b.onclick=()=>{
      document.querySelectorAll("[data-officer-tab]").forEach(x=>x.classList.toggle("active",x===b));
      Object.entries(officerForms).forEach(([key,selector])=>$(selector).classList.toggle("hidden",b.dataset.officerTab!==key));
      say("");
    });
  }
  async function start(){
    setupTabs();
    if(!cfg.SUPABASE_URL||!cfg.SUPABASE_ANON_KEY||cfg.SUPABASE_URL.includes("TU-PROYECTO")){$("#setup-warning").classList.remove("hidden");$("#setup-warning").textContent="Configuración pendiente: copia config.example.js como config.js e introduce la URL y la clave publishable de Supabase.";$("#login-form").querySelector("button").disabled=true;return;}
    supabase=window.supabase.createClient(cfg.SUPABASE_URL,cfg.SUPABASE_ANON_KEY);
    // Supabase Auth sigue necesitando un identificador tipo email internamente.
    // Se genera uno sintético y determinista a partir del nombre de usuario;
    // nunca se pide ni se almacena el correo personal del miembro.
    const authEmailForUsername = (value) => {
      const username=String(value||"").trim().toLowerCase();
      if(!/^[a-z0-9._-]{3,30}$/.test(username)) throw new Error("El nombre de usuario debe tener entre 3 y 30 caracteres y solo puede contener letras sin tilde, números, punto, guion o guion bajo.");
      return `${username}@usuarios.portal-vanguardia.invalid`;
    };
    const signInAccount=async e=>{
      e.preventDefault();const f=new FormData(e.target);
      let email;try{email=authEmailForUsername(f.get("username"));}catch(err){return say(err.message,true);}
      const {data,error}=await db().auth.signInWithPassword({email,password:f.get("password")});
      if(error)return say("No se pudo iniciar sesión. Comprueba el nombre de usuario y la contraseña.",true);
      currentUser=data.user;await enter();
    };
    $("#login-form").onsubmit=signInAccount;
    $("#officer-login-form").onsubmit=signInAccount;
    const registerAccount = async (e, requestedRole) => {
      e.preventDefault();const f=new FormData(e.target);let signupToken=null,email;
      try{email=authEmailForUsername(f.get("username"));}catch(err){return say(err.message,true);}
      if(requestedRole==="officer"){
        const {data:token,error:tokenError}=await db().rpc("create_signup_token",{p_code:String(f.get("officer_code")||"")});
        if(tokenError||!token)return say(tokenError?.message||"Código de acceso incorrecto.",true);
        signupToken=token;
      }
      const metadata={display_name:f.get("display_name"),username:String(f.get("username")).trim().toLowerCase()};
      if(signupToken)metadata.officer_signup_token=signupToken;
      const {data,error}=await db().auth.signUp({email,password:f.get("password"),options:{data:metadata}});
      if(error)return say(error.message,true);
      if(!data.session){return say("La cuenta se creó, pero Supabase no ha iniciado sesión. Comprueba que has desactivado la confirmación de correo en Authentication → Sign In / Providers → Email.",true);}
      say("Cuenta creada correctamente. Ya puedes acceder al portal.");
      currentUser=data.user;await enter();e.target.reset();
    };
    $("#register-form").onsubmit=e=>registerAccount(e,"ranker");
    $("#officer-register-form").onsubmit=e=>registerAccount(e,"officer");
    $("#logout-btn").onclick=async()=>{await stopPresence();await db().auth.signOut();currentUser=null;profile=null;showAuth()};
    db().auth.onAuthStateChange(async(_event,session)=>{if(session&&!currentUser){currentUser=session.user;enter().catch(e=>say(e.message,true));}else if(!session){currentUser=null;profile=null;showAuth();}});
    const {data}=await db().auth.getSession();if(data.session){currentUser=data.session.user;await enter();}else showAuth();
  }
  async function enter(){try{await loadProfile();await showApp();}catch(e){say("No se pudo cargar tu perfil: "+e.message,true);}}
  document.addEventListener("pointerdown",()=>{
    soundReady=true;
    const audio=$("#alarm-audio");
    if(audio){const previous=audio.muted;audio.muted=true;audio.play().then(()=>{audio.pause();audio.currentTime=0;audio.muted=previous;}).catch(()=>{audio.muted=previous;});}
    if("Notification" in window&&Notification.permission==="default"){Notification.requestPermission().catch(()=>{});}
  },{once:true});
  start().catch(e=>say(e.message,true));
})();
