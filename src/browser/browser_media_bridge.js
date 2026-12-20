(function () {
  "use strict";

  // Companion Android-only desktop UA platform guard (leaves Windows/macOS untouched).
  if (window.GoXBrowserBridge) {
    try {
      Object.defineProperty(Navigator.prototype, "platform", {
        get: function () { return "Win32"; },
        configurable: true
      });
    } catch (_) {}
    try {
      Object.defineProperty(Navigator.prototype, "maxTouchPoints", {
        get: function () { return 0; },
        configurable: true
      });
    } catch (_) {}
    try {
      var brands = [
        { brand: "Chromium", version: "138" },
        { brand: "Google Chrome", version: "138" },
        { brand: "Not)A;Brand", version: "99" }
      ];
      var uaData = {
        brands: brands,
        mobile: false,
        platform: "Windows",
        getHighEntropyValues: function () {
          return Promise.resolve({
            brands: brands,
            mobile: false,
            platform: "Windows",
            platformVersion: "15.0.0",
            architecture: "x86",
            bitness: "64",
            model: "",
            uaFullVersion: "138.0.0.0",
            fullVersionList: brands
          });
        },
        toJSON: function () {
          return { brands: brands, mobile: false, platform: "Windows" };
        }
      };
      Object.defineProperty(Navigator.prototype, "userAgentData", {
        get: function () { return uaData; },
        configurable: true
      });
    } catch (_) {}
  }

  if (window.__goxBrowser && window.__goxBrowser.__installed) {
    try {
      window.__goxBrowser.reportNow("reinject");
    } catch (_) {}
    return;
  }

  var REPORT_THROTTLE_MS = 500;
  var MUTATION_DEBOUNCE_MS = 450;
  var SHADOW_SCAN_COOLDOWN_MS = 2500;
  var ECHO_SUPPRESS_MS = 800;
  var SEEK_EPSILON_SEC = 0.35;
  var SHADOW_HOST_SELECTOR =
    "bpx-player, bili-video, live-player, shaka-player, media-controller, video-js";

  var localVolume = 0.7;
  var hasCustomVolume = false;
  var suppressOutboundUntil = 0;
  var lastReportAt = 0;
  var lastShadowScanAt = 0;
  var reportTimer = null;
  var mutationTimer = null;
  var cachedPrimaryVideo = null;
  var windowedPlayback = false;
  var expandedVideo = null;
  var restoreLayout = [];
  var openShadowRoots = [];
  var watchedMedia = typeof WeakSet !== "undefined" ? new WeakSet() : null;
  var watchedRoots = typeof WeakSet !== "undefined" ? new WeakSet() : null;
  var lastUrl = "";
  var lastTextInputFocused = false;

  function getDeepActiveElement() {
    try {
      var el = document ? document.activeElement : null;
      var depth = 0;
      while (el && el.shadowRoot && el.shadowRoot.activeElement && depth < 8) {
        el = el.shadowRoot.activeElement;
        depth++;
      }
      return el;
    } catch (_) {
      return null;
    }
  }

  function isEditableElement(el) {
    if (!el) return false;
    try {
      if (el.isContentEditable) return true;
      var tag = el.tagName ? String(el.tagName).toUpperCase() : "";
      if (tag === "TEXTAREA") return true;
      if (tag === "INPUT") {
        var t = String(el.type || "text").toLowerCase();
        return (
          t !== "button" &&
          t !== "submit" &&
          t !== "reset" &&
          t !== "checkbox" &&
          t !== "radio" &&
          t !== "range" &&
          t !== "file" &&
          t !== "image" &&
          t !== "hidden"
        );
      }
    } catch (_) {}
    return false;
  }

  function syncTextInputFocus() {
    var focused = isEditableElement(getDeepActiveElement());
    if (focused !== lastTextInputFocused) {
      lastTextInputFocused = focused;
      postToHost({ type: "text_focus", focused: focused });
    }
    return focused;
  }

  function blurActiveInput() {
    try {
      var el = getDeepActiveElement();
      if (el && typeof el.blur === "function") {
        el.blur();
      }
    } catch (_) {}
    syncTextInputFocus();
  }

  function postToHost(payload) {
    var jsonStr;
    try {
      jsonStr = JSON.stringify(payload);
    } catch (_) {
      return;
    }
    try {
      if (window.GoXBrowserBridge && typeof window.GoXBrowserBridge.postMessage === "function") {
        window.GoXBrowserBridge.postMessage(jsonStr);
        return;
      }
    } catch (_) {}
    try {
      if (window.chrome && window.chrome.webview && typeof window.chrome.webview.postMessage === "function") {
        window.chrome.webview.postMessage(jsonStr);
        return;
      }
    } catch (_) {}
    try {
      if (
        window.webkit &&
        window.webkit.messageHandlers &&
        window.webkit.messageHandlers.goxrealm &&
        typeof window.webkit.messageHandlers.goxrealm.postMessage === "function"
      ) {
        window.webkit.messageHandlers.goxrealm.postMessage(jsonStr);
      }
    } catch (_) {}
  }

  function collectLightMedia(root, videos, audios) {
    if (!root || !root.querySelectorAll) return;
    try {
      var list = root.querySelectorAll("video, audio");
      for (var i = 0; i < list.length; i++) {
        var el = list[i];
        if (!el || !el.tagName) continue;
        var tag = el.tagName.toLowerCase();
        if (tag === "video") {
          videos.push(el);
        } else if (tag === "audio") {
          audios.push(el);
        }
      }
    } catch (_) {}
  }

  function registerShadowRoot(sr) {
    if (!sr) return;
    for (var i = 0; i < openShadowRoots.length; i++) {
      if (openShadowRoots[i] === sr) return;
    }
    if (openShadowRoots.length < 32) {
      openShadowRoots.push(sr);
      observeRoot(sr);
    }
  }

  function scanCandidateShadowHosts(forceFullFallback) {
    if (!document || !document.querySelectorAll) return;
    try {
      var candidates = document.querySelectorAll(SHADOW_HOST_SELECTOR);
      for (var i = 0; i < candidates.length; i++) {
        if (candidates[i] && candidates[i].shadowRoot) {
          registerShadowRoot(candidates[i].shadowRoot);
        }
      }
      // Only run a bounded fallback scan if zero videos exist in light DOM and cooldown elapsed.
      var now = Date.now();
      if (forceFullFallback && now - lastShadowScanAt >= SHADOW_SCAN_COOLDOWN_MS) {
        lastShadowScanAt = now;
        var all = document.getElementsByTagName("*");
        var limit = Math.min(all.length, 2500);
        for (var k = 0; k < limit; k++) {
          var el = all[k];
          if (el && el.shadowRoot) {
            registerShadowRoot(el.shadowRoot);
          }
        }
      }
    } catch (_) {}
  }

  function collectAllMedia() {
    var videos = [];
    var audios = [];
    collectLightMedia(document, videos, audios);

    // Prune disconnected shadow roots and collect media from known shadow roots
    var activeRoots = [];
    for (var r = 0; r < openShadowRoots.length; r++) {
      var sr = openShadowRoots[r];
      if (sr && sr.host && sr.host.isConnected) {
        activeRoots.push(sr);
        collectLightMedia(sr, videos, audios);
      }
    }
    openShadowRoots = activeRoots;

    if (videos.length === 0) {
      scanCandidateShadowHosts(true);
      for (var r2 = 0; r2 < openShadowRoots.length; r2++) {
        collectLightMedia(openShadowRoots[r2], videos, audios);
      }
    }

    try {
      var frames = document.querySelectorAll("iframe");
      var fLimit = Math.min(frames.length, 8);
      for (var i = 0; i < fLimit; i++) {
        try {
          var fdoc = frames[i].contentDocument;
          if (fdoc) {
            collectLightMedia(fdoc, videos, audios);
          }
        } catch (_) {}
      }
    } catch (_) {}
    return { videos: videos, audios: audios };
  }

  function getVideoScore(video) {
    var area = 0;
    try {
      var rect = video.getBoundingClientRect();
      if (rect && rect.width > 0 && rect.height > 0) {
        area = rect.width * rect.height;
      }
    } catch (_) {}
    if (area <= 0) {
      var vw = Number(video.videoWidth || 0);
      var vh = Number(video.videoHeight || 0);
      area = vw * vh;
    }
    var readyBonus = video.readyState >= 1 ? 10000000 : 0;
    var playingBonus = !video.paused && !video.ended ? 1000000 : 0;
    return readyBonus + playingBonus + area;
  }

  function findPrimaryVideo(videos) {
    if (
      cachedPrimaryVideo &&
      cachedPrimaryVideo.isConnected &&
      cachedPrimaryVideo.readyState >= 1 &&
      videos.length <= 1
    ) {
      return cachedPrimaryVideo;
    }
    var best = null;
    var bestScore = -1;
    for (var i = 0; i < videos.length; i++) {
      var v = videos[i];
      if (!v) continue;
      var score = getVideoScore(v);
      if (score > bestScore) {
        bestScore = score;
        best = v;
      }
    }
    cachedPrimaryVideo = best;
    return best;
  }

  function isLiveUrl(href) {
    if (!href) return false;
    var low = String(href).toLowerCase();
    if (
      low.indexOf("://live.bilibili.com") !== -1 ||
      low.indexOf("://live.douyu.com") !== -1 ||
      low.indexOf("://www.huya.com") !== -1 ||
      low.indexOf("://huya.com") !== -1 ||
      low.indexOf("://m.huya.com") !== -1 ||
      low.indexOf("://www.twitch.tv") !== -1 ||
      low.indexOf("://twitch.tv") !== -1 ||
      low.indexOf("://m.twitch.tv") !== -1
    ) {
      return true;
    }
    if (low.indexOf("youtube.com/live") !== -1) {
      return true;
    }
    return false;
  }

  function hasLiveDomIndicator() {
    try {
      if (document.querySelector("#live-player, .live-player-mounter")) {
        return true;
      }
      var ytBadge = document.querySelector(".ytp-live-badge");
      if (ytBadge && !ytBadge.hasAttribute("disabled")) {
        var style = window.getComputedStyle(ytBadge);
        if (style && style.display !== "none" && style.visibility !== "hidden") {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  function detectIsLive(video) {
    if (isLiveUrl(window.location ? window.location.href : "")) {
      return true;
    }
    if (hasLiveDomIndicator()) {
      return true;
    }
    if (!video) {
      return false;
    }
    var dur = Number(video.duration);
    if (!Number.isFinite(dur) && video.readyState >= 1) {
      return true;
    }
    if (dur === 0 && video.readyState >= 2) {
      return true;
    }
    return false;
  }

  function applyVolumeToElement(el) {
    if (!el || !hasCustomVolume) return;
    try {
      var v = Math.max(0, Math.min(1, Number(localVolume)));
      var muted = v <= 0.001;
      if (Math.abs(el.volume - v) > 0.005) {
        el.volume = v;
      }
      if (el.muted !== muted) {
        el.muted = muted;
      }
    } catch (_) {}
  }

  function applyVolumeToAll(media) {
    if (!hasCustomVolume) return;
    var m = media || collectAllMedia();
    for (var i = 0; i < m.videos.length; i++) {
      applyVolumeToElement(m.videos[i]);
    }
    for (var j = 0; j < m.audios.length; j++) {
      applyVolumeToElement(m.audios[j]);
    }
  }

  function attachMediaListeners(media) {
    var list = media.videos.concat(media.audios);
    for (var i = 0; i < list.length; i++) {
      var el = list[i];
      if (!el) continue;
      if (watchedMedia) {
        if (watchedMedia.has(el)) continue;
        watchedMedia.add(el);
      } else if (el.__goxWatched) {
        continue;
      } else {
        el.__goxWatched = true;
      }

      (function (target) {
        var onImmediate = function () {
          applyVolumeToElement(target);
          scheduleReport(true);
        };
        var onThrottled = function () {
          applyVolumeToElement(target);
          scheduleReport(false);
        };
        target.addEventListener("play", onImmediate, true);
        target.addEventListener("pause", onImmediate, true);
        target.addEventListener("seeked", onImmediate, true);
        target.addEventListener("loadedmetadata", onImmediate, true);
        target.addEventListener("durationchange", onImmediate, true);
        target.addEventListener("ratechange", onImmediate, true);
        target.addEventListener("emptied", onImmediate, true);
        target.addEventListener("timeupdate", onThrottled, true);
      })(el);
    }
  }

  // Use the WebView's top layer without moving the video node (which restarts
  // playback on some sites) or requesting OS fullscreen from the browser.
  function expandInPage(element) {
    var styles = {
      position: "fixed", inset: "0", width: "100vw", height: "100vh",
      "max-width": "none", "max-height": "none", margin: "0", padding: "0",
      border: "none", transform: "none", "object-fit": "contain",
      "background-color": "black", "z-index": "2147483647"
    };
    var original = {};
    var opened = false;
    if (element.showPopover && !element.hasAttribute("popover")) {
      try {
        element.setAttribute("popover", "manual");
        element.showPopover();
        opened = true;
      } catch (_) {
        element.removeAttribute("popover");
      }
    }
    Object.keys(styles).forEach(function (key) {
      original[key] = [element.style.getPropertyValue(key), element.style.getPropertyPriority(key)];
      element.style.setProperty(key, styles[key], "important");
    });
    restoreLayout.push(function () {
      if (opened) {
        try { element.hidePopover(); } catch (_) {}
        element.removeAttribute("popover");
      }
      Object.keys(styles).forEach(function (key) {
        element.style.setProperty(key, original[key][0], original[key][1]);
      });
    });
  }

  function updateExpandedVideo(video) {
    if (document.fullscreenElement) video = null;
    if (expandedVideo === video) return;
    while (restoreLayout.length) restoreLayout.pop()();
    expandedVideo = video;
    if (!video) return;
    var owner = video.ownerDocument.defaultView;
    var frame = owner && owner.frameElement;
    if (frame) expandInPage(frame);
    expandInPage(video);
  }

  function setWindowedPlayback(enabled) {
    windowedPlayback = !!enabled;
    updateExpandedVideo(windowedPlayback ? findPrimaryVideo(collectAllMedia().videos) : null);
  }

  function buildState(reason) {
    var media = collectAllMedia();
    attachMediaListeners(media);
    applyVolumeToAll(media);

    var video = findPrimaryVideo(media.videos);
    if (windowedPlayback) updateExpandedVideo(video);
    var hasVideo = !!video;
    var live = hasVideo ? detectIsLive(video) : isLiveUrl(window.location ? window.location.href : "");
    var playing = hasVideo ? !video.paused && !video.ended : false;
    var cur = hasVideo && Number.isFinite(video.currentTime) ? Number(video.currentTime) : 0;
    var dur =
      hasVideo && !live && Number.isFinite(video.duration) && video.duration > 0
        ? Number(video.duration)
        : 0;
    var rate =
      hasVideo && Number.isFinite(video.playbackRate) && video.playbackRate > 0
        ? Number(video.playbackRate)
        : 1.0;

    var textFocused = isEditableElement(getDeepActiveElement());
    lastTextInputFocused = textFocused;

    return {
      type: "media_state",
      reason: reason || "poll",
      url: window.location ? String(window.location.href || "") : "",
      title: document ? String(document.title || "") : "",
      hasVideo: hasVideo,
      isLive: live,
      playing: playing,
      currentTime: live ? 0 : cur,
      duration: live ? 0 : dur,
      playbackRate: rate,
      textInputFocused: textFocused,
      suppressed: Date.now() < suppressOutboundUntil
    };
  }

  function reportNow(reason) {
    lastReportAt = Date.now();
    if (reportTimer) {
      clearTimeout(reportTimer);
      reportTimer = null;
    }
    var state = buildState(reason);
    lastUrl = state.url;
    postToHost(state);
    return state;
  }

  function scheduleReport(immediate) {
    var now = Date.now();
    var elapsed = now - lastReportAt;
    if (immediate || elapsed >= REPORT_THROTTLE_MS) {
      reportNow(immediate ? "event" : "throttle");
      return;
    }
    if (!reportTimer) {
      reportTimer = setTimeout(function () {
        reportTimer = null;
        reportNow("throttle");
      }, REPORT_THROTTLE_MS - elapsed);
    }
  }

  function observeRoot(root) {
    if (!root || typeof MutationObserver === "undefined") return;
    if (watchedRoots) {
      if (watchedRoots.has(root)) return;
      watchedRoots.add(root);
    }
    try {
      // Strictly debounce DOM mutations (e.g. 60fps Bilibili danmaku bullets) so we
      // NEVER run DOM queries synchronously inside MutationObserver callbacks.
      var obs = new MutationObserver(function () {
        if (mutationTimer) return;
        mutationTimer = setTimeout(function () {
          mutationTimer = null;
          scheduleReport(false);
        }, MUTATION_DEBOUNCE_MS);
      });
      obs.observe(root, { childList: true, subtree: true });
    } catch (_) {}
  }

  function hookHistory() {
    try {
      var wrap = function (orig) {
        return function () {
          var res = orig.apply(this, arguments);
          cachedPrimaryVideo = null;
          setTimeout(function () {
            if (window.location && window.location.href !== lastUrl) {
              reportNow("spa_nav");
            }
          }, 80);
          return res;
        };
      };
      if (history && typeof history.pushState === "function") {
        history.pushState = wrap(history.pushState);
      }
      if (history && typeof history.replaceState === "function") {
        history.replaceState = wrap(history.replaceState);
      }
      window.addEventListener("popstate", function () {
        cachedPrimaryVideo = null;
        scheduleReport(true);
      });
      window.addEventListener("hashchange", function () {
        scheduleReport(true);
      });
    } catch (_) {}
  }

  function setPlaying(shouldPlay) {
    var media = collectAllMedia();
    var video = findPrimaryVideo(media.videos);
    if (!video) return false;
    suppressOutboundUntil = Date.now() + ECHO_SUPPRESS_MS;
    try {
      if (shouldPlay) {
        var p = video.play();
        if (p && typeof p.catch === "function") {
          p.catch(function () {
            try {
              var bpxPlay = document.querySelector(".bpx-player-ctrl-play, .squirtle-video-start");
              if (bpxPlay && video.paused) {
                bpxPlay.click();
              }
            } catch (_) {}
          });
        }
      } else {
        video.pause();
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  function seekTo(sec) {
    var target = Number(sec);
    if (!Number.isFinite(target)) return false;
    var media = collectAllMedia();
    var video = findPrimaryVideo(media.videos);
    if (!video) return false;
    if (detectIsLive(video)) return false;
    var clamped = Math.max(0, target);
    if (Number.isFinite(video.duration) && video.duration > 0) {
      clamped = Math.min(clamped, Math.max(0, video.duration - 0.1));
    }
    if (Math.abs(Number(video.currentTime || 0) - clamped) <= SEEK_EPSILON_SEC) {
      return false;
    }
    suppressOutboundUntil = Date.now() + ECHO_SUPPRESS_MS;
    try {
      video.currentTime = clamped;
      return true;
    } catch (_) {
      return false;
    }
  }

  function setLocalVolume(vol01) {
    var v = Number(vol01);
    if (!Number.isFinite(v)) return false;
    localVolume = Math.max(0, Math.min(1, v));
    hasCustomVolume = true;
    applyVolumeToAll();
    return true;
  }

  window.__goxBrowser = {
    __installed: true,
    setPlaying: setPlaying,
    setWindowedPlayback: setWindowedPlayback,
    seekTo: seekTo,
    setLocalVolume: setLocalVolume,
    blurActiveInput: blurActiveInput,
    getState: function () {
      return buildState("query");
    },
    reportNow: reportNow
  };

  if (document && document.documentElement) {
    observeRoot(document.documentElement);
  }
  if (document && typeof document.addEventListener === "function") {
    document.addEventListener("focusin", function () { syncTextInputFocus(); }, true);
    document.addEventListener("focusout", function () { setTimeout(syncTextInputFocus, 0); }, true);
  }
  hookHistory();

  setInterval(function () {
    var href = window.location ? String(window.location.href || "") : "";
    if (href !== lastUrl) {
      cachedPrimaryVideo = null;
      reportNow("url_poll");
    } else {
      scheduleReport(false);
    }
  }, 1000);

  reportNow("init");
})();
