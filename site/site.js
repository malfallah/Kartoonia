const screenEl = document.getElementById('screen');
const langBtn = document.getElementById('lang');
// The app's own language setting (shared_preferences in the browser).
const LANG_KEY = 'flutter.kt/lang';
let tv = null;

function store(lang) { try { localStorage.setItem(LANG_KEY, JSON.stringify(lang)); } catch {} }
function stored() { try { return JSON.parse(localStorage.getItem(LANG_KEY)); } catch { return null; } }

function setLang(lang) {
  const ar = lang === 'ar';
  document.documentElement.lang = lang;
  document.documentElement.dir = ar ? 'rtl' : 'ltr';
  // Our own copy from the markup above, never user input.
  for (const el of document.querySelectorAll('[data-en]')) el.innerHTML = el.dataset[lang];
  langBtn.textContent = ar ? 'English' : 'العربية';
  langBtn.lang = ar ? 'en' : 'ar';
}

function powerOn() {
  if (tv) return tv.contentWindow.focus();
  tv = document.createElement('iframe');
  tv.src = 'app/';
  tv.title = 'Kartoonia live demo';
  tv.allow = 'autoplay; fullscreen; encrypted-media; picture-in-picture';
  tv.addEventListener('load', () => tv?.contentWindow.focus());
  screenEl.prepend(tv);
  screenEl.classList.add('on');
}

function powerOff() {
  tv?.remove();
  tv = null;
  screenEl.classList.remove('on');
}

// Hand a remote button to the app as a real key, held for as long as it is held.
const CODES = { ArrowUp: 38, ArrowDown: 40, ArrowLeft: 37, ArrowRight: 39, Enter: 13, Escape: 27 };
function sendKey(type, key, repeat = false) {
  const w = tv?.contentWindow;
  if (!w) return;
  const target = w.document.activeElement || w.document.body;
  target.dispatchEvent(new w.KeyboardEvent(type, {
    key, code: key, keyCode: CODES[key], which: CODES[key], repeat, bubbles: true, cancelable: true, composed: true,
  }));
}

for (const btn of document.querySelectorAll('.remote button')) {
  const key = btn.dataset.key;
  if (key === 'Power') {
    btn.addEventListener('click', () => (tv ? powerOff() : powerOn()));
    continue;
  }
  let timer = null;
  let down = false;
  const press = () => {
    if (!tv) return powerOn();
    if (down) return;
    down = true;
    btn.classList.add('hit');
    tv.contentWindow.focus();
    sendKey('keydown', key);
    timer = setTimeout(() => { timer = setInterval(() => sendKey('keydown', key, true), 110); }, 450);
  };
  const release = () => {
    if (!down) return;
    down = false;
    clearTimeout(timer);
    clearInterval(timer);
    btn.classList.remove('hit');
    sendKey('keyup', key);
  };
  // preventDefault keeps the keyboard focus inside the TV.
  btn.addEventListener('mousedown', (e) => e.preventDefault());
  btn.addEventListener('pointerdown', (e) => { btn.setPointerCapture(e.pointerId); press(); });
  btn.addEventListener('pointerup', release);
  btn.addEventListener('pointercancel', release);
  btn.addEventListener('contextmenu', (e) => e.preventDefault());
  // Keyboard and assistive-tech activation has no pointer events.
  btn.addEventListener('click', (e) => { if (e.detail === 0) { press(); release(); btn.focus(); } });
}

document.getElementById('power').addEventListener('click', powerOn);
langBtn.addEventListener('click', () => {
  const lang = document.documentElement.lang === 'ar' ? 'en' : 'ar';
  store(lang);
  setLang(lang);
  if (tv) { powerOff(); powerOn(); }
});

const first = stored() || (navigator.language.startsWith('ar') ? 'ar' : 'en');
store(first);
if (first === 'ar') setLang('ar');
