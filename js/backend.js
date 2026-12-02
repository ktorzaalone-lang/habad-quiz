/* 770 Habad Quiz — accès au back-end Supabase (comptes, classement, contenu, statistiques).
   Tout est facultatif : si js/config.js est vide ou si le réseau ne répond pas,
   HQB.enabled reste false et le quiz fonctionne comme avant, en local. */
(function(){
  "use strict";
  const CFG = window.HQ_SUPABASE || {};
  const LIB = "https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/dist/umd/supabase.min.js";
  const HQB = {
    enabled: false, sb: null, user: null, profile: null,
    _authCbs: [], _answers: [], _flushT: null, _readyP: null
  };

  function loadLib(){
    if(window.supabase && window.supabase.createClient) return Promise.resolve();
    return new Promise((ok, ko)=>{
      const s = document.createElement("script"); s.src = LIB; s.onload = ok; s.onerror = ko; document.head.append(s);
    });
  }
  function withTimeout(p, ms){ return Promise.race([p, new Promise((_, ko)=>setTimeout(()=>ko(new Error("timeout")), ms))]); }

  HQB.ready = function(){
    if(HQB._readyP) return HQB._readyP;
    HQB._readyP = (async ()=>{
      if(!CFG.url || !CFG.anonKey) return false;
      try{
        await withTimeout(loadLib(), 6000);
        HQB.sb = window.supabase.createClient(CFG.url, CFG.anonKey, {
          auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: "pkce" },
          realtime: { params: { eventsPerSecond: 20 } }
        });
        HQB.enabled = true;
        const { data } = await withTimeout(HQB.sb.auth.getSession(), 6000);
        HQB.user = data && data.session ? data.session.user : null;
        if(HQB.user) await HQB.loadProfile();
        HQB.sb.auth.onAuthStateChange(async (ev, session)=>{
          const before = HQB.user && HQB.user.id;
          HQB.user = session ? session.user : null;
          if(HQB.user && HQB.user.id !== before) await HQB.loadProfile();
          if(!HQB.user) HQB.profile = null;
          if((HQB.user && HQB.user.id) !== before) HQB._authCbs.forEach(cb=>{ try{ cb(HQB.user, ev); }catch(e){} });
        });
        // nettoie l'adresse après le retour de Google / Apple
        if(/[?&#](code|access_token|error)=/.test(location.href)) history.replaceState(null, "", location.pathname);
        return true;
      }catch(e){ console.warn("[HQB] back-end indisponible", e); HQB.enabled = !!HQB.sb; return HQB.enabled; }
    })();
    return HQB._readyP;
  };
  HQB.onAuth = function(cb){ HQB._authCbs.push(cb); };

  /* ---------- connexion ---------- */
  HQB.signIn = function(provider){   // "google" ou "apple"
    return HQB.sb.auth.signInWithOAuth({ provider, options: { redirectTo: location.origin + location.pathname } });
  };
  HQB.signOut = async function(){ await HQB.flushAnswers(); await HQB.sb.auth.signOut(); HQB.user = null; HQB.profile = null; };

  /* ---------- profil ---------- */
  HQB.loadProfile = async function(){
    if(!HQB.user) return null;
    const { data, error } = await HQB.sb.from("profiles").select("*").eq("id", HQB.user.id).maybeSingle();
    if(error){ console.warn("[HQB] profil", error); return null; }
    HQB.profile = data; return data;
  };
  HQB.updateProfile = async function(patch){
    if(!HQB.user) return null;
    const { data, error } = await HQB.sb.from("profiles").update(patch).eq("id", HQB.user.id).select().maybeSingle();
    if(error) throw error;
    if(data) HQB.profile = data; return data;
  };

  /* ---------- parties, réponses, classement ---------- */
  HQB.saveGame = async function(g){
    if(!HQB.user) return;
    const row = { mode: String(g.mode||"Partie").slice(0,40), score: Math.max(0, Math.min(5000, g.score|0)), correct: g.correct|0, total: Math.min(100, g.total|0) };
    const { error } = await HQB.sb.from("games").insert(row);
    if(error) console.warn("[HQB] partie", error);
  };
  HQB.queueAnswer = function(text, ok){
    if(!HQB.user || !text) return;
    HQB._answers.push({ q: String(text).slice(0,400), ok: !!ok });
    clearTimeout(HQB._flushT);
    if(HQB._answers.length >= 40) HQB.flushAnswers(); else HQB._flushT = setTimeout(HQB.flushAnswers, 8000);
  };
  HQB.flushAnswers = async function(){
    clearTimeout(HQB._flushT);
    if(!HQB.user || !HQB._answers.length) return;
    const items = HQB._answers.splice(0, 60);
    const { error } = await HQB.sb.rpc("record_answers", { items });
    if(error) console.warn("[HQB] réponses", error);
  };
  HQB.leaderboard = async function(period){
    const { data, error } = await HQB.sb.rpc("get_leaderboard", { period: period || "all", max_rows: 50 });
    if(error) throw error; return data || [];
  };

  /* ---------- contenu du quiz ---------- */
  HQB.loadContent = async function(keys){
    const { data, error } = await withTimeout(HQB.sb.from("content").select("key,data,updated_at").in("key", keys), 6000);
    if(error) throw error;
    const out = {}; (data||[]).forEach(r=>{ out[r.key] = r.data; }); return out;
  };
  HQB.saveContent = async function(key, value){
    const { error } = await HQB.sb.from("content").upsert({ key, data: value }, { onConflict: "key" });
    if(error) throw error;
  };
  HQB.adminStats = async function(){
    const { data, error } = await HQB.sb.rpc("admin_stats");
    if(error) throw error; return data;
  };

  document.addEventListener("visibilitychange", ()=>{ if(document.visibilityState === "hidden") HQB.flushAnswers(); });
  window.HQB = HQB;
})();
