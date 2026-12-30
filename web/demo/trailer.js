// The browser demo's player: YouTube's own embedded player (thumbnail, controls
// and all) under a slim bar with Back and the title.
// Used by lib/screens/trailer_screen_web.dart. Loaded before Flutter, so its key
// handler runs first.
window.ktTrailer = (() => {
  // TMDB key -> "youtubeId,youtubeId". Fetched early, so Play is instant.
  const load = () => fetch('demo/trailers.json').then((r) => (r.ok ? r.json() : Promise.reject(r.status)));
  let videos = load();
  videos.catch(() => {});

  let apiReady = null;
  const api = () => (apiReady ??= new Promise((resolve) => {
    window.onYouTubeIframeAPIReady = resolve;
    const s = document.createElement('script');
    s.src = 'https://www.youtube.com/iframe_api';
    s.onerror = () => { apiReady = null; s.remove(); };
    document.head.append(s);
  }));

  const css = document.createElement('style');
  css.textContent = `
    #kt-trailer { position: fixed; inset: 0; z-index: 20; display: flex; flex-direction: column; background: #000; }
    #kt-trailer header { display: flex; align-items: center; gap: 14px; padding: 8px 14px; background: #0A0D1F; color: #fff; font: 700 clamp(14px, 1.8vw, 24px)/1.3 Nunito, Cairo, system-ui, sans-serif; }
    #kt-trailer button { flex: none; padding: .45em 1.1em; border: 0; border-radius: 99px; background: #ffffff1f; color: inherit; font: inherit; cursor: pointer; }
    #kt-trailer button:hover, #kt-trailer button:focus-visible { background: #fff; color: #11142E; outline: 3px solid #FFA23A; }
    #kt-trailer span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    #kt-trailer iframe { flex: 1; width: 100%; min-height: 0; border: 0; }`;
  document.head.append(css);

  let now = null; // { box, yt, ids, onEvent }

  function show(me) {
    const id = me.ids.shift();
    me.yt = null;
    me.started = false;
    me.box.querySelector('iframe')?.remove();
    if (!id) {
      close();
      me.onEvent('none');
      return;
    }
    const frame = document.createElement('iframe');
    frame.title = 'YouTube';
    frame.allow = 'autoplay; encrypted-media; fullscreen; picture-in-picture; web-share';
    frame.allowFullscreen = true;
    frame.referrerPolicy = 'strict-origin-when-cross-origin';
    // No autoplay here: that way a browser that blocks it still shows the
    // thumbnail and YouTube's play button rather than a black screen.
    frame.src = `https://www.youtube.com/embed/${id}?enablejsapi=1&playsinline=1&rel=0&origin=${encodeURIComponent(location.origin)}`;
    me.box.append(frame);
    // The API only adds autoplay, the remote's keys and moving on from a blocked
    // video. If it can't load, the player above still works by itself.
    api().then(() => {
      if (now !== me || !frame.isConnected) return;
      const yt = new YT.Player(frame, {
        events: {
          onReady: () => {
            me.yt = yt;
            yt.playVideo();
            // Refused because of the sound? Every browser allows it muted, and
            // YouTube's speaker button turns the sound on.
            setTimeout(() => {
              if (now === me && me.yt === yt && !me.started && yt.getPlayerState() !== 3) { yt.mute(); yt.playVideo(); }
            }, 2500);
          },
          onError: () => { if (now === me && frame.isConnected) show(me); },
          onStateChange: (e) => {
            if (now !== me) return;
            if (e.data === 1) me.started = true;
            if (e.data === 0) return me.onEvent('back');
            // Clicking the video must not keep the arrow keys from the app.
            if (document.activeElement === frame) { frame.blur(); window.focus(); }
          },
        },
      });
    });
  }

  function open(keys, title, backLabel, rtl, onEvent) {
    close();
    const box = document.createElement('div');
    box.id = 'kt-trailer';
    box.dir = rtl ? 'rtl' : 'ltr';
    const bar = document.createElement('header');
    const back = document.createElement('button');
    back.type = 'button';
    back.textContent = backLabel;
    back.onclick = () => onEvent('back');
    const name = document.createElement('span');
    name.textContent = title;
    bar.append(back, name);
    box.append(bar);
    document.body.append(box);
    const me = (now = { box, yt: null, ids: [], onEvent });
    videos.catch(() => (videos = load())).then((all) => {
      if (now !== me) return;
      me.ids = [...new Set(keys.split(',').flatMap((k) => (all[k] ? all[k].split(',') : [])))];
      show(me);
    }, () => { if (now === me) show(me); });
  }

  function close() {
    now?.box.remove();
    now = null;
  }

  const KEYS = {
    Escape: () => now.onEvent('back'),
    Enter: toggle, ' ': toggle,
    ArrowLeft: () => seek(-10), ArrowRight: () => seek(10),
    ArrowUp: () => {}, ArrowDown: () => {},
  };
  function toggle() {
    if (!now.yt) return;
    now.yt.getPlayerState() === 1 ? now.yt.pauseVideo() : now.yt.playVideo();
  }
  function seek(by) {
    now.yt?.seekTo(Math.max(0, now.yt.getCurrentTime() + by), true);
  }
  // While a trailer is up the keys are ours; the app behind must not see them.
  const held = new Set();
  addEventListener('keydown', (e) => {
    if (!now || !(e.key in KEYS)) return;
    if (e.target.tagName === 'BUTTON' && (e.key === 'Enter' || e.key === ' ')) return e.stopImmediatePropagation();
    e.preventDefault();
    e.stopImmediatePropagation();
    if (!e.repeat) held.add(e.key);
    if (!e.repeat || e.key.startsWith('Arrow')) KEYS[e.key]();
  }, true);
  addEventListener('keyup', (e) => { if (held.delete(e.key)) e.stopImmediatePropagation(); }, true);

  return { open, close };
})();
