/* ═══════════════════════════════════════════════════════════════
   INFOTELCOM — RÉGLAGES DE PAIEMENT (le seul fichier à modifier pour les paiements)
   • Laisse un champ vide ('') : le moyen de paiement reste utilisable via WhatsApp / contact.
   • Remplis-le : le moyen de paiement devient automatique sur la page paiement.html.
   ═══════════════════════════════════════════════════════════════ */
window.PAY_CONFIG = {
  /* Numéro WhatsApp qui reçoit les demandes de paiement (format international sans +) */
  whatsapp: '242068498792',

  /* MOBILE MONEY — numéros marchands qui reçoivent l'argent
     (compte MTN MoMo / Airtel Money au nom d'INFOTELCOM) */
  mtn:    { number: '+242 06 849 87 92', holder: 'INFOTELCOM' },
  airtel: { number: '', holder: 'INFOTELCOM' },   // ex. '+242 05 XXX XX XX'

  /* CARTE BANCAIRE (Visa / Mastercard) — liens de paiement sécurisés
     Crée un « lien de paiement » chez ton prestataire (Stripe, Flutterwave, CinetPay, PayDunya, etc.)
     pour chaque article, puis colle-le ici. Clés = identifiants du catalogue. */
  cardLinks: {
    // 'formation-cyber': 'https://...',
    // 'plan-pro': 'https://...',
  },
  cardLinkDefault: '',   // lien utilisé si l'article n'a pas son propre lien

  /* VIREMENT BANCAIRE */
  bank: {},
  /* Virement / Wero : numéro français qui reçoit les paiements (les identifiants bancaires complets sont communiqués en privé) */
  wero: '+33 6 52 86 11 59',
  /* PayPal : identifiant paypal.me du compte INFOTELCOM (public par nature ; le compte lui-même n'est jamais exposé) */
  paypal: 'AlbertM242',
   // NE METS PAS TON IBAN ICI (fichier public) : saisis-le dans l'admin › Paiements › Coordonnées bancaires

  /* Prix de secours si la base de données est indisponible (la base reste la référence) */
  catalogFallback: [
    { id: 'formation-web-fullstack', type: 'formation', title: 'Développement Web Full Stack', amount: 150000 },
    { id: 'formation-cloud-devops', type: 'formation', title: 'Administration Cloud & DevOps', amount: 160000 },
    { id: 'formation-cyber', type: 'formation', title: 'Cybersécurité & Hacking Éthique', amount: 180000 },
    { id: 'formation-data-ml', type: 'formation', title: 'Data Science & Machine Learning', amount: 190000 },
    { id: 'formation-marketing-seo', type: 'formation', title: 'Marketing Numérique & SEO', amount: 90000 },
    { id: 'formation-uxui', type: 'formation', title: 'UX/UI Design Avancé', amount: 100000 },
    { id: 'plan-starter', type: 'abonnement', title: 'Abonnement Starter', amount: 5000, period: '/mois' },
    { id: 'plan-pro', type: 'abonnement', title: 'Abonnement Pro', amount: 20000, period: '/mois' }
  ]
};
