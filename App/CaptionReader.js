// Runs in WKContentWorld.defaultClient. Only the app can enable reading.
// Return one active cue and a stable key, never the page's body or URL.
(() => {
  "use strict";
  const channel = window.webkit.messageHandlers.tinglan;
  let selected, restore = false, last = "", token = "", idle = 0;
  const frame = Math.random().toString(36).slice(2);
  const clean = value => String(value || "").replace(/\s+/g, " ").trim().slice(-360);
  function release() {
    if (restore && selected && selected.mode === "hidden") selected.mode = "disabled";
    selected = null;
    restore = false;
    last = "";
  }
  function tracks(media, language) {
    const valid = Array.from(media.textTracks || []).filter(item =>
      (item.kind === "captions" || item.kind === "subtitles") &&
      (String(item.language || "").toLowerCase().split("-")[0] === language ||
       (!item.language && item.mode === "showing")));
    const track = valid.find(t => t.mode === "showing") || valid[0];
    if ((track || null) !== selected) release();
    if (!track) return;
    selected = track;
    if (track.mode === "disabled") {
      track.mode = "hidden";
      restore = true;
    }
    const cues = Array.from(track.activeCues || []).slice(-3);
    if (!cues.length) return;
    const text = clean(cues.map(cue =>
      cue.getCueAsHTML?.().textContent || (cue.text || "").replace(/<[^>]*>/g, "")
    ).join(" "));
    if (text) return { text, key: frame + "-" + cues[cues.length - 1].startTime };
  }
  function renderedCaptions() {
    for (const selector of [".ytp-caption-segment", ".vjs-text-track-display .vjs-text-track-cue",
                             ".bpx-player-subtitle-panel-text", ".plyr__caption"]) {
      const parts = Array.from(document.querySelectorAll(selector))
        .filter(node => node.getClientRects().length).slice(-6);
      const text = clean(parts.map(node => node.textContent).join(" "));
      if (text) return { text, key: frame + "-screen" };
    }
  }
  function player() {
    return Array.from(document.querySelectorAll("video,audio"))
      .filter(m => !m.paused && !m.ended)
      .sort((a, b) => b.clientWidth * b.clientHeight - a.clientWidth * a.clientHeight)[0];
  }
  async function pulse() {
    let delay = 680;
    try {
      const media = player();
      if (!media || document.hidden) { release(); return; }
      const config = await channel.postMessage({type: "state"});
      if (!config?.lang) { release(); return; }
      if (token !== config.token) { release(); token = config.token; }
      delay = 260;
      const cue = tracks(media, config.lang) || renderedCaptions();
      if (!cue) {
        if (++idle > 3) last = "";
        return;
      }
      idle = 0;
      const signature = cue.key + "|" + cue.text;
      if (last !== signature) {
        last = signature;
        await channel.postMessage({type: "cue", token, ...cue});
      }
    } catch { release(); }
    finally { setTimeout(pulse, delay); }
  }
  function inline(event) {
    if (event.target.tagName === "VIDEO") event.target.setAttribute("playsinline", "");
  }
  document.addEventListener("loadstart", inline, true);
  window.addEventListener("pagehide", release);
  setTimeout(pulse, 360);
})();
