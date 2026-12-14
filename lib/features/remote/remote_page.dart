/// Webseite, die das Handy im Browser öffnet (vom Fernseher ausgeliefert).
const remotePageHtml = r'''<!DOCTYPE html>
<html lang="de">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<meta name="theme-color" content="#140a2a">
<title>Raphlex Fernbedienung</title>
<style>
  :root { --cyan:#3ee6ff; --pink:#ff4fd8; --violet:#8b5cf6; --glass:rgba(255,255,255,.08); }
  * { box-sizing:border-box; -webkit-tap-highlight-color:transparent; }
  html,body { margin:0; height:100%; }
  body { font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif; color:#fff;
    background:radial-gradient(120% 80% at 20% 0%,#3a1670 0%,#140a2a 55%,#07040f 100%);
    display:flex; flex-direction:column; align-items:center; padding:18px 16px 28px; user-select:none; }
  h1 { font-size:18px; margin:0 0 14px; letter-spacing:.5px; font-weight:800;
    background:linear-gradient(90deg,var(--cyan),var(--violet),var(--pink)); -webkit-background-clip:text; color:transparent; }
  .status { font-size:12px; opacity:.7; margin-bottom:12px; min-height:16px; }
  .row { display:flex; gap:12px; justify-content:center; width:100%; max-width:360px; margin:8px 0; }
  button { border:1px solid rgba(255,255,255,.14); background:var(--glass); color:#fff; border-radius:18px;
    font-size:15px; font-weight:700; padding:14px 0; flex:1; backdrop-filter:blur(8px); }
  button:active { background:rgba(62,230,255,.25); transform:scale(.97); }
  .pad { position:relative; width:270px; height:270px; margin:10px 0 14px; border-radius:50%;
    background:conic-gradient(from 210deg,rgba(62,230,255,.25),rgba(139,92,246,.25),rgba(255,79,216,.25),rgba(62,230,255,.25));
    border:1px solid rgba(255,255,255,.15); }
  .pad button { position:absolute; width:86px; height:86px; border-radius:50%; padding:0; font-size:26px; flex:none; }
  .up{left:92px;top:4px} .down{left:92px;bottom:4px} .left{left:4px;top:92px} .right{right:4px;top:92px}
  .ok{left:85px;top:85px;width:100px!important;height:100px!important;font-size:20px!important;
    background:linear-gradient(135deg,var(--cyan),var(--violet),var(--pink))!important;border:none!important}
  .text { display:flex; gap:8px; width:100%; max-width:360px; margin-top:14px; }
  input { flex:1; border-radius:14px; border:1px solid rgba(255,255,255,.18); background:rgba(0,0,0,.3);
    color:#fff; padding:12px; font-size:16px; }
  .text button { flex:none; padding:12px 16px; }
  .pin { position:fixed; inset:0; background:rgba(7,4,15,.92); display:none; flex-direction:column;
    align-items:center; justify-content:center; gap:14px; padding:24px; text-align:center; }
  .pin input { max-width:200px; text-align:center; font-size:28px; letter-spacing:8px; flex:none; }
  .pin button { flex:none; padding:12px 36px; }
</style>
</head>
<body>
<h1>Raphlex Fernbedienung</h1>
<div class="status" id="status"></div>
<div class="row">
  <button data-cmd="back">⟵ Zurück</button>
  <button data-cmd="home">⌂ Start</button>
  <button data-key="menu">☰ Menü</button>
</div>
<div class="pad">
  <button class="up" data-key="up">▲</button>
  <button class="left" data-key="left">◀</button>
  <button class="ok" data-key="ok">OK</button>
  <button class="right" data-key="right">▶</button>
  <button class="down" data-key="down">▼</button>
</div>
<div class="row">
  <button data-key="rew">⏪</button>
  <button data-key="playpause">⏯</button>
  <button data-key="ff">⏩</button>
</div>
<div class="row">
  <button data-key="chdown">CH −</button>
  <button data-key="chup">CH +</button>
</div>
<div class="text">
  <input id="txt" placeholder="Text für Suchfeld …" autocomplete="off">
  <button id="send">Senden</button>
</div>
<div class="pin" id="pinBox">
  <div style="font-size:20px;font-weight:800">PIN eingeben</div>
  <div style="opacity:.75;max-width:300px">Die PIN steht am Fernseher unter Einstellungen → Handy als Fernbedienung.</div>
  <input id="pin" inputmode="numeric" maxlength="4" autocomplete="off">
  <button id="pinOk">Verbinden</button>
</div>
<script>
  const status = document.getElementById('status');
  const pinBox = document.getElementById('pinBox');
  let pin = localStorage.getItem('raphlex.pin') || '';
  async function call(path, body) {
    try {
      const r = await fetch('/api/' + path, { method:'POST',
        headers:{'Content-Type':'application/json','X-Raphlex-Pin':pin}, body: JSON.stringify(body || {}) });
      if (r.status === 403) { askPin('Falsche PIN'); return false; }
      if (r.status === 429) { status.textContent = 'Zu viele Fehlversuche – App am TV neu starten.'; return false; }
      status.textContent = r.ok ? 'Verbunden' : (path === 'text' ? 'Kein Eingabefeld ausgewählt' : 'Fehler');
      if (navigator.vibrate) navigator.vibrate(12);
      return r.ok;
    } catch (e) { status.textContent = 'Keine Verbindung zum Fernseher'; return false; }
  }
  function askPin(msg) { status.textContent = msg || ''; pinBox.style.display = 'flex'; document.getElementById('pin').focus(); }
  document.getElementById('pinOk').onclick = async () => {
    pin = document.getElementById('pin').value.trim();
    localStorage.setItem('raphlex.pin', pin);
    pinBox.style.display = 'none';
    await call('ping');
  };
  document.querySelectorAll('[data-key]').forEach(b => b.addEventListener('click', () => call('key', {key:b.dataset.key})));
  document.querySelectorAll('[data-cmd]').forEach(b => b.addEventListener('click', () => call(b.dataset.cmd)));
  const txt = document.getElementById('txt');
  document.getElementById('send').onclick = () => call('text', {text: txt.value});
  txt.addEventListener('keydown', e => { if (e.key === 'Enter') call('text', {text: txt.value}); });
  if (!pin) askPin(); else call('ping');
</script>
</body>
</html>
''';
