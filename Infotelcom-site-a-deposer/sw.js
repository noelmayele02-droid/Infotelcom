/* INFOTELCOM — service worker (site installable + pages consultables hors ligne)
   Pour forcer une mise à jour chez tous les visiteurs : changer le numéro de VERSION. */
const VERSION = 'it-v4';
const CORE = ['index.html', 'challenge.html', 'devis.html', 'carrieres.html', 'recherche.html', 'dossier.html', 'paiement.html', 'ateliers.html', 'references.html', 'equipe.html', 'blog.html', 'villes.html', 'partenaire.html', 'temoignages.html', 'statut.html', 'verifier.html', 'certificat.html', 'assets/references.js', 'assets/og-image.png', 'assets/pay-config.js', 'mentions-legales.html', 'assets/it.css', 'assets/it.js', 'assets/logo.png', 'manifest.webmanifest'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(VERSION).then(c => Promise.all(CORE.map(u => c.add(u).catch(() => {})))).then(() => self.skipWaiting()));
});
self.addEventListener('activate', e => {
  e.waitUntil(caches.keys().then(ks => Promise.all(ks.filter(k => k !== VERSION).map(k => caches.delete(k)))).then(() => self.clients.claim()));
});
self.addEventListener('fetch', e => {
  const r = e.request;
  if (r.method !== 'GET') return;
  const u = new URL(r.url);
  if (u.origin !== location.origin) return;                       // Supabase, CDN, Google : jamais en cache
  if (/\/(admin|auth|dashboard)/.test(u.pathname)) return;        // pages privées : toujours en ligne
  if (r.mode === 'navigate') {                                    // pages : réseau d'abord, cache en secours
    e.respondWith(fetch(r).then(res => { const c = res.clone(); caches.open(VERSION).then(x => x.put(r, c)); return res; })
      .catch(() => caches.match(r).then(m => m || caches.match('index.html'))));
    return;
  }
  e.respondWith(caches.match(r).then(m => {                       // fichiers : cache puis mise à jour en arrière-plan
    const net = fetch(r).then(res => { if (res.ok) { const c = res.clone(); caches.open(VERSION).then(x => x.put(r, c)); } return res; }).catch(() => m);
    return m || net;
  }));
});
