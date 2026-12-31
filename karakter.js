// Yakamoz karakteri: tek fonksiyon, parametrelerle ifade üretir.
let _yid = 0;
function yako(o = {}) {
  const p = Object.assign({ eye: 'open', blink: 0, mouth: 'smile', open: 0, glow: 0.4, look: [0, 0],
    fin: 0, tilt: 0, squash: 0, mood: '#4DF3DC', brow: 0, aura: true }, o);
  const id = 'y' + (_yid++);
  const [lx, ly] = p.look;
  const eye = (cx) => {
    const s = cx < 200 ? -1 : 1;
    if (p.eye === 'happy') return `<path d="M${cx-24},232 Q${cx},200 ${cx+24},232" fill="none" stroke="#06223F" stroke-width="10" stroke-linecap="round"/>`;
    if (p.eye === 'closed') return `<path d="M${cx-24},224 Q${cx},246 ${cx+24},224" fill="none" stroke="#06223F" stroke-width="9" stroke-linecap="round"/>`;
    const ry = (p.eye === 'soft' ? 25 : p.eye === 'wide' ? 36 : 32) * Math.max(0.06, 1 - p.blink);
    const rx = p.eye === 'wide' ? 27 : 25;
    const x = cx + lx * 5, y = 226 + ly * 4;
    let h = `<ellipse cx="${x}" cy="${y}" rx="${rx}" ry="${ry}" fill="#06223F"/>`;
    if (p.blink < 0.5) h += `<circle cx="${x + 8 + lx*5}" cy="${y - 11 + ly*5}" r="8.5" fill="#fff"/><circle cx="${x - 9 + lx*4}" cy="${y + 11 + ly*3}" r="4" fill="${p.mood}"/>`;
    if (p.brow) h += `<path d="M${cx - 20},${182 + s * p.brow * -7 * -1} L${cx + 20},${182 + s * p.brow * 7}" stroke="#0A3F6B" stroke-width="7" stroke-linecap="round"/>`;
    return h;
  };
  let mouth;
  if (p.open > 0.08) {
    const h = 6 + p.open * 24, w = 24 - p.open * 5;
    mouth = `<clipPath id="${id}m"><ellipse cx="200" cy="284" rx="${w}" ry="${h}"/></clipPath><ellipse cx="200" cy="284" rx="${w}" ry="${h}" fill="#06223F"/><ellipse cx="200" cy="${290 + h*0.6}" rx="17" ry="13" fill="#FF8A73" clip-path="url(#${id}m)"/>`;
  } else {
    const d = { smile: 'M178,276 Q200,298 222,276', grin: 'M170,272 Q200,312 230,272 Z', flat: 'M186,284 L214,284',
      small: 'M188,281 Q200,290 212,281', oh: '' }[p.mouth];
    mouth = p.mouth === 'oh' ? `<ellipse cx="200" cy="284" rx="9" ry="11" fill="#06223F"/>`
      : `<path d="${d}" fill="${p.mouth === 'grin' ? '#06223F' : 'none'}" stroke="#06223F" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>`;
  }
  const spots = [[92,262,7],[108,284,9],[90,300,5],[116,312,6],[132,334,5],[308,262,7],[292,284,9],[310,300,5],[284,312,6],[268,334,5]]
    .map(([x,y,r], i) => `<circle cx="${x}" cy="${y}" r="${r*2.4}" fill="${p.mood}" opacity="${0.42*p.glow}"/><circle cx="${x}" cy="${y}" r="${r}" fill="${mix('#2FA9BE', '#F2FFFB', p.glow)}"/>`).join('');
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 420" width="100%" height="100%" style="overflow:visible">
  <defs>
    <radialGradient id="${id}a"><stop offset="0" stop-color="${p.mood}" stop-opacity="${0.25+0.45*p.glow}"/><stop offset="1" stop-color="${p.mood}" stop-opacity="0"/></radialGradient>
    <linearGradient id="${id}b" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5BE0D0"/><stop offset=".55" stop-color="#1FA3BF"/><stop offset="1" stop-color="#1361A6"/></linearGradient>
    <radialGradient id="${id}c" cx=".5" cy=".5"><stop offset="0" stop-color="${p.mood}" stop-opacity="${0.25+0.6*p.glow}"/><stop offset="1" stop-color="${p.mood}" stop-opacity="0"/></radialGradient>
    <linearGradient id="${id}h" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFD54A"/><stop offset="1" stop-color="#F5A81C"/></linearGradient>
  </defs>
  ${p.aura ? `<circle cx="200" cy="235" r="230" fill="url(#${id}a)"/>` : ''}
  <g transform="rotate(${p.tilt} 200 370) translate(200 385) scale(${1+p.squash*0.06} ${1-p.squash*0.07}) translate(-200 -385)">
    <path transform="rotate(${-p.fin*38} 76 270)" d="M84,240 C40,244 14,274 20,306 C46,312 74,304 92,286 Z" fill="#1787B4"/>
    <path transform="rotate(${p.fin*38} 324 270)" d="M316,240 C360,244 386,274 380,306 C354,312 326,304 308,286 Z" fill="#1787B4"/>
    <path d="M200,86 C286,86 340,160 340,248 C340,318 318,352 292,372 Q276,386 258,372 Q240,356 220,374 Q200,390 180,374 Q160,356 142,372 Q124,386 108,372 C82,352 60,318 60,248 C60,160 114,86 200,86 Z" fill="url(#${id}b)"/>
    <ellipse cx="200" cy="318" rx="84" ry="56" fill="url(#${id}c)"/>
    ${spots}
    ${eye(148)}${eye(252)}
    ${mouth}
    <path d="M44,158 C40,132 92,122 112,116 C120,56 152,28 200,28 C248,28 280,56 288,116 C308,122 360,132 356,158 C352,178 300,150 200,150 C100,150 48,178 44,158 Z" fill="url(#${id}h)"/>
    <path d="M112,116 C150,102 250,102 288,116 L289,130 C250,116 150,116 111,130 Z" fill="#D9850F"/>
    <path d="M148,72 C156,54 170,46 186,43" fill="none" stroke="#FFF0B8" stroke-width="8" stroke-linecap="round"/>
  </g></svg>`;
}
function mix(a, b, t) {
  t = Math.max(0, Math.min(1, t));
  const h = (c) => [1, 3, 5].map(i => parseInt(c.slice(i, i + 2), 16)), A = h(a), B = h(b);
  return '#' + A.map((v, i) => Math.round(v + (B[i] - v) * t).toString(16).padStart(2, '0')).join('');
}
if (typeof module !== 'undefined') module.exports = { yako, mix };
