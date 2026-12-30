// Regresión del visor: node visor/pruebas/visor.pruebas.js  (necesita ffmpeg y Playwright)
const { chromium } = require('playwright'), { execFileSync } = require('child_process');
const assert = require('assert'), fs = require('fs'), os = require('os'), path = require('path');
const D = fs.mkdtempSync(path.join(os.tmpdir(), 'visor-'));
const ffmpeg = a => execFileSync('ffmpeg', ['-y', '-v', 'error', ...a]);
// Ruido propio de cada cámara más una «palmada»; la misma semilla de palmada = el mismo sonido
function video(nombre, ms, palmada, ruido) {
  ffmpeg(['-f', 'lavfi', '-i', 'testsrc2=s=320x180:r=30:d=12', '-f', 'lavfi', '-i', `anoisesrc=r=48000:a=0.02:seed=${ruido}:d=12`,
    '-f', 'lavfi', '-i', `anoisesrc=r=48000:a=0.8:seed=${palmada}:d=0.05`,
    '-filter_complex', `[2:a]adelay=${ms}:all=1[c];[1:a][c]amix=duration=first:normalize=0[a]`,
    '-map', '0:v', '-map', '[a]', '-c:v', 'libvpx', '-deadline', 'realtime', '-cpu-used', '8', '-c:a', 'libopus', path.join(D, nombre)]);
}
(async () => {
  video('fuera.webm', 2000, 7, 1); video('dentro.webm', 3370, 7, 2); video('otro.webm', 5000, 8, 3);
  fs.writeFileSync(path.join(D, 'roto.mp4'), 'esto no es un video');
  const browser = await chromium.launch();
  try {
    const page = await browser.newPage({ viewport: { width: 1366, height: 768 } }), errores = [];
    page.on('pageerror', e => errores.push(e.message));
    await page.goto('file://' + path.resolve(__dirname, '../index.html'));
    const estado = re => page.waitForFunction(r => new RegExp(r).test(document.getElementById('estado').textContent), re);
    const cargar = async (i, f) => {
      await page.setInputFiles(`section >> nth=${i} >> input[type=file]`, path.join(D, f));
      await page.waitForFunction(i => S[i].error.textContent || (S[i].video.readyState >= 2 && !S[i].video.seeking), i);
    };

    // cuadros por segundo de la cabecera: MP4 mínimo con pista de audio delante, y 60 si no se puede leer
    assert.deepStrictEqual(await page.evaluate(async () => {
      const n32 = (...n) => n.flatMap(x => [x >>> 24, x >>> 16 & 255, x >>> 8 & 255, x & 255]);
      const caja = (t, ...c) => { const d = c.flat(); return [...n32(d.length + 8), ...[...t].map(x => x.charCodeAt(0)), ...d]; };
      const pista = (tipo, escala, ...stts) => caja('trak', caja('mdia', caja('mdhd', n32(0, 0, 0, escala, 0, 0)),
        caja('hdlr', n32(0, 0), [...tipo].map(x => x.charCodeAt(0))), caja('minf', caja('stbl', caja('stts', n32(0, stts.length / 2, ...stts))))));
      const mp4 = (...v) => new File([new Uint8Array([...caja('ftyp', n32(0, 0)), ...caja('moov', pista('soun', 48000, 99, 1024), pista('vide', ...v))])], 'x.mp4');
      const f = await Promise.all([mp4(60000, 500, 1001), mp4(90000, 1, 2317, 4022, 3003), new File(['no es un video, solo texto'], 'x.webm')].map(cuadros));
      return f.map(x => +x.toFixed(2));
    }), [59.94, 29.97, 60]);

    await cargar(0, 'fuera.webm'); await cargar(1, 'dentro.webm'); await estado('Alineado por sonido');
    const offset = await page.evaluate(() => offset);
    assert(Math.abs(offset - 1.37) < 0.02, 'sincronía ' + offset);

    await page.click('#linea');
    for (const x of [100, 200]) await page.click('.caja canvas >> nth=0', { position: { x, y: 200 } });
    await page.click('#medirB'); await page.click('#cIni');

    await cargar(1, 'otro.webm'); await estado('No se encontró');        // otro sonido: no afirma nada
    assert.strictEqual(await page.evaluate(() => shapes.length), 0);

    await cargar(1, 'dentro.webm');                                      // lo anotado vuelve con su pareja
    assert.deepStrictEqual(await page.evaluate(() => [shapes.length, marcas[0] !== null, modo]), [1, true, 'auto']);

    await page.evaluate(() => fijar(30, 'manual')); await page.click('#play');   // sin solape
    await estado('no coinciden en el tiempo');
    assert.strictEqual(await page.evaluate(() => playing), false);

    await cargar(1, 'roto.mp4'); await estado('dañado o incompleto');
    assert.deepStrictEqual(errores, []);
    console.log('visor: todo bien');
  } finally {
    await browser.close(); fs.rmSync(D, { recursive: true, force: true });
  }
})().catch(e => { console.error(e.message); process.exitCode = 1; });
