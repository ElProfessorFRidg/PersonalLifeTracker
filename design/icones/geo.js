// Boîte à outils de dessin, chargée avant logos.js (navigateur et Node).
// Tout se dessine dans un carré de 128 x 128. Un polygone = [[x,y],[x,y],...].
const f = n => +n.toFixed(2);
// polygone -> chemin SVG
const P = a => 'M' + a.map(p => f(p[0]) + ' ' + f(p[1])).join('L') + 'Z';
// rectangle -> chemin (à soustraire avec fill-rule="evenodd" pour percer une fenêtre)
const sq = (x, y, w, h = w) => `M${x} ${y}h${w}v${h}h${-w}Z`;
const area = a => a.reduce((s, p, i) => { const q = a[(i + 1) % a.length]; return s + p[0] * q[1] - q[0] * p[1] }, 0);
// retrait parallèle de chaque arête : donne des joints d'épaisseur constante entre deux formes voisines
function inset(a, d) {
  if (area(a) < 0) a = [...a].reverse();
  const n = a.length, L = a.map((p, i) => { const q = a[(i + 1) % n], x = q[0] - p[0], y = q[1] - p[1], l = Math.hypot(x, y); return { p: [p[0] - y / l * d, p[1] + x / l * d], v: [x / l, y / l] } });
  return L.map((b, i) => { const A = L[(i + n - 1) % n], c = A.v[0] * b.v[1] - A.v[1] * b.v[0]; if (Math.abs(c) < .02) return b.p; const t = ((b.p[0] - A.p[0]) * b.v[1] - (b.p[1] - A.p[1]) * b.v[0]) / c; return [A.p[0] + A.v[0] * t, A.p[1] + A.v[1] * t] });
}
// polygone aux angles adoucis de r
function R(a, r) {
  const n = a.length;
  return a.map((p, i) => { const o = a[(i + n - 1) % n], q = a[(i + 1) % n], u = k => { const l = Math.hypot(k[0] - p[0], k[1] - p[1]), t = Math.min(r, l * .42) / l; return f(p[0] + (k[0] - p[0]) * t) + ' ' + f(p[1] + (k[1] - p[1]) * t) }; return (i ? 'L' : 'M') + u(o) + 'Q' + f(p[0]) + ' ' + f(p[1]) + ' ' + u(q) }).join('') + 'Z';
}
// pièce d'un assemblage (pierre, tuile, carreau) : joint g, angles adoucis r
const stone = (a, g, r) => R(inset(a, g / 2), r);
// point sur un cercle de centre (64,64), angle en degrés (0 = droite, sens horaire)
const polar = (r, a, cx = 64, cy = 64) => [cx + r * Math.cos(a * Math.PI / 180), cy + r * Math.sin(a * Math.PI / 180)];
// disque et anneau (rayon extérieur, rayon intérieur), à utiliser avec fill-rule="evenodd"
const disque = (r, cx = 64, cy = 64) => `M${f(cx - r)} ${cy}a${r} ${r} 0 1 0 ${2 * r} 0a${r} ${r} 0 1 0 ${-2 * r} 0Z`;
const anneau = (r1, r2, cx = 64, cy = 64) => disque(r1, cx, cy) + disque(r2, cx, cy);
// retire "trou" (chemin) de "contenu" (SVG), avec une marge vide autour : pour superposer deux formes proprement
const decoupe = (contenu, trou, marge = 0) => { const i = uid('d'); return `<mask id="${i}" maskUnits="userSpaceOnUse" x="-32" y="-32" width="192" height="192"><path fill="#fff" d="M-32 -32h192v192h-192Z"/><path fill="#000" stroke="#000" stroke-width="${2 * marge}" d="${trou}"/></mask><g mask="url(#${i})">${contenu}</g>` };
// identifiant unique, obligatoire pour chaque mask / clipPath (le même logo est affiché plusieurs fois)
let _uid = 0; const uid = p => (p || 'u') + _uid++;
const path = (d, fill, extra = '') => `<path fill="${fill}" d="${d}" ${extra}/>`;
const svg = (inner, s) => `<svg viewBox="0 0 128 128" width="${s}" height="${s}" aria-hidden="true">${inner}</svg>`;
// icône d'application : version simplifiée, recadrée sur l'encre réelle [x,y,l,h]
function icone(L, M, s, boite, rx = 28, marge = s <= 20 ? .9 : .74) {
  const [x, y, l, h] = boite || [0, 0, 128, 128], k = 128 * marge / Math.max(l, h), c = M.couleurs;
  return svg(`<rect width="128" height="128" rx="${rx}" fill="${c.fonce}"/><g transform="translate(64 64) scale(${f(k)}) translate(${f(-x - l / 2)} ${f(-y - h / 2)})">${L.dessin(c.clair, accent(L, M)[1], true, c.fonce)}</g>`, s);
}
const accent = (L, M) => L.accent || [M.couleurs.accent, M.couleurs.accentSombre || M.couleurs.accent];
