// Builds AppIcon.icon — an Icon Composer document whose layers macOS renders
// as Liquid Glass in Default, Dark, Clear and Tinted appearances.
//
// Design, after Apple's own icons (Weather, Photos, Journal, Freeform): one
// bold idea filling most of the tile, made of overlapping translucent glass
// shapes whose tints blend where they cross, on a single rich gradient.
// Here: a snowflake built from three crossing glass bars, each a slightly
// different icy tint (white, aqua, periwinkle), so the centre glows where
// all three overlap.
// Usage: node make-icon.mjs
import { mkdirSync, writeFileSync, rmSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const OUT = fileURLToPath(new URL('./AppIcon.icon/', import.meta.url))
rmSync(OUT, { recursive: true, force: true })
mkdirSync(OUT + 'Assets', { recursive: true })

const S = 1024
const cx = 512, cy = 512
const f = n => Math.round(n * 100) / 100
const svg = body => `<svg xmlns="http://www.w3.org/2000/svg" width="${S}" height="${S}" viewBox="0 0 ${S} ${S}">${body}</svg>`

// One bar of the snowflake: a full diameter through the centre, with a single
// pair of branches near each end. Thick, rounded, readable at 16 px.
const R = 318 // half the bar's length
const BAR = 88 // bar thickness
const BRANCH_AT = 0.54 // where the branches leave the bar
const BRANCH_LEN = 112
const BRANCH_W = 68

function bar(angleDeg) {
  const a = (angleDeg * Math.PI) / 180
  const ux = Math.cos(a), uy = Math.sin(a)
  let d = `M${f(cx - ux * R)} ${f(cy - uy * R)} L${f(cx + ux * R)} ${f(cy + uy * R)}`
  for (const dir of [-1, 1]) {
    const bx = cx + dir * ux * R * BRANCH_AT, by = cy + dir * uy * R * BRANCH_AT
    for (const side of [-1, 1]) {
      // Branches sweep outward, 50° off the bar.
      const b = a + (dir === 1 ? 0 : Math.PI) + side * (50 * Math.PI) / 180
      d += ` M${f(bx)} ${f(by)} L${f(bx + Math.cos(b) * BRANCH_LEN)} ${f(by + Math.sin(b) * BRANCH_LEN)}`
    }
  }
  const branchPaths = d.split(' M').slice(1).map(p => 'M' + p)
  const main = d.split(' M')[0]
  return svg(
    `<path d="${main}" stroke="#fff" stroke-width="${BAR}" stroke-linecap="round" fill="none"/>` +
    `<path d="${branchPaths.join(' ')}" stroke="#fff" stroke-width="${BRANCH_W}" stroke-linecap="round" fill="none"/>`,
  )
}

writeFileSync(OUT + 'Assets/bar-a.svg', bar(90)) // vertical
writeFileSync(OUT + 'Assets/bar-b.svg', bar(30))
writeFileSync(OUT + 'Assets/bar-c.svg', bar(150))

// ── The document.
const hex = (h, a = 1) => {
  const v = [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255)
  return `extended-srgb:${[...v, a].map(x => x.toFixed(5)).join(',')}`
}

const layer = (name, light, dark) => ({
  'image-name': `${name}.svg`,
  name,
  glass: true,
  position: { scale: 1, 'translation-in-points': [0, 0] },
  'fill-specializations': [
    { value: { solid: hex(light) } },
    { appearance: 'dark', value: { solid: hex(dark) } },
  ],
})

const icon = {
  // A winter sky: bright blue at the top deepening below (light);
  // midnight navy (dark).
  fill: { 'linear-gradient': [hex('#5DB2FF'), hex('#1F5FE6')] },
  'fill-specializations': [
    { value: { 'linear-gradient': [hex('#5DB2FF'), hex('#1F5FE6')] } },
    { appearance: 'dark', value: { 'linear-gradient': [hex('#1A2A4F'), hex('#070C1A')] } },
  ],
  groups: [
    {
      name: 'Snowflake',
      layers: [
        layer('bar-a', '#F2F9FF', '#E3F1FF'),
        layer('bar-b', '#BDEBFF', '#8FD6FF'),
        layer('bar-c', '#D3D8FF', '#A9B4FF'),
      ],
      shadow: { kind: 'layer-color', opacity: 0.45 },
      translucency: { enabled: true, value: 0.5 },
      specular: true,
    },
  ],
  'supported-platforms': { squares: ['macOS'] },
}

writeFileSync(OUT + 'icon.json', JSON.stringify(icon, null, 2))
console.log('wrote', OUT)
