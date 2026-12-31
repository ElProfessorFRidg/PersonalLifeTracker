// Icônes proposées pour Personal Life Tracker. Tout est dessiné dans un carré 128 x 128 = l'icône iOS entière.
// dessin(k) : k = { bg, a (encre), t (taf), s (cours), e (courses), n (repère « maintenant ») }
const MENTHE = '#4FE3A1', ROSE = '#FF93D2', CIEL = '#7CC7FF', BLANC = '#F7F8FB', NUIT = '#0B0C11', SAPIN = '#0C3527', ENCRE = '#0D1512';

// heure -> angle sur le cadran 24 h de l'app : midi en haut, minuit en bas
const H = h => h / 24 * 360 + 90;
const pt = (r, a, cx = 64, cy = 64) => polar(r, a, cx, cy).map(f).join(' ');
const arc = (r, a0, a1, w, col, cx = 64, cy = 64, cap = 'round') => `<path fill="none" stroke="${col}" stroke-width="${w}" stroke-linecap="${cap}" d="M${pt(r, a0, cx, cy)}A${r} ${r} 0 ${a1 - a0 > 180 ? 1 : 0} 1 ${pt(r, a1, cx, cy)}"/>`;
const trait = (d, w, col, cap = 'round') => `<path fill="none" stroke="${col}" stroke-width="${w}" stroke-linecap="${cap}" stroke-linejoin="round" d="${d}"/>`;
const rond = (x, y, r, col) => `<circle cx="${f(x)}" cy="${f(y)}" r="${r}" fill="${col}"/>`;
const pil = (x, y, w, h, col, r = Math.min(w, h) / 2, o = 1) => `<rect x="${f(x)}" y="${f(y)}" width="${w}" height="${h}" rx="${r}" fill="${col}"${o < 1 ? ` opacity="${o}"` : ''}/>`;

// 1. Cadran 24 h, cours 8-17, taf 18-22, aiguilles en L
function cadran(k) {
  return arc(41, H(0.4), H(5.9), 16, k.a).replace('/>', ' opacity=".18"/>') + arc(41, H(8), H(16), 16, k.s) + arc(41, H(18), H(22.3), 16, k.t)
    + trait('M61 42V67H80', 12, k.a);
}
// 2. Epingle en deux moitiés
function epingle(k) {
  const i = uid('e'), G = 2.6; // épingle pleine, fendue en deux, trou rond
  const forme = 'M64 117C53 102 25 83 25 51A39 39 0 0 1 103 51C103 83 75 102 64 117Z';
  return `<mask id="${i}" maskUnits="userSpaceOnUse" x="0" y="0" width="128" height="128"><path fill="#fff" d="${forme}"/><path fill="#000" d="${disque(20, 64, 51)}"/><path fill="#000" d="M${64 - G} 0h${2 * G}v128h${-2 * G}Z"/></mask><g mask="url(#${i})"><path fill="${k.s}" d="M0 0h64v128H0Z"/><path fill="${k.t}" d="M64 0h64v128H64Z"/></g>` + rond(64, 51, 11, k.a);
}
// 3. P : cadran + créneau
function lettre(k) {
  const i = uid('l'); // créneau debout + cadran coupé net à 5 du créneau
  return pil(26, 18, 19, 92, k.a) + `<clipPath id="${i}"><path d="M50 0h78v128H50Z"/></clipPath><g clip-path="url(#${i})">${arc(27.5, 89, 271, 20, k.s, 72, 53, 'butt')}${arc(27.5, -90, 90, 20, k.t, 72, 53, 'butt')}</g>`;
}
// 4. Créneaux du planning décalés en coche
function coche(k) {
  const X = [24, 44, 64, 84, 104], Y = [51, 71, 53, 35, 17], C = [k.s, k.s, k.t, k.t, k.t];
  return X.map((x, i) => pil(x - 8, Y[i], 16, 40, C[i])).join('');
}
// 5. « : » de l'heure + « ) » du cadran
function sourire(k) {
  return rond(38, 47, 10.5, k.a) + rond(38, 81, 10.5, k.a) + arc(46, -50, 50, 19, k.a, 45, 64) + rond(45 + 46 * Math.cos(50 * Math.PI / 180), 64 + 46 * Math.sin(50 * Math.PI / 180), 5, k.n);
}
// 6. Hibou, deux yeux = deux cadrans
function hibou(k) {
  const tete = 'M12 12C30 17 46 29 64 29C82 29 98 17 116 12C118 30 119 40 130 56V132H-2V56C9 40 10 30 12 12Z';
  const oeil = (x, col) => rond(x, 66, 27.5, k.bg) + rond(x, 66, 22.5, col) + rond(x, 66, 11.5, k.bg) + rond(x + 4, 62, 3.8, k.a);
  return path('M-2 -2H130V56H100V40H28V56H-2Z', k.bg) + path(tete, k.a) + oeil(36.5, k.s) + oeil(91.5, k.t) + path(R([[53, 86], [75, 86], [64, 108]], 5), k.n);
}
// 7. Cours le jour, taf le soir
function joursoir(k) {
  let o = `<path fill="${k.bg2 || k.bg}" d="M64 0H128V128H64Z"/>`;
  o += `<path fill="${k.a}" d="M60 36A28 28 0 0 0 60 92Z"/>`;
  for (const a of [104, 142, 180, 218, 256]) o += trait(`M${pt(38, a, 61)}L${pt(49, a, 61)}`, 8, k.a);
  return o + `<path fill="${k.t}" d="M68 24A40 40 0 0 1 68 104A50 50 0 0 0 68 24Z"/>`;
}
// 8. Ticket de caisse, une ligne par créneau
function ticket(k) {
  const x0 = 29, x1 = 99, n = 5, w = (x1 - x0) / n, y = 110; let d = `M${x0} -4V${y}`;
  for (let i = 0; i < n; i++) d += `L${f(x0 + w * (i + .5))} ${y - 11}L${f(x0 + w * (i + 1))} ${y}`;
  return path(d + `V-4Z`, k.a) + pil(40, 20, 34, 13, k.s) + pil(40, 42, 48, 13, k.t) + pil(40, 64, 22, 13, k.e) + pil(74, 64, 14, 13, k.t);
}
// 9. Livre ouvert + poignée = mallette
function mallette(k) {
  const page = 'M16 50C16 47 18 45 21 44.500C36 42 50 45 61 53.500V109C50 101 36 98 21 100.500C18 101 16 99 16 96Z';
  return path(page, k.s) + `<g transform="matrix(-1 0 0 1 128 0)">${path(page, k.t)}</g>` + trait('M45 34V30A10 10 0 0 1 55 20H73A10 10 0 0 1 83 30V34', 10, k.a);
}
// 10. Le crayon qui note l'heure
function crayon(k) {
  const cx = 53, cy = 74, r = 35, a = -45 * Math.PI / 180, x = cx + r * Math.cos(a), y = cy + r * Math.sin(a);
  return arc(r, -22, 238, 15, k.t, cx, cy) + trait('M52 57V76H63', 9, k.h || k.a) + `<g transform="translate(${f(x)} ${f(y)}) rotate(-45)">${path(R([[-2, 0], [14, -10], [14, 10]], 3), k.a)}${path('M18 -10H36V10H18Z', k.s)}${path('M40 -10H43A6 6 0 0 1 49 -4V4A6 6 0 0 1 43 10H40Z', k.a)}</g>`;
}

const S = { bg: NUIT, a: BLANC, t: MENTHE, s: ROSE, e: CIEL, n: BLANC };        // tenue sombre par défaut
const LOGOS = [
  { id: 'cadran', nom: 'La journée en L', idee: 'Le cadran 24 h de l’Accueil : cours en rose, taf en vert, nuit en gris. Les aiguilles font le L de Life.', legende: 'le cadran de l’Accueil', dessin: cadran, k: { bg: SAPIN } },
  { id: 'mallette', nom: 'Le livre-mallette', idee: 'Les deux symboles de l’app, le livre des cours et la mallette du taf, réunis en un seul objet.', legende: 'les pastilles Taf et Cours', dessin: mallette, k: { bg: '#1D2230' } },
  { id: 'hibou', nom: 'Le hibou', idee: 'Il étudie et il bosse tard. Un œil sur les cours, un œil sur le taf, rien ne lui échappe.', legende: 'l’alerte nuit courte', plein: true, dessin: hibou,
    k: { bg: '#132F43', a: '#D3E8F8', n: '#FFC259' }, sombre: { a: '#D3E8F8', n: '#FFC259' }, teinte: { n: '#8E929C' } },
  { id: 'epingle', nom: 'L’épingle partagée', idee: 'Les heures se notent quand tu arrives quelque part. Une épingle, deux moitiés : l’école et le taf.', legende: 'un lieu et sa zone', dessin: epingle,
    k: { bg: BLANC, a: '#12141A', s: '#D83C9C', t: '#0B8A57' } },
  { id: 'coche', nom: 'Le planning coché', idee: 'Cinq créneaux du planning, décalés d’un jour à l’autre, dessinent la coche de « Fait ».', legende: 'la grille du planning', dessin: coche, k: { bg: '#0B3F63' } },
  { id: 'sourire', nom: 'L’heure qui sourit', idee: 'Les deux points de 1:14 et un bout du cadran. Le petit point au bout, c’est maintenant.', legende: 'le chrono de l’Accueil', dessin: sourire,
    k: { bg: MENTHE, a: ENCRE, n: MENTHE }, sombre: { a: MENTHE, n: NUIT }, teinte: { n: '#15171E' } },
  { id: 'joursoir', nom: 'Jour et soir', idee: 'Les cours la journée, le taf le soir. Un seul disque, moitié soleil, moitié lune.', legende: 'cours le matin, taf ensuite', dessin: joursoir,
    k: { bg: '#E455A6', bg2: SAPIN } },
  { id: 'ticket', nom: 'Le ticket de caisse', idee: 'Tes heures sortent comme un ticket. Une ligne par activité : cours, taf, courses.', legende: 'la liste d’Aujourd’hui', dessin: ticket,
    k: { bg: '#0A6B44', t: '#0A6B44', s: '#C5308F', e: '#2D74C8' }, sombre: { t: '#0A6B44', s: '#C5308F', e: '#2D74C8' }, teinte: { t: '#3A3D46', s: '#6F737D', e: '#8E929C' }, forme: { s: '#FFF', t: '#FFF', e: '#FFF' } },
  { id: 'crayon', nom: 'Le crayon tout seul', idee: '« Tes heures, notées toutes seules » : le crayon trace le cadran sans personne pour le tenir.', legende: 'le premier écran', dessin: crayon,
    k: { bg: CIEL, t: '#0B2E47', h: '#0B2E47', s: '#D83C9C' } },
  { id: 'lettre', nom: 'Le P de Personal', idee: 'Un créneau debout et un cadran côte à côte font un P, moitié cours, moitié taf.', legende: 'les créneaux du planning', dessin: lettre, k: { bg: '#5B1846' } },
];
