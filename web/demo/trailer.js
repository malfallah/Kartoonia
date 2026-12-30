// The browser demo's trailer player: YouTube's IFrame Player API, one player at
// a time. Used by lib/screens/trailer_screen_web.dart.
// onEvent(type, position, duration), type: playing | paused | ended | error.
window.ktTrailer = (() => {
  let api = null;
  let current = null;

  function loadApi() {
    return (api ??= new Promise((resolve, reject) => {
      window.onYouTubeIframeAPIReady = resolve;
      const s = document.createElement('script');
      s.src = 'https://www.youtube.com/iframe_api';
      s.onerror = () => { api = null; reject(); };
      document.head.append(s);
    }));
  }

  function create(videoId, onEvent) {
    const box = document.createElement('div');
    box.style.cssText = 'width:100%;height:100%;background:#000';
    box.append(document.createElement('div'));
    const me = (current = { box, yt: null, dead: false });
    const emit = (type) => {
      if (me.dead) return;
      const yt = me.yt;
      onEvent(type, yt?.getCurrentTime?.() || 0, yt?.getDuration?.() || 0);
    };
    const fail = () => { clearTimeout(me.wait); emit('error'); };
    // Blocked network, blocked script: don't leave a black screen.
    me.wait = setTimeout(fail, 12000);
    loadApi().then(() => {
      if (me.dead) return;
      me.yt = new YT.Player(box.firstChild, {
        width: '100%', height: '100%', videoId,
        playerVars: { autoplay: 1, controls: 0, disablekb: 1, playsinline: 1, rel: 0, origin: location.origin },
        events: {
          onReady: () => {
            clearTimeout(me.wait);
            me.yt.playVideo();
            me.tick = setInterval(() => emit(me.yt.getPlayerState() === 1 ? 'playing' : 'paused'), 250);
          },
          onStateChange: (e) => {
            // A click on the video must not take the keyboard from the app.
            if (document.activeElement?.tagName === 'IFRAME') document.activeElement.blur();
            if (e.data === 0) emit('ended');
          },
          onError: fail, // removed, private, or not allowed on other sites
        },
      });
    }, fail);
    return me;
  }

  return {
    create,
    element: () => current.box,
    toggle: () => {
      const yt = current?.yt;
      if (!yt?.getPlayerState) return;
      yt.getPlayerState() === 1 ? yt.pauseVideo() : yt.playVideo();
    },
    seek: (s) => current?.yt?.seekTo?.(s, true),
    destroy: (me) => {
      me.dead = true;
      clearTimeout(me.wait);
      clearInterval(me.tick);
      me.yt?.destroy?.();
      me.box.remove();
    },
  };
})();
