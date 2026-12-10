/* Portal Vanguardia - cliente inicial. La autorización real se aplica en Supabase (RLS + funciones SQL). */
(() => {
  const cfg = window.PORTAL_CONFIG || {};
  const $ = (s) => document.querySelector(s);
  const authView = $("#auth-view"), appView = $("#app-view"), publicRankingView = $("#public-ranking-view"), content = $("#content-area");
  let supabase = null, currentUser = null, profile = null, activePage = "home", publicRankingKind = "soldier", soundReady = false;
  const rankLabels = {seguridad:["Cadete","Agente","Agente Superior","Subinspector","Inspector Adjunto","Inspector","Inspector Jefe","Sargento","Sargento Mayor"]};
  const nav = [
    ["home","Inicio","house"],["soldier-ranking","Rango general","trophy"],["officer-ranking","Oficiales de La Vanguardia","shield"],["own-rank","Rango propio","medal"],["request","Solicitar Formación Básica","graduation-cap"],["requests","Solicitudes","inbox"],["messages","Reportes privados","mail"],["management","Administración","settings"]
  ];
  const esc = (v="") => String(v).replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
  const isDirector = () => ["director","subdirector"].includes(profile?.role);
  const isOfficer = () => ["officer","director","subdirector"].includes(profile?.role);
  const say = (m, bad=false) => { const el=$("#auth-message"); if(el){el.textContent=m;el.style.color=bad?"#9c4434":"#466448";} };
  const db = () => supabase;
  function showAuth(){authView.classList.remove("hidden");appView.classList.add("hidden");publicRankingView.classList.add("hidden");$("#logout-btn").classList.add("hidden");}
  async function showApp(){
    authView.classList.add("hidden");publicRankingView.classList.add("hidden");appView.classList.remove("hidden");$("#logout-btn").classList.remove("hidden");
    $("#user-label").textContent=profile?.display_name||currentUser.email;
    $("#welcome-title").textContent=`Bienvenido, ${profile?.display_name||"miembro"}`;
    $("#welcome-subtitle").textContent="La Vanguardia · Dirección de Seguridad";
    $("#rank-chip").textContent=profile?.rank_name||"Rango pendiente";
    buildNav(); await renderPage(activePage);
    if(isOfficer()) subscribeRequests();
  }
  function allowedPages(){
    if(!profile) return [];
    if(isOfficer()) return ["home","soldier-ranking","officer-ranking","requests","messages","management"];
    if(!profile.training_completed) return ["officer-ranking","request"];
    return ["home","own-rank","soldier-ranking","officer-ranking","messages"];
  }
  function buildNav(){
    const pages=allowedPages(); $("#main-nav").innerHTML=nav.filter(n=>pages.includes(n[0])).map(n=>`<button class="nav-item ${activePage===n[0]?"active":""}" data-page="${n[0]}">${n[1]}</button>`).join("");
    $("#main-nav").querySelectorAll("[data-page]").forEach(b=>b.onclick=()=>{activePage=b.dataset.page;buildNav();renderPage(activePage)});
  }
  async function renderPage(page){
    if(!allowedPages().includes(page)){activePage=allowedPages()[0]||"home";return renderPage(activePage);}
    const views={
      home:homePage, "own-rank":ownRankPage, "soldier-ranking":()=>rankingPage("soldier"), "officer-ranking":()=>rankingPage("officer"),
      request:requestPage,requests:requestsPage,messages:messagesPage,management:managementPage
    };
    content.innerHTML='<div class="content-card"><p class="muted">Cargando…</p></div>';
    try{content.innerHTML=await views[page]();wirePage(page);}catch(e){content.innerHTML=`<div class="content-card"><h2>No se pudo cargar esta sección</h2><p>${esc(e.message)}</p></div>`;}
  }
  async function homePage(){
    const {data:msgs}=await db().from("private_messages").select("id").eq("recipient_id",currentUser.id).eq("read_at",null);
    return `<div class="content-card"><p class="eyebrow">PORTAL VANGUARDIA</p><h2>Panel de miembro</h2><div class="grid-two"><div class="stat">Tu rango<strong>${esc(profile.rank_name||"Pendiente")}</strong></div><div class="stat">Puntos<strong>${profile.points||0}</strong></div></div><p class="muted small">Tienes ${msgs?.length||0} reporte(s) privado(s) sin leer.</p></div>`;
  }
  async function ownRankPage(){return `<div class="content-card"><h2>Rango propio</h2><div class="grid-two"><div class="stat">Rango actual<strong>${esc(profile.rank_name||"Pendiente")}</strong></div><div class="stat">Puntos acumulados<strong>${profile.points||0}</strong></div></div><p class="muted">Tu rango se actualiza automáticamente al cambiar tus puntos.</p></div>`;}
  async function rankingPage(kind){
    const roleFilter=kind==="officer"?["officer","director","subdirector"]:["ranker","soldier"];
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
    try{target.innerHTML=await rankingPage(kind);}catch(e){target.innerHTML=`<p class="message">No se pudo cargar el ranking: ${esc(e.message)}. Comprueba que se haya ejecutado la migración de ranking público en Supabase.</p>`;}
  }
  async function requestPage(){
    const {data:officers}=await db().from("profiles").select("id,display_name,photo_url").in("role",["officer","director","subdirector"]).eq("available",true);
    return `<div class="content-card"><h2>Solicitar Formación Básica</h2><p>Envía una solicitud. Los oficiales disponibles serán notificados.</p><form id="training-form" class="stack"><label>Nombre o identificación<input name="identity" required maxlength="80"></label><label>Usuario de Roblox<input name="roblox_username" required maxlength="60"></label><button class="button primary">Enviar solicitud</button></form><p id="request-result" class="message"></p><h3>Oficiales disponibles</h3><div class="table-wrap"><table><thead><tr><th>Oficial</th><th>Estado</th></tr></thead><tbody>${(officers||[]).map(o=>`<tr><td>${esc(o.display_name)}</td><td><span class="pill">Disponible</span></td></tr>`).join("")||'<tr><td colspan="2">No hay oficiales disponibles en este momento.</td></tr>'}</tbody></table></div></div>`;
  }
  async function requestsPage(){
    const {data,error}=await db().from("training_requests").select("id,identity,roblox_username,status,created_at,assigned_officer_id").order("created_at",{ascending:false});
    if(error) throw error;
    const rows=(data||[]).map(r=>`<tr><td>${esc(r.identity)}</td><td>${esc(r.roblox_username)}</td><td>${esc(r.status)}</td><td>${new Date(r.created_at).toLocaleString("es-ES")}</td><td><div class="row-actions">${r.status==="pending"?`<button class="button primary" data-accept="${r.id}">Aceptar</button>`:""}${r.status==="accepted"&&r.assigned_officer_id===currentUser.id?`<button class="button primary" data-finish="${r.id}">Marcar finalizado</button>`:""}</div></td></tr>`).join("");
    return `<div class="content-card"><h2>Solicitudes de formación</h2><p class="muted small">Al aceptar, la solicitud queda asignada a ti. Al finalizar, se conceden cinco puntos una sola vez.</p><div class="table-wrap"><table><thead><tr><th>Identidad</th><th>Roblox</th><th>Estado</th><th>Fecha</th><th>Acción</th></tr></thead><tbody>${rows||'<tr><td colspan="5">No hay solicitudes.</td></tr>'}</tbody></table></div></div>`;
  }
  async function messagesPage(){
    const {data,error}=await db().from("private_messages").select("id,sender_id,recipient_id,subject,body,created_at,read_at").or(`sender_id.eq.${currentUser.id},recipient_id.eq.${currentUser.id}`).order("created_at",{ascending:false});
    if(error) throw error;
    const people=await db().from("profiles").select("id,display_name").in("role",["officer","director","subdirector"]);
    const opts=(people.data||[]).map(p=>`<option value="${p.id}">${esc(p.display_name)}</option>`).join("");
    const list=(data||[]).map(m=>`<article class="message-item ${!m.read_at&&m.recipient_id===currentUser.id?"unread":""}"><strong>${esc(m.subject)}</strong><p>${esc(m.body)}</p><small>${m.sender_id===currentUser.id?"Enviado":"Recibido"} · ${new Date(m.created_at).toLocaleString("es-ES")}</small>${!m.read_at&&m.recipient_id===currentUser.id?` <button class="button secondary" data-read="${m.id}">Marcar leído</button>`:""}</article>`).join("");
    return `<div class="content-card"><h2>Reportes privados</h2><form id="message-form" class="stack"><label>Enviar a un oficial<select name="recipient_id" required><option value="">Selecciona un destinatario</option>${opts}</select></label><label>Asunto<input name="subject" required maxlength="100"></label><label>Mensaje<textarea name="body" required maxlength="4000"></textarea></label><button class="button primary">Enviar mensaje</button></form><p id="message-result" class="message"></p><h3>Bandeja de entrada y enviados</h3>${list||'<p class="empty">No hay mensajes todavía.</p>'}</div>`;
  }
  async function managementPage(){
    if(!isOfficer()) return "";
    const {data:members}=await db().from("profiles").select("id,display_name,role,rank_name,points,training_completed,available,rank_frozen").order("display_name");
    const rows=(members||[]).map(p=>`<tr><td>${esc(p.display_name)}</td><td>${esc(p.role)}</td><td>${esc(p.rank_name||"—")}</td><td>${p.points||0}</td><td>${p.training_completed?"Formado":"Pendiente"}</td><td><div class="row-actions">${p.role==="ranker"||p.role==="soldier"?`<button class="button secondary" data-points="${p.id}" data-name="${esc(p.display_name)}">Cambiar puntos</button>`:""}${isDirector()&&["officer","director","subdirector"].includes(p.role)?`<button class="button secondary" data-freeze="${p.id}" data-state="${p.rank_frozen}">${p.rank_frozen?"Descongelar":"Congelar rango"}</button><button class="button secondary" data-officerpoints="${p.id}" data-name="${esc(p.display_name)}">Puntos / anotación</button>`:""}</div></td></tr>`).join("");
    const codePanel=isDirector()?`<section class="content-card"><h2>Código común de oficiales</h2><p id="officer-code-status" class="muted small">Consultando configuración…</p><form id="officer-code-form" class="stack"><label>Establecer o cambiar código<input name="new_code" type="password" minlength="12" maxlength="128" required autocomplete="new-password" placeholder="Mínimo 12 caracteres"></label><label>Repetir código<input name="confirm_code" type="password" minlength="12" maxlength="128" required autocomplete="new-password"></label><button class="button primary" type="submit">Guardar nuevo código</button><p class="muted small">El código anterior dejará de ser válido inmediatamente. Las cuentas de oficiales ya existentes conservarán sus permisos. El código nunca se muestra en pantalla.</p><p id="officer-code-result" class="message"></p></form></section>`:"";
    return `${codePanel}<div class="content-card"><h2>Gestión de miembros</h2><p class="muted small">Las operaciones quedan registradas en el historial administrativo.</p><div class="table-wrap"><table><thead><tr><th>Miembro</th><th>Rol</th><th>Rango</th><th>Puntos</th><th>Formación</th><th>Acciones</th></tr></thead><tbody>${rows}</tbody></table></div><p class="muted small">La asignación de Director, Subdirector y Oficial se controla desde Supabase.</p></div>`;
  }
  async function wirePage(page){
    if(page==="request") $("#training-form")?.addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await db().from("training_requests").insert({recruit_id:currentUser.id,identity:f.get("identity"),roblox_username:f.get("roblox_username")});$("#request-result").textContent=error?error.message:"Solicitud enviada. Espere pacientemente por favor, los oficiales están siendo notificados.";if(!error)e.target.reset();});
    if(page==="requests"){
      content.querySelectorAll("[data-accept]").forEach(b=>b.onclick=async()=>{const {data,error}=await db().rpc("accept_training_request",{p_request_id:b.dataset.accept});if(error)alert(error.message);else alert("Solicitud asignada.");renderPage(page)});
      content.querySelectorAll("[data-finish]").forEach(b=>b.onclick=async()=>{const {error}=await db().rpc("complete_training_request",{p_request_id:b.dataset.finish});if(error)alert(error.message);else{await loadProfile();buildNav();renderPage("requests")}});
    }
    if(page==="messages"){
      $("#message-form")?.addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target);const {error}=await db().from("private_messages").insert({sender_id:currentUser.id,recipient_id:f.get("recipient_id"),subject:f.get("subject"),body:f.get("body")});$("#message-result").textContent=error?error.message:"Mensaje enviado.";if(!error)renderPage(page)});
      content.querySelectorAll("[data-read]").forEach(b=>b.onclick=async()=>{await db().from("private_messages").update({read_at:new Date().toISOString()}).eq("id",b.dataset.read);renderPage(page)});
    }
    if(page==="management"){
      content.querySelectorAll("[data-points]").forEach(b=>b.onclick=async()=>{const amount=Number(prompt(`Variación de puntos para ${b.dataset.name} (ej. 5 o -2):`));if(!Number.isFinite(amount)||amount===0)return;const reason=prompt("Motivo de la modificación:");if(!reason)return;const {error}=await db().rpc("adjust_member_points",{p_member_id:b.dataset.points,p_delta:amount,p_reason:reason});if(error)alert(error.message);else renderPage(page)});
      content.querySelectorAll("[data-officerpoints]").forEach(b=>b.onclick=async()=>{const amount=Number(prompt(`Variación de puntos para ${b.dataset.name}:`));if(!Number.isFinite(amount)||amount===0)return;const reason=prompt("Motivo de la modificación:");if(!reason)return;const note=prompt("Anotación privada para oficiales (opcional):")||null;const {error}=await db().rpc("adjust_officer_points",{p_member_id:b.dataset.officerpoints,p_delta:amount,p_reason:reason,p_note:note});if(error)alert(error.message);else renderPage(page)});
      content.querySelectorAll("[data-freeze]").forEach(b=>b.onclick=async()=>{const {error}=await db().rpc("set_officer_rank_frozen",{p_member_id:b.dataset.freeze,p_frozen:b.dataset.state!=="true"});if(error)alert(error.message);else renderPage(page)});
      const codeStatus=$("#officer-code-status");
      if(codeStatus){const {data,error}=await db().rpc("officer_signup_code_is_configured");codeStatus.textContent=error?"No se pudo consultar el estado del código: "+error.message:(data?"Hay un código de oficiales configurado.":"Todavía no hay código. Configura uno para habilitar el registro de oficiales.");}
      $("#officer-code-form")?.addEventListener("submit",async e=>{e.preventDefault();const f=new FormData(e.target),a=String(f.get("new_code")||""),b=String(f.get("confirm_code")||"");const result=$("#officer-code-result");if(a.length<12){result.textContent="El código debe tener al menos 12 caracteres.";return;}if(a!==b){result.textContent="Los códigos no coinciden.";return;}const {error}=await db().rpc("set_officer_signup_code",{p_new_code:a});result.textContent=error?error.message:"Código actualizado. El anterior ya no es válido.";if(!error){e.target.reset();const st=$("#officer-code-status");if(st)st.textContent="Hay un código de oficiales configurado.";}});
    }
  }
  async function loadProfile(){const {data,error}=await db().from("profiles").select("*").eq("id",currentUser.id).single();if(error)throw error;profile=data;}
  let requestChannel=null;
  function subscribeRequests(){
    if(requestChannel)return;
    requestChannel=db().channel("officer-training-alerts").on("postgres_changes",{event:"INSERT",schema:"public",table:"training_requests"},payload=>{
      if(profile?.available){$("#alarm-audio").play().catch(()=>{});alert("¡Nueva solicitud de Formación Básica!");renderPage("requests");}
    }).subscribe();
  }
  function setupTabs(){
    const forms={"login":"#login-form","register":"#register-form","officers":"#officers-access"};
    document.querySelectorAll("[data-tab]").forEach(b=>b.onclick=()=>{
      document.querySelectorAll("[data-tab]").forEach(x=>x.classList.toggle("active",x===b));
      Object.entries(forms).forEach(([key,selector])=>$(selector).classList.toggle("hidden",b.dataset.tab!==key));
      say("");
    });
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
    $("#solo-ranking-btn").onclick=showPublicRanking;
    $("#back-to-login").onclick=showAuth;
    document.querySelectorAll("[data-public-ranking]").forEach(b=>b.onclick=()=>loadPublicRanking(b.dataset.publicRanking));
    const signInAccount=async e=>{
      e.preventDefault();const f=new FormData(e.target);let identifier=String(f.get("email")||"").trim();
      if(!identifier.includes("@")){
        const {data:resolved,error:resolveError}=await db().rpc("resolve_login_email",{p_username:identifier});
        if(resolveError||!resolved)return say("No se encontró una cuenta con ese nombre de usuario.",true);
        identifier=resolved;
      }
      const {data,error}=await db().auth.signInWithPassword({email:identifier,password:f.get("password")});
      if(error)return say("No se pudo iniciar sesión. Comprueba el usuario/correo y la contraseña.",true);currentUser=data.user;await enter();
    };
    $("#login-form").onsubmit=signInAccount;
    $("#officer-login-form").onsubmit=signInAccount;
    const registerAccount = async (e, requestedRole) => {
      e.preventDefault();const f=new FormData(e.target);let signupToken=null;
      if(requestedRole==="officer"){
        const {data:token,error:tokenError}=await db().rpc("create_officer_signup_token",{p_code:String(f.get("officer_code")||"")});
        if(tokenError||!token)return say(tokenError?.message||"Código de oficiales incorrecto.",true);
        signupToken=token;
      }
      const metadata={display_name:f.get("display_name"),username:f.get("username")};
      if(signupToken)metadata.officer_signup_token=signupToken;
      const {data,error}=await db().auth.signUp({email:f.get("email"),password:f.get("password"),options:{emailRedirectTo:window.location.origin,data:metadata}});
      if(error)return say(error.message,true);
      say(data.session?"Cuenta creada correctamente.":"Cuenta creada. Te hemos enviado un correo de verificación. Confirma tu dirección antes de iniciar sesión.");
      if(data.session){currentUser=data.user;await enter();}e.target.reset();
    };
    $("#register-form").onsubmit=e=>registerAccount(e,"ranker");
    $("#officer-register-form").onsubmit=e=>registerAccount(e,"officer");
    $("#logout-btn").onclick=async()=>{await db().auth.signOut();currentUser=null;profile=null;showAuth()};
    db().auth.onAuthStateChange(async(_event,session)=>{if(session&&!currentUser){currentUser=session.user;enter().catch(e=>say(e.message,true));}else if(!session){currentUser=null;profile=null;showAuth();}});
    const {data}=await db().auth.getSession();if(data.session){currentUser=data.session.user;await enter();}else showAuth();
  }
  async function enter(){try{await loadProfile();await showApp();}catch(e){say("No se pudo cargar tu perfil: "+e.message,true);}}
  document.addEventListener("pointerdown",()=>{soundReady=true;},{once:true});
  start().catch(e=>say(e.message,true));
})();
