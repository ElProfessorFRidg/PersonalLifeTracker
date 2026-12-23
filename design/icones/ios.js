// Mise en icône iOS : coins continus, 4 tenues.
const COINS = (() => { const n = 5, p = []; for (let i = 0; i < 120; i++) { const t = i / 120 * 2 * Math.PI, c = Math.cos(t), s = Math.sin(t); p.push([64 + 64 * Math.sign(c) * Math.abs(c) ** (2 / n), 64 + 64 * Math.sign(s) * Math.abs(s) ** (2 / n)]) } return P(p) })();
// iOS applique la couleur choisie par la personne sur l'icône en niveaux de gris
const TEINTE = [255, 178, 92];
const teinter = k => Object.fromEntries(Object.entries(k).map(([n, c]) => [n, /^bg/.test(n) || c === '#15171E' ? '#15171E' : '#' + TEINTE.map((t, i) => Math.round(t * parseInt(c.slice(1 + 2 * i, 3 + 2 * i), 16) / 255).toString(16).padStart(2, '0')).join('')]));
// La version livrée à iOS : la même sans la couleur, en gris neutres sur fond noir.
const griser = L => {
  const k = { bg: '#15171E', bg2: '#15171E', a: '#FFFFFF', t: '#C9CCD3', s: '#8E929C', e: '#6F737D', n: '#FFFFFF', ...(L.teinte || {}) };
  const gris = c => { const v = i => parseInt(c.slice(i, i + 2), 16), y = Math.round(.2126 * v(1) + .7152 * v(3) + .0722 * v(5)); return '#' + y.toString(16).padStart(2, '0').repeat(3) };
  return Object.fromEntries(Object.entries(k).map(([n, c]) => [n, c === '#15171E' ? '#000000' : gris(c)]));
};
function tenue(L, m) {
  const base = { ...S, ...L.k };
  if (m === 'sombre') return { ...S, ...(L.sombre || {}) };
  if (m === 'gris') return griser(L);
  if (m === 'teinte') return teinter({ bg: '#15171E', bg2: '#15171E', a: '#FFFFFF', t: '#C9CCD3', s: '#8E929C', e: '#6F737D', n: '#FFFFFF', ...(L.teinte || {}) });
  if (m === 'forme') return { bg: '#FFFFFF', bg2: '#FFFFFF', a: '#000', t: '#000', s: '#000', e: '#000', n: '#FFF', ...(L.forme || {}) };
  return base;
}
function icoIOS(L, s, m = '', carre = false) {
  const k = tenue(L, m), i = uid('i');
  return `<svg viewBox="0 0 128 128" width="${s}" height="${s}" aria-hidden="true"><clipPath id="${i}"><path d="${carre ? 'M0 0h128v128H0Z' : COINS}"/></clipPath><g clip-path="url(#${i})">${L.plein ? '' : `<path fill="${k.bg}" d="M-1 -1h130v130H-1Z"/>`}${L.dessin(k)}</g>${carre ? '' : `<path fill="none" stroke="${m === 'forme' ? '#0003' : '#ffffff2e'}" stroke-width="1.4" d="${COINS}" transform="translate(.7 .7) scale(.989)"/>`}</svg>`;
}
