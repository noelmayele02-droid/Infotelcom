/* INFOTELCOM — script partagé des pages annexes (Supabase, thème, en-tête/pied, envoi de messages, stats) */
(function () {
  'use strict';
  var SUPABASE_URL = 'https://ncssencaoacjbpakshrd.supabase.co';
  var SUPABASE_KEY = 'sb_publishable_2shrKnCQcJO5a9D1C58AvQ_AklESXuY';
  var W3F_KEY = '1574d137-6488-4e03-b780-bb582f50d283';
  var WA = '242068498792'; /* WhatsApp INFOTELCOM */

  var IT = (window.IT = {});
  IT.WA = WA;
  IT.$ = function (q, r) { return (r || document).querySelector(q); };
  IT.$$ = function (q, r) { return Array.prototype.slice.call((r || document).querySelectorAll(q)); };
  IT.esc = function (t) { return String(t == null ? '' : t).replace(/[&<>"']/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]; }); };
  IT.waLink = function (text) { return 'https://wa.me/' + WA + '?text=' + encodeURIComponent(text || ''); };
  /* n'accepte que des liens http(s) pour les boutons « Voir / GitHub / ZIP » */
  IT.safeUrl = function (u) { try { var x = new URL(String(u || '').trim()); return /^https?:$/.test(x.protocol) ? x.href : ''; } catch (e) { return ''; } };

  /* ── Supabase ── */
  IT.sb = null;
  try { if (window.supabase && window.supabase.createClient) IT.sb = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY); } catch (e) { IT.sb = null; }
  IT.user = function () {
    if (!IT.sb) return Promise.resolve(null);
    return IT.sb.auth.getSession().then(function (r) { return (r && r.data && r.data.session && r.data.session.user) || null; }).catch(function () { return null; });
  };
  /* ── Langue (FR/EN) : anglais appliqué aux pages annexes ── */
  IT.lang = function () { try { return localStorage.getItem('it-lang') === 'en' ? 'en' : 'fr'; } catch (e) { return 'fr'; } };
  IT.applyLang = function () {
    if (IT.lang() !== 'en' || /(^|\/)(admin|index)/.test(location.pathname)) return;
    document.documentElement.setAttribute('lang', 'en');
    function load(src) { return new Promise(function (ok, ko) { var s = document.createElement('script'); s.src = src; s.onload = ok; s.onerror = ko; document.head.appendChild(s); }); }
    load('assets/i18n-pages-en.js').then(function () { return load('assets/i18n-en.js'); }).then(function () {
      var t = null, run = function () { if (window.IT_applyEN) window.IT_applyEN(); };
      run(); new MutationObserver(function () { clearTimeout(t); t = setTimeout(run, 150); }).observe(document.body, { childList: true, subtree: true });
    }).catch(function () {});
  };

  /* ── Données structurées (JSON-LD) ── */
  IT.ld = function (obj) { try { var s = document.createElement('script'); s.type = 'application/ld+json'; s.text = JSON.stringify(obj); document.head.appendChild(s); } catch (e) {} };

  /* ── Double authentification (TOTP) : demandée seulement si l'admin l'a activée ── */
  IT.mfaPending = function (c) {
    c = c || IT.sb; if (!c || !c.auth || !c.auth.mfa) return Promise.resolve(false);
    return c.auth.mfa.getAuthenticatorAssuranceLevel().then(function (r) { return !!(r.data && r.data.nextLevel === 'aal2' && r.data.currentLevel !== 'aal2'); }).catch(function () { return false; });
  };
  IT.mfaPrompt = function (c) {
    c = c || IT.sb;
    return new Promise(function (resolve) {
      var ov = document.createElement('div');
      ov.style.cssText = 'position:fixed;inset:0;z-index:9999;background:rgba(2,6,18,.85);display:flex;align-items:center;justify-content:center;padding:1rem';
      ov.innerHTML = '<form style="background:#0d1626;color:#e6edf7;border:1px solid rgba(0,200,255,.3);border-radius:18px;padding:1.6rem;max-width:360px;width:100%;font-family:system-ui"><h3 style="margin:0 0 .5rem">🔐 Code de sécurité</h3><p style="font-size:.88rem;color:#93a4bd;margin:0 0 1rem">Entrez le code à 6 chiffres de votre application d\'authentification.</p><input id="mfaC" inputmode="numeric" autocomplete="one-time-code" maxlength="6" style="width:100%;padding:.8rem;border-radius:10px;border:1px solid #334;background:#0a1220;color:#fff;font-size:1.3rem;letter-spacing:.4em;text-align:center"><div id="mfaE" style="color:#ef4444;font-size:.85rem;margin-top:.5rem;min-height:1.2em"></div><button style="margin-top:.8rem;width:100%;padding:.8rem;border:0;border-radius:10px;background:linear-gradient(135deg,#0a84ff,#00c8ff);color:#fff;font-weight:700;cursor:pointer">Valider</button><button type="button" id="mfaX" style="margin-top:.5rem;width:100%;padding:.6rem;border:0;background:none;color:#93a4bd;cursor:pointer">Annuler</button></form>';
      document.body.appendChild(ov);
      var inp = ov.querySelector('#mfaC'); inp.focus();
      ov.querySelector('#mfaX').onclick = function () { ov.remove(); resolve(false); };
      ov.querySelector('form').onsubmit = function (e) {
        e.preventDefault();
        var code = inp.value.replace(/\s/g, '');
        c.auth.mfa.listFactors().then(function (l) {
          var f = l.data && l.data.totp && l.data.totp.filter(function (x) { return x.status === 'verified'; })[0];
          if (!f) throw new Error('Aucun facteur');
          return c.auth.mfa.challenge({ factorId: f.id }).then(function (ch) { if (ch.error) throw ch.error; return c.auth.mfa.verify({ factorId: f.id, challengeId: ch.data.id, code: code }); });
        }).then(function (v) { if (v.error) throw v.error; ov.remove(); resolve(true); })
          .catch(function () { ov.querySelector('#mfaE').textContent = 'Code incorrect. Réessayez.'; inp.value = ''; inp.focus(); });
      };
    });
  };
  IT.role = function (user) {
    if (!IT.sb || !user) return Promise.resolve('');
    return IT.sb.from('profiles').select('role').eq('id', user.id).single().then(function (r) { return (r.data && r.data.role) || ''; }).catch(function () { return ''; });
  };
  IT.isAdmin = function (user) {
    if (!IT.sb || !user) return Promise.resolve(false);
    return IT.role(user).then(function (role) {
      if (role !== 'admin') return false;
      return IT.mfaPending().then(function (p) { return p ? IT.mfaPrompt().then(function (ok) { return ok; }) : true; });
    });
  };
  IT.loginUrl = function () { return 'auth.html?next=' + encodeURIComponent(location.pathname.split('/').pop() + location.search); };

  /* ── Thème ── */
  IT.setTheme = function (t) {
    document.documentElement.setAttribute('data-theme', t);
    try { localStorage.setItem('it-theme', t); } catch (e) {}
  };
  IT.toggleTheme = function () { IT.setTheme(document.documentElement.getAttribute('data-theme') === 'light' ? 'dark' : 'light'); };

  /* ── Toast ── */
  IT.toast = function (m) {
    var t = IT.$('#itToast');
    if (!t) { t = document.createElement('div'); t.id = 'itToast'; t.className = 'it-toast'; t.setAttribute('role', 'status'); document.body.appendChild(t); }
    t.textContent = m; t.classList.add('show');
    clearTimeout(IT._tt); IT._tt = setTimeout(function () { t.classList.remove('show'); }, 2600);
  };

  /* ── En-tête et pied communs ── */
  IT.chrome = function (active) {
    var hd = IT.$('#it-header'), ft = IT.$('#it-footer');
    var links = [['index.html', 'Accueil'], ['index.html#services', 'Services'], ['devis.html', 'Devis'], ['references.html', 'Références'], ['challenge.html', '🏆 Challenge'], ['blog.html', 'Blog'], ['equipe.html', 'Équipe'], ['index.html#contact', 'Contact']];
    if (hd) {
      hd.className = 'it-hd';
      hd.innerHTML = '<div class="wrap it-hd-in"><a class="it-brand" href="index.html"><img src="assets/logo.png" alt=""><span>INFOTELCOM</span></a>' +
        '<nav class="it-nav" id="itNav" aria-label="Navigation">' + links.map(function (l) { return '<a href="' + l[0] + '"' + (l[0] === active ? ' aria-current="page"' : '') + '>' + l[1] + '</a>'; }).join('') + '</nav>' +
        '<div class="it-hd-r"><a class="btn btn-wa it-hd-cta" href="' + IT.waLink('Bonjour INFOTELCOM, ') + '" target="_blank" rel="noopener noreferrer"><span aria-hidden="true">💬</span><span class="lbl">WhatsApp</span></a>' +
        '<button class="btn ic" id="itLg" type="button" aria-label="Language : français / English" title="FR / EN">' + (IT.lang() === 'en' ? 'FR' : 'EN') + '</button>' +
        '<button class="btn ic" id="itTh" type="button" aria-label="Changer de thème" title="Thème">🌓</button>' +
        '<button class="btn ic it-burger" id="itBg" type="button" aria-label="Menu" aria-expanded="false">☰</button></div></div>';
      IT.$('#itTh').onclick = IT.toggleTheme;
      IT.$('#itLg').onclick = function () { try { localStorage.setItem('it-lang', IT.lang() === 'en' ? 'fr' : 'en'); } catch (e) {} location.reload(); };
      IT.$('#itBg').onclick = function () { var n = IT.$('#itNav'); var o = n.classList.toggle('open'); this.setAttribute('aria-expanded', o); };
    }
    if (ft) {
      ft.className = 'it-ft';
      ft.innerHTML = '<div class="wrap"><form class="it-news" id="itNews" novalidate><label for="itNe"><b>📬 Newsletter</b> — nos actualités, ateliers et offres</label><div class="it-news-r"><input id="itNe" type="email" placeholder="votre@email.com" autocomplete="email" maxlength="160" aria-label="Votre e-mail"><input type="text" id="itNh" tabindex="-1" autocomplete="off" aria-hidden="true" style="position:absolute;left:-9999px;width:1px;height:1px"><button class="btn btn-p" type="submit">S\'abonner</button></div></form></div>' +
        '<div class="wrap it-ft-in"><span>© ' + new Date().getFullYear() + ' INFOTELCOM · Innover · Connecter · Sécuriser</span>' +
        '<nav><a href="index.html">Accueil</a><a href="devis.html">Devis</a><a href="references.html">Références</a><a href="blog.html">Blog</a><a href="equipe.html">Équipe</a><a href="villes.html">Où nous trouver</a><a href="partenaire.html">Partenaires</a><a href="temoignages.html">Avis</a><a href="ateliers.html">Ateliers</a><a href="paiement.html">Paiement</a><a href="challenge.html">Challenge</a><a href="carrieres.html">Carrières</a><a href="recherche.html">Recherche</a><a href="dossier.html">Dossier de présentation</a><a href="espace.html">Mon espace</a><a href="statut.html">Statut</a><a href="mentions-legales.html">Mentions légales</a><a href="mentions-legales.html#confidentialite">Confidentialité</a></nav></div>';
    }
    var nf = IT.$('#itNews');
    if (nf) nf.onsubmit = function (e) {
      e.preventDefault();
      var m = IT.$('#itNe').value.trim();
      if (IT.$('#itNh').value) return;
      if (!IT.validEmail(m)) { IT.toast('E-mail invalide'); return; }
      if (!IT.throttle('news', 8000)) { IT.toast('Un instant avant de réessayer'); return; }
      if (!IT.sb) { IT.toast('Service indisponible'); return; }
      IT.sb.rpc('newsletter_subscribe', { p_email: m, p_name: null, p_source: 'site' }).then(function (r) {
        if (r.error || r.data === false) IT.toast('Inscription impossible'); else { IT.toast('Merci, vous êtes inscrit(e) ✅'); nf.reset(); }
      });
    };
    IT.applyLang();
  };

  /* ── Anti-spam : délai minimal entre deux envois depuis ce navigateur ── */
  IT.throttle = function (key, ms) {
    try {
      var k = 'it-th-' + key, now = Date.now(), last = +localStorage.getItem(k) || 0;
      if (now - last < ms) return false;
      localStorage.setItem(k, String(now));
    } catch (e) {}
    return true;
  };

  /* ── Envoi d'un message : base de données (messages) + e-mail (Web3Forms) ── */
  IT.sendMessage = function (o) {
    var subject = o.subject, body = o.message;
    if (!IT.throttle('msg', 15000)) { IT.toast('Un instant avant un nouvel envoi'); return Promise.resolve(false); }
    var db = IT.sb
      ? IT.sb.from('messages').insert({ from_name: o.name, from_email: o.email, phone: o.phone || null, subject: subject, message: body }).then(function (r) { return !r.error; }).catch(function () { return false; })
      : Promise.resolve(false);
    var mail = fetch('https://api.web3forms.com/submit', {
      method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ access_key: W3F_KEY, subject: '[INFOTELCOM] ' + subject, from_name: o.name, email: o.email, replyto: o.email, message: 'Nom : ' + o.name + '\nEmail : ' + o.email + '\nTéléphone : ' + (o.phone || '—') + '\n\n' + body, botcheck: '' })
    }).then(function (r) { return r.json(); }).then(function (d) { return !!d.success; }).catch(function () { return false; });
    return Promise.all([db, mail]).then(function (a) { return a[0] || a[1]; });
  };

  /* ── Notification e-mail à l'équipe (Web3Forms) : nouvelle commande, inscription, demande… ── */
  IT.notify = function (subject, message, from) {
    from = from || {};
    return fetch('https://api.web3forms.com/submit', {
      method: 'POST', headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
      body: JSON.stringify({ access_key: W3F_KEY, subject: '[INFOTELCOM] ' + subject, from_name: from.name || 'Site INFOTELCOM', email: from.email || 'contact.infotelcom@gmail.com', message: message, botcheck: '' })
    }).then(function (r) { return r.json(); }).then(function (d) { return !!d.success; }).catch(function () { return false; });
  };

  IT.validEmail = function (e) { return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e); };

  /* ── Statistiques de visites : sans cookie, sans IP, sans identifiant ── */
  IT.track = function () {
    try {
      if (!IT.sb || navigator.doNotTrack === '1' || /^(localhost|127\.)/.test(location.hostname) || /\/admin/.test(location.pathname)) return;
      var p = location.pathname.replace(/\/index\.html$/, '/') || '/';
      var k = 'it-pv:' + p;
      if (sessionStorage.getItem(k)) return;
      sessionStorage.setItem(k, '1');
      var ref = ''; try { ref = document.referrer ? new URL(document.referrer).hostname : ''; } catch (e) {}
      if (ref === location.hostname) ref = '';
      IT.sb.from('page_views').insert({ path: p.slice(0, 120), ref: ref.slice(0, 80), device: innerWidth < 760 ? 'mobile' : 'desktop', lang: (navigator.language || '').slice(0, 5) }).then(function () {}, function () {});
    } catch (e) {}
  };

  document.addEventListener('DOMContentLoaded', function () { IT.track(); });
  if ('serviceWorker' in navigator && location.protocol.indexOf('http') === 0) {
    window.addEventListener('load', function () { navigator.serviceWorker.register('sw.js').catch(function () {}); });
  }
})();
